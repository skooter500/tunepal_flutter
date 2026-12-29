/*
 *  SpectralPitch.h
 *  Frequency-domain pitch candidate generation by harmonic summation over a
 *  zero-padded, interpolated power spectrum. More robust than time-domain
 *  periodicity on heterophonic session recordings, where several instruments
 *  sound the melody in different octaves at once.
 */

#pragma once

#include <vector>
#include "Yin.h"   // PitchCandidate

class SpectralPitch
{
private:
	int sampleRate;
	int frameSize;
	int fftSize;
	float minFrequency;
	float maxFrequency;
	std::vector<float> buffer;
	std::vector<float> spectrum;
	std::vector<float> amplitude;
public:
	SpectralPitch(int sampleRate, int frameSize, float minFrequency, float maxFrequency);
	// Fills candidates with harmonically supported pitch estimates,
	// probabilities normalised so the strongest candidate is 1.
	void analyze(const float * frame, std::vector<PitchCandidate> & candidates);
};
