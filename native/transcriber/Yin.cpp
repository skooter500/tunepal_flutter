/*
 *  Yin.cpp
 *  YIN pitch detection with cumulative mean normalisation and parabolic
 *  interpolation. Instead of committing to a single pitch per frame, all
 *  plausible local minima of the CMNDF are returned as weighted candidates
 *  so that the melody tracker can resolve octave and noise ambiguities
 *  with temporal context.
 */

#include "Yin.h"

#include <math.h>

using namespace std;

// CMNDF values below this make a candidate; the classic YIN threshold
// (0.1 - 0.15) is applied as a bonus rather than a hard cut so that noisy
// frames still yield candidates for the tracker to weigh up.
static const float CANDIDATE_THRESHOLD = 0.7f;
static const float YIN_THRESHOLD = 0.15f;

Yin::Yin(int sampleRate, int frameSize, float minFrequency, float maxFrequency)
{
	this->sampleRate = sampleRate;
	this->frameSize = frameSize;
	window = frameSize / 2;
	minTau = (int) (sampleRate / maxFrequency);
	if (minTau < 2)
	{
		minTau = 2;
	}
	maxTau = (int) (sampleRate / minFrequency);
	if (maxTau > window - 1)
	{
		maxTau = window - 1;
	}
	d.resize(maxTau + 1);
	cmndf.resize(maxTau + 1);
}

float Yin::analyze(const float * frame, vector<PitchCandidate> & candidates)
{
	candidates.clear();

	float energy = 0.0f;
	for (int i = 0; i < frameSize; i++)
	{
		energy += frame[i] * frame[i];
	}
	float rms = sqrtf(energy / frameSize);

	// Difference function over the integration window
	for (int tau = 1; tau <= maxTau; tau++)
	{
		float sum = 0.0f;
		for (int i = 0; i < window; i++)
		{
			float delta = frame[i] - frame[i + tau];
			sum += delta * delta;
		}
		d[tau] = sum;
	}

	// Cumulative mean normalised difference function
	cmndf[0] = 1.0f;
	float runningSum = 0.0f;
	for (int tau = 1; tau <= maxTau; tau++)
	{
		runningSum += d[tau];
		if (runningSum > 0.0f)
		{
			cmndf[tau] = d[tau] * tau / runningSum;
		}
		else
		{
			cmndf[tau] = 1.0f;
		}
	}

	// Find the first minimum below the classic YIN threshold, to reward later
	int firstDeepTau = -1;
	for (int tau = minTau; tau < maxTau; tau++)
	{
		if (cmndf[tau] < YIN_THRESHOLD && cmndf[tau] <= cmndf[tau + 1])
		{
			firstDeepTau = tau;
			break;
		}
	}

	// Collect all local minima below the candidate threshold
	for (int tau = minTau; tau < maxTau; tau++)
	{
		if (cmndf[tau] < CANDIDATE_THRESHOLD
			&& cmndf[tau] <= cmndf[tau - 1]
			&& cmndf[tau] <= cmndf[tau + 1])
		{
			// Parabolic interpolation around the minimum
			float betterTau = (float) tau;
			float y1 = cmndf[tau - 1];
			float y2 = cmndf[tau];
			float y3 = cmndf[tau + 1];
			float denom = 2.0f * (y1 - 2.0f * y2 + y3);
			if (denom > 0.0f)
			{
				betterTau += (y1 - y3) / denom;
			}

			PitchCandidate candidate;
			candidate.frequency = (float) sampleRate / betterTau;
			float clarity = 1.0f - cmndf[tau];
			candidate.probability = clarity * clarity;
			// The first dip below the YIN threshold is the classic YIN
			// answer; favour it against subharmonics at multiples of tau
			if (tau == firstDeepTau)
			{
				candidate.probability *= 1.5f;
			}
			candidates.push_back(candidate);

			// Skip past the trough so shoulders don't double-count
			while (tau < maxTau - 1 && cmndf[tau + 1] <= cmndf[tau])
			{
				tau++;
			}
		}
	}

	return rms;
}
