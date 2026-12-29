/*
 *  MelodyTracker.cpp
 *
 *  Two pass melody decoder:
 *    1. YIN produces weighted pitch candidates and an RMS energy per frame.
 *    2. Viterbi decoding over semitone states (plus one silence state) picks
 *       the most probable pitch path through the whole recording.
 *  Consecutive frames in the same state are then merged into note events.
 */

#include "MelodyTracker.h"
#include "Yin.h"
#include "SpectralPitch.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

using namespace std;

// Melody range: G3 (below fiddle open G) up to D7 (top of whistle range).
// Uilleann bass and baritone drones sit below this and are excluded.
static const int MIN_MIDI = 55;
static const int MAX_MIDI = 98;
static const int NUM_PITCH_STATES = MAX_MIDI - MIN_MIDI + 1;
static const int SILENCE_STATE = NUM_PITCH_STATES;
static const int NUM_STATES = NUM_PITCH_STATES + 1;

// Emission spread: how far (in semitones) a candidate lends probability
// to neighbouring states. Wide enough for fiddle vibrato and session tuning.
static const float EMISSION_SIGMA = 0.4f;

// Transition model, in log probability
static const float SELF_TRANSITION = 0.0f;         // staying on a note is free
static const float INTERVAL_COST = -0.8f;          // per semitone of movement
static const float PITCH_TO_SILENCE = -6.0f;
static const float SILENCE_TO_PITCH = -6.0f;
static const float SILENCE_SELF = 0.0f;

// A frame quieter than this fraction of the mean RMS is treated as a breath
// or gap (Duggan 2009, breath detection)
static const float SILENCE_RMS_RATIO = 0.1f;

// Mild prior for the register tunes are conventionally notated in
// (D4 - B5). In heterophonic sessions the melody sounds in several octaves
// at once; prefer the conventional one when salience alone can't decide.
static const float REGISTER_CENTRE = 74.0f;  // D5
static const float REGISTER_SIGMA = 12.0f;

static const float LOG_FLOOR = -30.0f;

static float midiFromFrequency(float frequency)
{
	return 69.0f + 12.0f * log2f(frequency / 440.0f);
}

// Instruments at sessions are rarely tuned to A440 (flutes run sharp or
// flat with temperature, pipes are often flat of concert pitch). Estimate
// the recording's global deviation from equal temperament as the peak of a
// weighted histogram of candidate detunings, so that pitches quantise to
// the semitone the player intended rather than the nearest at A440.
static float estimateTuningOffset(const vector< vector<PitchCandidate> > & frameCandidates)
{
	const int NUM_BINS = 20; // 10 cent bins over [-0.5, 0.5)
	float histogram[NUM_BINS];
	memset(histogram, 0, sizeof(histogram));

	for (size_t t = 0; t < frameCandidates.size(); t++)
	{
		for (size_t c = 0; c < frameCandidates[t].size(); c++)
		{
			const PitchCandidate & candidate = frameCandidates[t][c];
			if (candidate.probability < 0.25f)
			{
				continue;
			}
			float midi = midiFromFrequency(candidate.frequency);
			float deviation = midi - floorf(midi + 0.5f); // [-0.5, 0.5)
			int bin = (int) ((deviation + 0.5f) * NUM_BINS);
			if (bin < 0)
			{
				bin = 0;
			}
			if (bin >= NUM_BINS)
			{
				bin = NUM_BINS - 1;
			}
			histogram[bin] += candidate.probability;
		}
	}

	// Smooth circularly and find the peak bin
	float smoothed[NUM_BINS];
	int peak = 0;
	for (int i = 0; i < NUM_BINS; i++)
	{
		int prev = (i + NUM_BINS - 1) % NUM_BINS;
		int next = (i + 1) % NUM_BINS;
		smoothed[i] = 0.25f * histogram[prev] + 0.5f * histogram[i] + 0.25f * histogram[next];
		if (smoothed[i] > smoothed[peak])
		{
			peak = i;
		}
	}

	// Circular weighted mean of the peak bin and its neighbours
	float peakCentre = ((peak + 0.5f) / NUM_BINS) - 0.5f;
	float weightedSum = 0.0f;
	float weightTotal = 0.0f;
	for (int i = -2; i <= 2; i++)
	{
		int bin = (peak + i + NUM_BINS) % NUM_BINS;
		float centre = ((bin + 0.5f) / NUM_BINS) - 0.5f;
		// unwrap relative to the peak so -0.45 and +0.45 average correctly
		float offset = centre - peakCentre;
		if (offset > 0.5f)
		{
			offset -= 1.0f;
		}
		if (offset < -0.5f)
		{
			offset += 1.0f;
		}
		weightedSum += (peakCentre + offset) * histogram[bin];
		weightTotal += histogram[bin];
	}
	if (weightTotal <= 0.0f)
	{
		return 0.0f;
	}
	float tuning = weightedSum / weightTotal;
	if (tuning >= 0.5f)
	{
		tuning -= 1.0f;
	}
	if (tuning < -0.5f)
	{
		tuning += 1.0f;
	}
	return tuning;
}

