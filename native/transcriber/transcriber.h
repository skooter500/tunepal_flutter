/*
 *  transcriber.h
 *  recording
 *
 *  Created by Bryan Duggan on 16/01/2010.
 *  Copyright 2010 __MyCompanyName__. All rights reserved.
 *
 */

#pragma once

#include <string>
#include <vector>

using namespace std;

class TranscribedNote
{
public:
	string spelling;
	float frequency;
	float duration;
	float onset;
	float qq;
	int midi; // MIDI note number, -1 for silence

	TranscribedNote()
	{
		frequency = 0.0f;
		duration = 0.0f;
		onset = 0.0f;
		qq = 0.0f;
		midi = -1;
	}
};

class Transcriber  {
private:
	float * signal;
	int numSamples;
	vector<TranscribedNote> notes;
	string transcription;
public:
	void setSignal(float * signal, int numSamples);
	// YIN + Viterbi melody tracking (default)
	string transcribe(float * progress, bool * interrupted, bool midi);
	// Original frame-wise harmonicity pitch picker, kept for comparison
	string transcribeLegacy(float * progress, bool * interrupted, bool midi);
	void postProcess(bool);
	void printTranscription();
	const vector<TranscribedNote> & getNotes() const { return notes; }
	Transcriber(char * audioData, int numSamples);
    Transcriber();
	~Transcriber();
};
