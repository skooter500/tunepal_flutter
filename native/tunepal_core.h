// C API of the Tunepal core, called from Dart (lib/core/native.dart).
// Buffers returned through char* or float** are released with tp_free.
#pragma once
#include <stdint.h>

#if defined(_WIN32)
#define TP_API __declspec(dllexport)
#else
#define TP_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

TP_API void tp_free(void *p);

// --- Transcription. Samples are mono, 22050 Hz, on the 16-bit scale. ---
TP_API char *tp_transcribe(const float *samples, int32_t count, int32_t fundamental);
// Finds the music between any quiet at the start and end of a recording, such as
// a player picking up their instrument. The range is from start up to end.
TP_API void tp_music_range(const float *samples, int32_t count, int32_t *start, int32_t *end);
// How many samples there are since the music started, or 0 if it hasn't yet.
TP_API int32_t tp_music_heard(const float *samples, int32_t count);
// Decodes a wav, mp3 or flac file to that format. Returns the sample count, or -1.
TP_API int32_t tp_decode_file(const char *path, float **out);

// --- Search by playing ---
typedef struct tp_index tp_index;
// Key i is keys[offsets[i] .. offsets[i + 1]].
TP_API tp_index *tp_index_create(const uint8_t *keys, const int32_t *offsets,
                                 const int32_t *sources, const uint8_t *meters,
                                 int32_t count);
TP_API void tp_index_free(tp_index *index);
// Best matches first, ties in key order. sources == NULL and meter == 0 mean
// "no filter". Returns the number of results written.
TP_API int32_t tp_index_search(const tp_index *index, const char *query,
                               const int32_t *sources, int32_t source_count,
                               uint8_t meter, int32_t limit,
                               int32_t *out_keys, int32_t *out_distances);

// --- JavaScript, for abc2svg. The context has no file or network access. ---
typedef struct tp_js tp_js;
TP_API tp_js *tp_js_create(void);
TP_API void tp_js_free(tp_js *js);
// Returns "+" followed by the result, or "!" followed by the error.
TP_API char *tp_js_eval(tp_js *js, const char *code, int32_t length, const char *name);

// --- Synth ---
// events holds (seconds, duration, midi pitch, program, loudness) per note, with
// loudness up to 1. Renders
// stereo 16-bit samples covering seconds plus tail. Returns the frame count, or -1.
TP_API int32_t tp_synth_render(const uint8_t *sf2, int32_t sf2_length,
                               const float *events, int32_t event_count,
                               float seconds, float tail, int32_t rate, int16_t **out);

// --- Audio devices. Return 0 on success, else a miniaudio error code. ---
TP_API int32_t tp_record_start(float seconds);
// Samples captured so far; level is the recent peak, 0 to 1. music is as
// tp_music_heard returns.
TP_API int32_t tp_record_poll(float *level, int32_t *music);
TP_API void tp_record_stop(void);
TP_API int32_t tp_record_read(float *out, int32_t capacity);

// Takes ownership of each pcm, from tp_synth_render, and plays them one after
// another, each repeats times. With repeats 0 the first loops forever. The frames
// after loop_frames are the ringing tail, mixed into whatever comes next.
TP_API int32_t tp_play_load(int16_t **pcm, const int32_t *frames, const int32_t *loop_frames,
                            int32_t count, int32_t repeats, int32_t start_frame);
TP_API int32_t tp_play_start(int32_t rate);
// Frames since the beginning of everything, repeats included, or since the start
// of the loop. It stops rising at the end.
TP_API int32_t tp_play_position(void);
// What the audio device calls for more sound. For tests.
TP_API void tp_play_mix(float *out, int32_t frames);
TP_API void tp_play_stop(void);
TP_API const char *tp_audio_error(int32_t code);

#ifdef __cplusplus
}
#endif
