/*
 *  Yin.h
 *  YIN pitch detection (de Cheveigne & Kawahara 2002) returning multiple
 *  weighted pitch candidates per frame for HMM tracking.
 */

#pragma once

#include <vector>

struct PitchCandidate
{
	float frequency;
	float probability;
};

class Yin
{
private:
	int sampleRate;
	int frameSize;
	int window;        // integration window (frameSize / 2)
	int minTau;
	int maxTau;
	std::vector<float> d;      // difference function
	std::vector<float> cmndf;  // cumulative mean normalised difference
public:
	Yin(int sampleRate, int frameSize, float minFrequency, float maxFrequency);
	// Analyses one frame of frameSize samples. Fills candidates (may be
	// empty for unpitched frames) and returns the RMS energy of the frame.
	float analyze(const float * frame, std::vector<PitchCandidate> & candidates);
};
