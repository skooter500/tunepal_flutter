/*
 * Developer : Bryan Duggan (bryan.duggan@dit.ie)
 * All code (c)2010 Dublin Institute of Technology. All rights reserved
 */

#include "transcriber.h"
#include "tunepalconstants.h"
#include "pitchspeller.h"
#include "FuzzyHistogram.h"
#include "FFT.h"
#include "PitchDetector.h"
#include "MelodyTracker.h"

#include <vector>

#include <math.h>
#include <string.h>
#include <iostream>


using namespace std;

static float frequencyFromMidi(int midi)
{
	return 440.0f * powf(2.0f, (midi - 69) / 12.0f);
}

void Transcriber::setSignal(float * signal, int numSamples)
{
	this->signal = signal;
	this->numSamples = numSamples;
}

string Transcriber::transcribe(float * progress, bool * interrupted, bool midi)
{
	PitchSpeller speller;
	speller.makeScale("major");
	speller.makeMidiNotes();

	// hop of 256 samples (~12ms) for onset precision
	MelodyTracker tracker(SAMPLE_RATE, (int) FRAME_SIZE, (int) FRAME_SIZE / 8);
	vector<MelodyNote> melody = tracker.track(signal, numSamples, progress, interrupted);
	if (* interrupted)
	{
		return "";
	}

	notes.clear();
	string lastNote;
	for (size_t i = 0; i < melody.size(); i++)
	{
		TranscribedNote note;
		note.onset = melody[i].onset;
		note.duration = melody[i].duration;
		note.midi = melody[i].midi;
		if (melody[i].midi < 0)
		{
			note.spelling = "Z";
			note.frequency = 0.0f;
		}
		else
		{
			note.frequency = frequencyFromMidi(melody[i].midi);
			if (midi)
			{
				note.spelling = speller.spellFrequencyAsMidi(note.frequency);
			}
			else
			{
				note.spelling = speller.spellFrequency(note.frequency);
			}
		}
		// The tracker distinguishes semitones; the speller folds these onto
		// the playable scale, which can produce adjacent notes of identical
		// spelling. Merge them, as annotations do.
		if (notes.size() > 0 && note.spelling == notes[notes.size() - 1].spelling)
		{
			notes[notes.size() - 1].duration += note.duration;
			continue;
		}
		notes.push_back(note);
	}

	postProcess(midi);
	printf("transcription: %s\n", transcription.c_str());
	return transcription;
}

string Transcriber::transcribeLegacy(float * progress, bool * interrupted, bool midi)
{
	PitchSpeller speller;
	string lastNote;
	speller.makeScale("major");
    speller.makeMidiNotes();
	float spectrum[(int) FRAME_SIZE / 2];
	float frame[(int) FRAME_SIZE];
	int hopSize = (int) (FRAME_SIZE * (1.0f - OVERLAP));

	int numHops = numSamples / hopSize;

	notes.clear();
	int i;
	for (i = 0 ; i < numHops ; i ++)
	{
		int startAt = hopSize * i;
		* progress = (float) i / (float) numHops;
		if (* interrupted)
		{
			return "";
		}

		// can we get another frame out without going over?
		if (startAt + FRAME_SIZE >= numSamples)
		{
			break;
		}

		// window a copy of the frame: overlapping frames share samples,
		// so windowing the signal in place would distort later frames
		memcpy(frame, signal + startAt, sizeof(float) * (int) FRAME_SIZE);
		WindowFunc(HANNING, FRAME_SIZE, frame);
		PowerSpectrum(FRAME_SIZE, frame, spectrum);

		float frequency = mikelsFrequency(spectrum, FRAME_SIZE / 2, SAMPLE_RATE, FRAME_SIZE);
        string currentNote;
		if (midi)
        {
             currentNote = speller.spellFrequencyAsMidi(frequency);
        }
        else {
            currentNote = speller.spellFrequency(frequency);
        }
        if (currentNote != lastNote)
        {
            TranscribedNote note;
            note.spelling = currentNote;
            note.frequency = frequency;
            note.onset = ((float) startAt + FRAME_SIZE / 2) / SAMPLE_RATE;
            if (frequency > 0 && currentNote != "Z")
            {
                note.midi = (int) floorf(69.0f + 12.0f * log2f(frequency / 440.0f) + 0.5f);
            }
            lastNote = currentNote;
            notes.push_back(note);
        }

	}
	numHops = i;
	postProcess(midi);
	printf("transcription: %s\n", transcription.c_str());
	return transcription;
}

