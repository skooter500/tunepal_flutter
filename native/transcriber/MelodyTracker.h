/*
 *  MelodyTracker.h
 *  Frame-level YIN pitch candidates decoded into a monophonic note sequence
 *  with an HMM (Viterbi) over semitone states plus a silence state. Temporal
 *  continuity resolves the octave errors, noise flips and drone ambiguity
 *  that per-frame greedy pitch pickers suffer from.
 */

#pragma once

#include <vector>

struct MelodyNote
{
	float onset;     // seconds
	float duration;  // seconds
	int midi;        // MIDI note number, or -1 for silence / breath
};

class MelodyTracker
{
private:
	int sampleRate;
	int frameSize;
	int hopSize;
public:
	MelodyTracker(int sampleRate, int frameSize, int hopSize);
	// Decodes the signal into a sequence of notes and silences. progress is
	// updated from 0 to 1; setting *interrupted aborts and returns
	// the notes found so far.
	std::vector<MelodyNote> track(const float * signal, int numSamples,
		float * progress, bool * interrupted);
};
