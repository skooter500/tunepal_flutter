/*
 *  SpectralPitch.cpp
 *
 *  Harmonic summation pitch salience. Each spectral peak is scored by the
 *  amplitude found near its integer harmonics, with geometric decay so that
 *  low partials count most. Peak frequencies are refined with parabolic
 *  interpolation, giving a few-cent resolution despite the coarse FFT grid.
 */

#include "SpectralPitch.h"
#include "FFT.h"

#include <math.h>
#include <string.h>
#include <algorithm>

using namespace std;

static const int NUM_HARMONICS = 10;
static const float HARMONIC_DECAY = 0.85f;
// search half-width around each harmonic, as a fraction of its frequency
static const float HARMONIC_TOLERANCE = 0.02f;
static const int MAX_CANDIDATES = 8;

SpectralPitch::SpectralPitch(int sampleRate, int frameSize, float minFrequency, float maxFrequency)
{
	this->sampleRate = sampleRate;
	this->frameSize = frameSize;
	this->minFrequency = minFrequency;
	this->maxFrequency = maxFrequency;
	fftSize = frameSize * 2; // zero-padded for a finer grid
	buffer.resize(fftSize);
	spectrum.resize(fftSize / 2);
	amplitude.resize(fftSize / 2);
}

static bool byProbability(const PitchCandidate & a, const PitchCandidate & b)
{
	return a.probability > b.probability;
}

void SpectralPitch::analyze(const float * frame, vector<PitchCandidate> & candidates)
{
	candidates.clear();

	memcpy(&buffer[0], frame, sizeof(float) * frameSize);
	memset(&buffer[frameSize], 0, sizeof(float) * (fftSize - frameSize));
	WindowFunc(HANNING, frameSize, &buffer[0]);
	PowerSpectrum(fftSize, &buffer[0], &spectrum[0]);

	int numBins = fftSize / 2;
	float binWidth = (float) sampleRate / (float) fftSize;
	float maxAmplitude = 0.0f;
	for (int k = 0; k < numBins; k++)
	{
		amplitude[k] = sqrtf(spectrum[k]);
		if (amplitude[k] > maxAmplitude)
		{
			maxAmplitude = amplitude[k];
		}
	}
	if (maxAmplitude <= 0.0f)
	{
		return;
	}

	// Pitch candidates are spectral peaks in the melody range
	int minBin = (int) (minFrequency / binWidth);
	int maxBin = (int) (maxFrequency / binWidth);
	if (minBin < 2)
	{
		minBin = 2;
	}
	if (maxBin > numBins - 2)
	{
		maxBin = numBins - 2;
	}

	float bestSalience = 0.0f;
	for (int k = minBin; k <= maxBin; k++)
	{
		if (amplitude[k] < amplitude[k - 1] || amplitude[k] < amplitude[k + 1])
		{
			continue;
		}
		if (amplitude[k] < 0.01f * maxAmplitude)
		{
			continue;
		}

		// Parabolic interpolation of the peak position
		float y1 = amplitude[k - 1];
		float y2 = amplitude[k];
		float y3 = amplitude[k + 1];
		float denom = y1 - 2.0f * y2 + y3;
		float shift = 0.0f;
		if (denom < 0.0f)
		{
			shift = 0.5f * (y1 - y3) / denom;
		}
		float frequency = (k + shift) * binWidth;

		// Harmonic summation: amplitude near each integer multiple
		float salience = 0.0f;
		float weight = 1.0f;
		for (int h = 1; h <= NUM_HARMONICS; h++)
		{
			float harmonic = frequency * h;
			int low = (int) ((harmonic * (1.0f - HARMONIC_TOLERANCE)) / binWidth);
			int high = (int) ((harmonic * (1.0f + HARMONIC_TOLERANCE)) / binWidth) + 1;
			if (low >= numBins)
			{
				break;
			}
			if (high >= numBins)
			{
				high = numBins - 1;
			}
			float best = 0.0f;
			for (int b = low; b <= high; b++)
			{
				if (amplitude[b] > best)
				{
					best = amplitude[b];
				}
			}
			salience += weight * best;
			weight *= HARMONIC_DECAY;
		}

		PitchCandidate candidate;
		candidate.frequency = frequency;
		candidate.probability = salience;
		candidates.push_back(candidate);
		if (salience > bestSalience)
		{
			bestSalience = salience;
		}
	}

	if (bestSalience <= 0.0f)
	{
		candidates.clear();
		return;
	}

	// Normalise, sharpen and keep the strongest few
	sort(candidates.begin(), candidates.end(), byProbability);
	if ((int) candidates.size() > MAX_CANDIDATES)
	{
		candidates.resize(MAX_CANDIDATES);
	}
	for (size_t i = 0; i < candidates.size(); i++)
	{
		float p = candidates[i].probability / bestSalience;
		candidates[i].probability = p * p;
	}
}