void Transcriber::printTranscription()
{
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		printf("%s %f %f %f %f\n", notes[i].spelling.c_str(), notes[i].frequency, notes[i].qq, notes[i].onset, notes[i].duration);
	}

}

void Transcriber::postProcess(bool midi)
{
	transcription = "";
	if (notes.size() == 0)
	{
		return;
	}
	// put in the durations
	for (int i = 0 ; i + 1 < notes.size() ; i ++)
	{
		notes[i].duration = notes[i + 1].onset - notes[i].onset;
	}
	// The last note runs to the end of the recorded signal
	notes[notes.size() - 1].duration = ((float) numSamples / SAMPLE_RATE) - notes[notes.size() - 1].onset;

	FuzzyHistogram fuzzyHistogram;
	vector<float> durations(notes.size());
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		durations[i] = notes[i].duration;
	}
	float quaverLength = fuzzyHistogram.calculatePeek(&durations[0], notes.size(), 0.33f, 0.1f);

	// Ornamentation Filtering (Duggan 2009, section 6.4.1): notes shorter
	// than half a quaver are ornaments (cuts, taps, rolls) or noise. An
	// ornament takes its duration from the note it precedes, so merge each
	// one into the following note.
	vector<TranscribedNote> filtered;
	float carryDuration = 0.0f;
	float carryOnset = -1.0f;
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		float qq = floorf(notes[i].duration / quaverLength + 0.5f);
		if (qq < 1.0f && i + 1 < (int) notes.size())
		{
			if (carryOnset < 0.0f)
			{
				carryOnset = notes[i].onset;
			}
			carryDuration += notes[i].duration;
			continue;
		}
		TranscribedNote note = notes[i];
		if (carryOnset >= 0.0f)
		{
			note.onset = carryOnset;
			note.duration += carryDuration;
			carryOnset = -1.0f;
			carryDuration = 0.0f;
		}
		// merge with the previous note if the ornament was all that split them
		if (filtered.size() > 0 && note.spelling == filtered[filtered.size() - 1].spelling)
		{
			filtered[filtered.size() - 1].duration += note.duration;
		}
		else
		{
			filtered.push_back(note);
		}
	}
	notes = filtered;
	if (notes.size() == 0)
	{
		return;
	}

	// Re-estimate the quaver now that ornaments are gone
	durations.resize(notes.size());
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		durations[i] = notes[i].duration;
	}
	quaverLength = fuzzyHistogram.calculatePeek(&durations[0], notes.size(), 0.33f, 0.1f);
	printf("quaverLength %f\n", quaverLength);

	// Now calculate the quaver quantisation for each note
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		notes[i].qq = round((float)notes[i].duration / (float)quaverLength);
	}

	//Convert the sequence of notes to a string, removing the 0 durations and expanding the multiople durations
	bool pastSilence = false;
	for (int i = 0 ; i < notes.size() ; i ++)
	{
		// Skip Z's at the start
		if (notes[i].spelling != "Z")
		{
			pastSilence = true;
		}
		for (int j = 0 ; j < notes[i].qq ; j ++)
		{
			if (pastSilence)
			{
				if (notes[i].spelling != "Z")
				{
					transcription += notes[i].spelling;
				}
                if (midi && notes[i].spelling != "Z")
                {
                    transcription += ",";
                }
			}
		}
	}
	// Remove Z's at the end
	if (transcription.size() > 0)
	{
		int i = transcription.size() - 1;
		while (i > 0)
		{
			if (transcription[i] == 'Z')
			{
				transcription.erase(i, 1);
				i --;
			}
			else
			{
				break;
			}
		}
	}
	// Count the Z's
	if (transcription.size() > 0)
	{
		int numZ = 0;
		for (int i = 0 ; i < transcription.size() ; i ++)
		{
			if (transcription[i] == 'Z')
			{
				numZ ++;
			}
		}
		// If more than 50%, we heard mostly silence
		float normalZ = (float) numZ / (float) transcription.size();
		if (normalZ > 0.5f)
		{
			printf("Transcription is mostly silence, so I'm removing all the notes\n");
			transcription = "";
		}
	}
}

Transcriber::Transcriber()
{
    numSamples = SAMPLE_RATE * SAMPLE_TIME;
}

Transcriber::Transcriber(char * audioData, int numSamples)
{
	signal = new float[numSamples];
	for (int signalIndex = 0 ; signalIndex < numSamples; signalIndex ++)
	{
		signal[signalIndex] = ((audioData[(signalIndex * 2) + 1] << 8) | (audioData[signalIndex * 2] & 0xff));
	}

	this->numSamples = numSamples;
}

Transcriber::~Transcriber()
{
	//delete signal;
}