MelodyTracker::MelodyTracker(int sampleRate, int frameSize, int hopSize)
{
	this->sampleRate = sampleRate;
	this->frameSize = frameSize;
	this->hopSize = hopSize;
}

vector<MelodyNote> MelodyTracker::track(const float * signal, int numSamples,
	float * progress, bool * interrupted)
{
	vector<MelodyNote> notes;

	int numFrames = 0;
	if (numSamples >= frameSize)
	{
		numFrames = (numSamples - frameSize) / hopSize + 1;
	}
	if (numFrames == 0)
	{
		return notes;
	}

	// Candidate source: spectral harmonic summation (robust on heterophonic
	// sessions), YIN (clean solo audio), or spectral fused with YIN
	// agreement. Overridable for benchmarking via TUNEPAL_TRACKER.
	const char * source = getenv("TUNEPAL_TRACKER");
	if (source == NULL)
	{
		// spectral-only measured best on the tuneset corpus; YIN fusion
		// degrades heterophonic session recordings
		source = "spec";
	}
	bool useSpectral = (strcmp(source, "yin") != 0);
	bool useYin = (strcmp(source, "spec") != 0);

	// Pass 1: pitch candidates, voicing clarity and energy for every frame
	Yin yin(sampleRate, frameSize, 150.0f, 2500.0f);
	SpectralPitch spectral(sampleRate, frameSize, 150.0f, 2500.0f);
	vector< vector<PitchCandidate> > frameCandidates(numFrames);
	vector<PitchCandidate> yinCandidates;
	vector<float> frameRms(numFrames);
	vector<float> frameClarity(numFrames);
	float meanRms = 0.0f;
	for (int t = 0; t < numFrames; t++)
	{
		if (* interrupted)
		{
			return notes;
		}
		* progress = 0.8f * (float) t / (float) numFrames;
		const float * frame = signal + t * hopSize;

		float clarity = 1.0f;
		if (useYin)
		{
			frameRms[t] = yin.analyze(frame, yinCandidates);
			clarity = 0.0f;
			for (size_t c = 0; c < yinCandidates.size(); c++)
			{
				if (yinCandidates[c].probability > clarity)
				{
					clarity = yinCandidates[c].probability;
				}
			}
		}

		if (useSpectral)
		{
			spectral.analyze(frame, frameCandidates[t]);
			if (!useYin)
			{
				float energy = 0.0f;
				for (int i = 0; i < frameSize; i++)
				{
					energy += frame[i] * frame[i];
				}
				frameRms[t] = sqrtf(energy / frameSize);
			}
			else
			{
				// Fuse: boost spectral candidates that YIN's time-domain
				// periodicity agrees with
				for (size_t s = 0; s < frameCandidates[t].size(); s++)
				{
					PitchCandidate & spectralCandidate = frameCandidates[t][s];
					float spectralMidi = midiFromFrequency(spectralCandidate.frequency);
					float support = 0.0f;
					for (size_t c = 0; c < yinCandidates.size(); c++)
					{
						float distance = midiFromFrequency(yinCandidates[c].frequency) - spectralMidi;
						if (distance < 0.5f && distance > -0.5f)
						{
							support += yinCandidates[c].probability;
						}
					}
					if (support > 1.0f)
					{
						support = 1.0f;
					}
					spectralCandidate.probability *= 0.6f + 0.8f * support;
				}
			}
		}
		else
		{
			frameCandidates[t] = yinCandidates;
		}
		frameClarity[t] = clarity;
		meanRms += frameRms[t];
	}
	meanRms /= numFrames;
	float silenceRms = meanRms * SILENCE_RMS_RATIO;

	float tuningOffset = estimateTuningOffset(frameCandidates);
	printf("tuning offset: %.1f cents\n", tuningOffset * 100.0f);

	// Emission log probabilities
	vector<float> emission(numFrames * NUM_STATES, LOG_FLOOR);
	for (int t = 0; t < numFrames; t++)
	{
		float * e = &emission[t * NUM_STATES];
		for (size_t c = 0; c < frameCandidates[t].size(); c++)
		{
			PitchCandidate & candidate = frameCandidates[t][c];
			float midi = midiFromFrequency(candidate.frequency) - tuningOffset;
			int low = (int) floorf(midi) - 1;
			int high = (int) ceilf(midi) + 1;
			for (int m = low; m <= high; m++)
			{
				if (m < MIN_MIDI || m > MAX_MIDI)
				{
					continue;
				}
				float distance = (midi - m) / EMISSION_SIGMA;
				float registerDistance = (m - REGISTER_CENTRE) / REGISTER_SIGMA;
				float p = candidate.probability * expf(-0.5f * distance * distance)
					* expf(-0.5f * registerDistance * registerDistance);
				int state = m - MIN_MIDI;
				// accumulate in linear domain via log-sum of max; simple max
				float logP = logf(p + 1e-9f);
				if (logP > e[state])
				{
					e[state] = logP;
				}
			}
		}
		// Silence state: likely when the frame is quiet or unpitched
		float unvoiced;
		if (frameRms[t] < silenceRms)
		{
			unvoiced = 1.0f;
		}
		else
		{
			// clarity is YIN's periodicity confidence (1 when YIN unused)
			unvoiced = 1.0f - frameClarity[t];
			// cap so silence never beats a clear pitch
			if (unvoiced > 0.9f)
			{
				unvoiced = 0.9f;
			}
			unvoiced = 0.05f + 0.5f * unvoiced;
		}
		e[SILENCE_STATE] = logf(unvoiced + 1e-9f);
	}

	// Viterbi
	vector<float> previous(NUM_STATES);
	vector<float> current(NUM_STATES);
	vector<short> backPointers(numFrames * NUM_STATES);
	for (int s = 0; s < NUM_STATES; s++)
	{
		previous[s] = emission[s];
	}
	for (int t = 1; t < numFrames; t++)
	{
		if (* interrupted)
		{
			return notes;
		}
		* progress = 0.8f + 0.2f * (float) t / (float) numFrames;
		short * bp = &backPointers[t * NUM_STATES];
		float * e = &emission[t * NUM_STATES];
		for (int s = 0; s < NUM_STATES; s++)
		{
			float best = -1e30f;
			short bestPrev = 0;
			for (int p = 0; p < NUM_STATES; p++)
			{
				float transition;
				if (p == SILENCE_STATE && s == SILENCE_STATE)
				{
					transition = SILENCE_SELF;
				}
				else if (p == SILENCE_STATE)
				{
					transition = SILENCE_TO_PITCH;
				}
				else if (s == SILENCE_STATE)
				{
					transition = PITCH_TO_SILENCE;
				}
				else if (p == s)
				{
					transition = SELF_TRANSITION;
				}
				else
				{
					int interval = p - s;
					if (interval < 0)
					{
						interval = -interval;
					}
					transition = INTERVAL_COST * interval - 1.0f;
				}
				float score = previous[p] + transition;
				if (score > best)
				{
					best = score;
					bestPrev = (short) p;
				}
			}
			current[s] = best + e[s];
			bp[s] = bestPrev;
		}
		previous = current;
	}

	// Backtrack
	vector<short> path(numFrames);
	short bestFinal = 0;
	for (int s = 1; s < NUM_STATES; s++)
	{
		if (previous[s] > previous[bestFinal])
		{
			bestFinal = (short) s;
		}
	}
	path[numFrames - 1] = bestFinal;
	for (int t = numFrames - 1; t > 0; t--)
	{
		path[t - 1] = backPointers[t * NUM_STATES + path[t]];
	}

	// Merge consecutive frames in the same state into note events.
	// A frame's pitch is attributed to its centre, not its start.
	float frameTime = (float) hopSize / (float) sampleRate;
	float frameCentre = 0.5f * (float) frameSize / (float) sampleRate;
	int runStart = 0;
	for (int t = 1; t <= numFrames; t++)
	{
		if (t == numFrames || path[t] != path[runStart])
		{
			MelodyNote note;
			note.onset = runStart * frameTime + frameCentre;
			note.duration = (t - runStart) * frameTime;
			if (path[runStart] == SILENCE_STATE)
			{
				note.midi = -1;
			}
			else
			{
				note.midi = path[runStart] + MIN_MIDI;
			}
			notes.push_back(note);
			runStart = t;
		}
	}

	* progress = 1.0f;
	return notes;
}
