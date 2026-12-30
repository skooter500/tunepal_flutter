// Audio capture, playback, file decoding and MIDI synthesis.
#include "tunepal_core.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

#define TSF_IMPLEMENTATION
#include "tsf.h"

#define RECORD_RATE 22050
#define SAMPLE_SCALE 32768.0f // the transcriber works on the 16-bit scale

const char *tp_audio_error(int32_t code) { return ma_result_description((ma_result) code); }

int32_t tp_decode_file(const char *path, float **out)
{
	ma_decoder_config config = ma_decoder_config_init(ma_format_f32, 1, RECORD_RATE);
	ma_uint64 frames = 0;
	void *pcm = NULL;
	if (ma_decode_file(path, &config, &frames, &pcm) != MA_SUCCESS) return -1;
	*out = (float *) malloc((size_t) frames * sizeof(float) + 1);
	for (ma_uint64 i = 0; i < frames; i++) (*out)[i] = ((float *) pcm)[i] * SAMPLE_SCALE;
	ma_free(pcm, NULL);
	return (int32_t) frames;
}

// One context for both directions. On iOS the app manages the audio session
// itself (AppDelegate.swift), to turn the system's voice processing off.
static ma_context *audio_context(void)
{
	static ma_context context;
	static int ready = 0;
	if (!ready)
	{
		ma_context_config config = ma_context_config_init();
		config.coreaudio.sessionCategory = ma_ios_session_category_none;
		config.coreaudio.noAudioSessionActivate = MA_TRUE;
		config.coreaudio.noAudioSessionDeactivate = MA_TRUE;
		if (ma_context_init(NULL, 0, &config, &context) != MA_SUCCESS) return NULL;
		ready = 1;
	}
	return &context;
}

// --- Recording ---

static ma_device record_device;
static int record_open = 0;
static float *record_buffer = NULL;
static ma_uint32 record_capacity = 0;
static ma_uint32 record_count = 0; // atomic
static float record_level = 0;     // atomic

static void on_record(ma_device *device, void *output, const void *input, ma_uint32 frames)
{
	(void) device;
	(void) output;
	const ma_uint32 count = record_count;
	const ma_uint32 room = record_capacity - count;
	float peak = 0;
	if (frames > room) frames = room;
	for (ma_uint32 i = 0; i < frames; i++)
	{
		const float sample = ((const float *) input)[i];
		if (fabsf(sample) > peak) peak = fabsf(sample);
		record_buffer[count + i] = sample * SAMPLE_SCALE;
	}
	ma_atomic_store_f32(&record_level, peak);
	ma_atomic_store_32(&record_count, count + frames);
}

void tp_record_stop(void)
{
	if (record_open) ma_device_uninit(&record_device);
	record_open = 0;
}

int32_t tp_record_start(float seconds)
{
	tp_record_stop();
	free(record_buffer);
	record_capacity = (ma_uint32) (seconds * RECORD_RATE);
	record_buffer = (float *) calloc(record_capacity, sizeof(float));
	record_count = 0;
	record_level = 0;

	ma_device_config config = ma_device_config_init(ma_device_type_capture);
	config.capture.format = ma_format_f32;
	config.capture.channels = 1;
	config.sampleRate = RECORD_RATE;
	config.dataCallback = on_record;
	// The microphone source the original Android app uses, so that both hear alike
	config.aaudio.inputPreset = ma_aaudio_input_preset_generic;
	config.opensl.recordingPreset = ma_opensl_recording_preset_generic;
	// Bigger buffers, which are less likely to drop anything
	config.performanceProfile = ma_performance_profile_conservative;
	ma_result result = ma_device_init(audio_context(), &config, &record_device);
	if (result != MA_SUCCESS) return result;
	record_open = 1;
	result = ma_device_start(&record_device);
	if (result != MA_SUCCESS) tp_record_stop();
	return result;
}

int32_t tp_record_poll(float *level, int32_t *music)
{
	const int32_t count = (int32_t) ma_atomic_load_32(&record_count);
	*level = ma_atomic_load_f32(&record_level);
	// The callback only writes past count
	*music = tp_music_heard(record_buffer, count);
	return count;
}

int32_t tp_record_read(float *out, int32_t capacity)
{
	const int32_t count = (int32_t) ma_atomic_load_32(&record_count);
	const int32_t n = count < capacity ? count : capacity;
	memcpy(out, record_buffer, (size_t) n * sizeof(float));
	return n;
}

// --- Playback ---

typedef struct
{
	int16_t *pcm;
	ma_uint32 frames, loop;
} play_part;

static ma_device play_device;
static int play_open = 0;
static play_part *play_parts = NULL;
static int play_count = 0;
static int play_repeats;        // of each part, or 0 to loop the first forever
static int play_index, play_pass;
static ma_uint32 play_cursor;   // in the part
static ma_uint32 play_position; // atomic: see tp_play_position
static const int16_t *play_tail;
static ma_uint32 play_tail_left;

void tp_play_mix(float *out, int32_t frames)
{
	static const float SCALE = 1.0f / 32768;
	ma_uint32 position = play_position;
	for (int32_t i = 0; i < frames; i++)
	{
		float left = 0, right = 0;
		if (play_tail_left > 0)
		{
			left = play_tail[0];
			right = play_tail[1];
			play_tail += 2;
			play_tail_left--;
		}
		if (play_index < play_count)
		{
			const play_part *part = &play_parts[play_index];
			left += part->pcm[play_cursor * 2];
			right += part->pcm[play_cursor * 2 + 1];
			position++;
			if (++play_cursor >= part->loop)
			{
				// The end rings on over whatever comes next
				play_tail = part->pcm + (size_t) part->loop * 2;
				play_tail_left = part->frames - part->loop;
				play_cursor = 0;
				if (play_repeats == 0) position = 0;
				else if (++play_pass >= play_repeats)
				{
					play_pass = 0;
					play_index++;
				}
			}
		}
		out[i * 2] = left * SCALE;
		out[i * 2 + 1] = right * SCALE;
	}
	ma_atomic_store_32(&play_position, position);
}

static void on_play(ma_device *device, void *output, const void *input, ma_uint32 frames)
{
	(void) device;
	(void) input;
	tp_play_mix((float *) output, (int32_t) frames);
}

void tp_play_stop(void)
{
	if (play_open) ma_device_uninit(&play_device);
	play_open = 0;
	for (int i = 0; i < play_count; i++) free(play_parts[i].pcm);
	free(play_parts);
	play_parts = NULL;
	play_count = 0;
	play_tail_left = 0;
}

int32_t tp_play_load(int16_t **pcm, const int32_t *frames, const int32_t *loop_frames,
                     int32_t count, int32_t repeats, int32_t start_frame)
{
	tp_play_stop();
	int valid = count > 0;
	for (int i = 0; i < count; i++)
		if (loop_frames[i] <= 0 || loop_frames[i] > frames[i]) valid = 0;
	if (!valid)
	{
		for (int i = 0; i < count; i++) free(pcm[i]);
		return MA_INVALID_ARGS;
	}
	play_parts = (play_part *) malloc(sizeof(play_part) * (size_t) count);
	for (int i = 0; i < count; i++)
	{
		play_part part = {pcm[i], (ma_uint32) frames[i], (ma_uint32) loop_frames[i]};
		play_parts[i] = part;
	}
	play_count = count;
	play_repeats = repeats;
	play_index = play_pass = 0;

	ma_uint32 at = start_frame > 0 ? (ma_uint32) start_frame : 0;
	if (repeats == 0) at %= play_parts[0].loop;
	play_position = at;
	while (repeats > 0 && play_index < count && at >= play_parts[play_index].loop)
	{
		at -= play_parts[play_index].loop;
		if (++play_pass >= repeats)
		{
			play_pass = 0;
			play_index++;
		}
	}
	play_cursor = at;
	return MA_SUCCESS;
}

int32_t tp_play_start(int32_t rate)
{
	ma_device_config config = ma_device_config_init(ma_device_type_playback);
	config.playback.format = ma_format_f32;
	config.playback.channels = 2;
	config.sampleRate = (ma_uint32) rate;
	config.dataCallback = on_play;
	ma_result result = ma_device_init(audio_context(), &config, &play_device);
	if (result == MA_SUCCESS)
	{
		play_open = 1;
		result = ma_device_start(&play_device);
	}
	if (result != MA_SUCCESS) tp_play_stop();
	return result;
}

int32_t tp_play_position(void) { return (int32_t) ma_atomic_load_32(&play_position); }

// --- Synth ---

typedef struct
{
	int32_t frame;
	int32_t on;
	int32_t key;
	int32_t program;
	float loudness;
} synth_event;

// Note-offs come first, so that a repeated note is struck again
static int by_frame(const void *a, const void *b)
{
	const synth_event *x = (const synth_event *) a, *y = (const synth_event *) b;
	if (x->frame != y->frame) return x->frame < y->frame ? -1 : 1;
	return x->on - y->on;
}

int32_t tp_synth_render(const uint8_t *sf2, int32_t sf2_length, const float *events,
                        int32_t event_count, float seconds, float tail, int32_t rate, int16_t **out)
{
	const int32_t frames = (int32_t) ((seconds + tail) * rate);
	tsf *synth = tsf_load_memory(sf2, sf2_length);
	if (!synth || frames <= 0)
	{
		tsf_close(synth);
		return -1;
	}
	tsf_set_output(synth, TSF_STEREO_INTERLEAVED, rate, 0);

	synth_event *queue = (synth_event *) malloc(sizeof(synth_event) * 2 * (size_t) (event_count + 1));
	for (int32_t i = 0; i < event_count; i++)
	{
		const float *e = events + i * 5;
		const int32_t start = (int32_t) (e[0] * rate);
		int32_t length = (int32_t) (e[1] * rate);
		if (length < 1) length = 1;
		const int32_t program = tsf_get_presetindex(synth, 0, (int) e[3]);
		const int32_t key = (int32_t) lroundf(e[2]);
		synth_event on = {start, 1, key, program < 0 ? 0 : program, e[4]};
		synth_event off = on;
		off.frame = start + length;
		off.on = 0;
		queue[i * 2] = on;
		queue[i * 2 + 1] = off;
	}
	qsort(queue, (size_t) event_count * 2, sizeof(synth_event), by_frame);

	float *pcm = (float *) calloc((size_t) frames * 2, sizeof(float));
	int32_t at = 0;
	for (int32_t i = 0; i < event_count * 2; i++)
	{
		int32_t until = queue[i].frame < frames ? queue[i].frame : frames;
		if (until > at)
		{
			tsf_render_float(synth, pcm + (size_t) at * 2, until - at, 0);
			at = until;
		}
		if (queue[i].on) tsf_note_on(synth, queue[i].program, queue[i].key, queue[i].loudness);
		else tsf_note_off(synth, queue[i].program, queue[i].key);
	}
	if (frames > at) tsf_render_float(synth, pcm + (size_t) at * 2, frames - at, 0);

	float peak = 0;
	double power = 0;
	for (int32_t i = 0; i < frames * 2; i++)
	{
		if (fabsf(pcm[i]) > peak) peak = fabsf(pcm[i]);
		power += (double) pcm[i] * pcm[i];
	}
	const float average = (float) sqrt(power / (frames * 2.0));
	// Headroom for the tail overlapping the start of the loop, and no louder on
	// average than the other instruments for a steady one such as the whistle.
	// 16 bits, as a set can be several minutes long
	const float gain = peak > 0 ? 32767 * fminf(0.7f / peak, 0.19f / average) : 0;
	int16_t *packed = (int16_t *) malloc(sizeof(int16_t) * 2 * (size_t) frames);
	for (int32_t i = 0; i < frames * 2; i++) packed[i] = (int16_t) lroundf(pcm[i] * gain);
	free(pcm);

	free(queue);
	tsf_close(synth);
	*out = packed;
	return frames;
}
