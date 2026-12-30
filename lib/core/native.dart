// Bindings to native/tunepal_core.h. The build hook registers the library
// under this file's name.
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

@Native<Void Function(Pointer<Void>)>(symbol: 'tp_free')
external void _free(Pointer<Void> pointer);

@Native<Pointer<Utf8> Function(Pointer<Float>, Int32, Int32)>(
  symbol: 'tp_transcribe',
)
external Pointer<Utf8> _transcribe(
  Pointer<Float> samples,
  int count,
  int fundamental,
);

@Native<Int32 Function(Pointer<Utf8>, Pointer<Pointer<Float>>)>(
  symbol: 'tp_decode_file',
)
external int _decodeFile(Pointer<Utf8> path, Pointer<Pointer<Float>> out);

@Native<
  Pointer<Void> Function(
    Pointer<Uint8>,
    Pointer<Int32>,
    Pointer<Int32>,
    Pointer<Uint8>,
    Int32,
  )
>(symbol: 'tp_index_create')
external Pointer<Void> _indexCreate(
  Pointer<Uint8> keys,
  Pointer<Int32> offsets,
  Pointer<Int32> sources,
  Pointer<Uint8> meters,
  int count,
);

@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Utf8>,
    Pointer<Int32>,
    Int32,
    Uint8,
    Int32,
    Pointer<Int32>,
    Pointer<Int32>,
  )
>(symbol: 'tp_index_search')
external int _indexSearch(
  Pointer<Void> index,
  Pointer<Utf8> query,
  Pointer<Int32> sources,
  int sourceCount,
  int meter,
  int limit,
  Pointer<Int32> outKeys,
  Pointer<Int32> outDistances,
);

@Native<Pointer<Void> Function()>(symbol: 'tp_js_create')
external Pointer<Void> _jsCreate();

@Native<Void Function(Pointer<Void>)>(symbol: 'tp_js_free')
external void _jsFree(Pointer<Void> js);

@Native<
  Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Int32, Pointer<Utf8>)
>(symbol: 'tp_js_eval')
external Pointer<Utf8> _jsEval(
  Pointer<Void> js,
  Pointer<Utf8> code,
  int length,
  Pointer<Utf8> name,
);

@Native<
  Int32 Function(
    Pointer<Uint8>,
    Int32,
    Pointer<Float>,
    Int32,
    Float,
    Float,
    Int32,
    Pointer<Pointer<Int16>>,
  )
>(symbol: 'tp_synth_render')
external int _synthRender(
  Pointer<Uint8> sf2,
  int sf2Length,
  Pointer<Float> events,
  int eventCount,
  double seconds,
  double tail,
  int rate,
  Pointer<Pointer<Int16>> out,
);

@Native<Int32 Function(Float)>(symbol: 'tp_record_start')
external int recordStart(double seconds);

@Native<Int32 Function(Pointer<Float>, Pointer<Int32>)>(
  symbol: 'tp_record_poll',
)
external int _recordPoll(Pointer<Float> level, Pointer<Int32> music);

@Native<Int32 Function(Pointer<Float>, Int32)>(symbol: 'tp_music_heard')
external int _musicHeard(Pointer<Float> samples, int count);

@Native<
  Void Function(Pointer<Float>, Int32, Pointer<Int32>, Pointer<Int32>)
>(symbol: 'tp_music_range')
external void _musicRange(
  Pointer<Float> samples,
  int count,
  Pointer<Int32> start,
  Pointer<Int32> end,
);

@Native<Void Function()>(symbol: 'tp_record_stop')
external void recordStop();

@Native<Int32 Function(Pointer<Float>, Int32)>(symbol: 'tp_record_read')
external int _recordRead(Pointer<Float> out, int capacity);

@Native<
  Int32 Function(
    Pointer<Pointer<Int16>>,
    Pointer<Int32>,
    Pointer<Int32>,
    Int32,
    Int32,
    Int32,
  )
>(symbol: 'tp_play_load')
external int _playLoad(
  Pointer<Pointer<Int16>> pcm,
  Pointer<Int32> frames,
  Pointer<Int32> loopFrames,
  int count,
  int repeats,
  int startFrame,
);

@Native<Int32 Function(Int32)>(symbol: 'tp_play_start')
external int _playStart(int rate);

@Native<Void Function(Pointer<Float>, Int32)>(symbol: 'tp_play_mix')
external void _playMix(Pointer<Float> out, int frames);

/// Frames since the beginning of everything, repeats included, or since the
/// start of the loop. It stops rising at the end.
@Native<Int32 Function()>(symbol: 'tp_play_position')
external int playPosition();

@Native<Void Function()>(symbol: 'tp_play_stop')
external void playStop();

@Native<Pointer<Utf8> Function(Int32)>(symbol: 'tp_audio_error')
external Pointer<Utf8> _audioError(int code);

String audioError(int code) => _audioError(code).toDartString();

/// Turns 22050 Hz mono samples into a string of note letters.
String transcribe(Float32List samples, int fundamental) => using((arena) {
  final buffer = arena<Float>(samples.length + 1);
  buffer.asTypedList(samples.length).setAll(0, samples);
  final result = _transcribe(buffer, samples.length, fundamental);
  final text = result.toDartString();
  _free(result.cast());
  return text;
});

/// Reads an audio file as samples for [transcribe], or null if it can't.
Float32List? decodeFile(String path) => using((arena) {
  final out = arena<Pointer<Float>>();
  final count = _decodeFile(path.toNativeUtf8(allocator: arena), out);
  if (count < 0) return null;
  final samples = Float32List.fromList(out.value.asTypedList(count));
  _free(out.value.cast());
  return samples;
});

/// The search keys in native memory. [address] can be sent between isolates.
class SearchIndex {
  const SearchIndex(this.address);

  factory SearchIndex.build(
    List<String> keys,
    List<int> sources,
    List<int> meters,
  ) => using((arena) {
    final count = keys.length;
    final offsets = arena<Int32>(count + 1);
    final bytes = BytesBuilder(copy: false);
    for (var i = 0; i < count; i++) {
      offsets[i] = bytes.length;
      bytes.add(latin1.encode(keys[i]));
    }
    offsets[count] = bytes.length;
    final text = arena<Uint8>(bytes.length + 1);
    text.asTypedList(bytes.length).setAll(0, bytes.takeBytes());
    final sourceIds = arena<Int32>(count + 1);
    sourceIds.asTypedList(count).setAll(0, sources);
    final meterIds = arena<Uint8>(count + 1);
    meterIds.asTypedList(count).setAll(0, meters);
    return SearchIndex(
      _indexCreate(text, offsets, sourceIds, meterIds, count).address,
    );
  });

  final int address;

  /// Key positions and their edit distances, closest first. A [meter] of 0 and
  /// an empty [sources] mean any.
  List<({int key, int distance})> search(
    String query, {
    List<int> sources = const [],
    int meter = 0,
    int limit = 100,
  }) => using((arena) {
    final sourceIds = arena<Int32>(sources.length + 1);
    sourceIds.asTypedList(sources.length).setAll(0, sources);
    final keys = arena<Int32>(limit);
    final distances = arena<Int32>(limit);
    final count = _indexSearch(
      Pointer.fromAddress(address),
      query.toNativeUtf8(allocator: arena),
      sources.isEmpty ? nullptr : sourceIds,
      sources.length,
      meter,
      limit,
      keys,
      distances,
    );
    return [
      for (var i = 0; i < count; i++) (key: keys[i], distance: distances[i]),
    ];
  });
}

class ScriptException implements Exception {
  ScriptException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Runs [scripts] in order in a fresh JavaScript context, and returns the
/// value of the last one.
String runScripts(List<String> scripts) {
  final js = _jsCreate();
  try {
    var value = '';
    for (final script in scripts) {
      value = using((arena) {
        final code = script.toNativeUtf8(allocator: arena);
        final result = _jsEval(
          js,
          code,
          code.length,
          'tunepal.js'.toNativeUtf8(allocator: arena),
        );
        final text = result.toDartString();
        _free(result.cast());
        if (text.startsWith('!')) throw ScriptException(text.substring(1));
        return text.substring(1);
      });
    }
    return value;
  } finally {
    _jsFree(js);
  }
}

/// Synthesised audio in native memory, freed by the player.
class RenderedAudio {
  const RenderedAudio(this.address, this.frames, this.loopFrames);
  static const rate = 44100;
  final int address;
  final int frames;
  final int loopFrames;
}

/// Plays [notes], five numbers each: start, duration, pitch, program
/// and loudness.
RenderedAudio? synthesiseEvents(Uint8List soundFont, Float32List notes, double seconds) {
  const tail = 1.0;
  return using((arena) {
    final sf2 = arena<Uint8>(soundFont.length);
    sf2.asTypedList(soundFont.length).setAll(0, soundFont);
    final events = arena<Float>(notes.length + 1);
    events.asTypedList(notes.length).setAll(0, notes);
    final out = arena<Pointer<Int16>>();
    final frames = _synthRender(
      sf2,
      soundFont.length,
      events,
      notes.length ~/ 5,
      seconds,
      tail,
      RenderedAudio.rate,
      out,
    );
    if (frames < 0) return null;
    return RenderedAudio(
      out.value.address,
      frames,
      (seconds * RenderedAudio.rate).floor(),
    );
  });
}

/// Loads [parts] to play one after another, [repeats] times each, or the first
/// one forever if that's 0. Returns an error code, 0 for success.
int playLoad(List<RenderedAudio> parts, {int repeats = 0, int startFrame = 0}) =>
    using((arena) {
      final pcm = arena<Pointer<Int16>>(parts.length + 1);
      final frames = arena<Int32>(parts.length + 1);
      final loops = arena<Int32>(parts.length + 1);
      for (final (i, part) in parts.indexed) {
        pcm[i] = Pointer.fromAddress(part.address);
        frames[i] = part.frames;
        loops[i] = part.loopFrames;
      }
      return _playLoad(pcm, frames, loops, parts.length, repeats, startFrame);
    });

/// As [playLoad], and starts playing.
int playStart(List<RenderedAudio> parts, {int repeats = 0, int startFrame = 0}) {
  final error = playLoad(parts, repeats: repeats, startFrame: startFrame);
  return error == 0 ? _playStart(RenderedAudio.rate) : error;
}

/// The next [frames] of what's loaded, as the audio device would get them.
Float32List playMix(int frames) => using((arena) {
  final out = arena<Float>(frames * 2 + 1);
  _playMix(out, frames);
  return Float32List.fromList(out.asTypedList(frames * 2));
});

/// Releases audio that never reached the player.
void discardAudio(RenderedAudio audio) => _free(Pointer.fromAddress(audio.address));

/// [music] counts only the samples since the music seems to have started.
({int samples, int music, double level}) recordPoll() => using((arena) {
  final level = arena<Float>();
  final music = arena<Int32>();
  final samples = _recordPoll(level, music);
  return (samples: samples, music: music.value, level: level.value);
});

/// Cuts the quiet from the start and end of a recording.
Float32List trimToMusic(Float32List samples) => using((arena) {
  final buffer = arena<Float>(samples.length + 1);
  buffer.asTypedList(samples.length).setAll(0, samples);
  final start = arena<Int32>();
  final end = arena<Int32>();
  _musicRange(buffer, samples.length, start, end);
  return samples.sublist(start.value, end.value);
});

Float32List recordRead() => using((arena) {
  final capacity = recordPoll().samples;
  final buffer = arena<Float>(capacity + 1);
  final count = _recordRead(buffer, capacity);
  return Float32List.fromList(buffer.asTypedList(count));
});

/// How many samples there are since the music in a recording started, or 0 if
/// it hasn't yet.
int musicHeard(Float32List samples) {
  final buffer = malloc<Float>(samples.length + 1);
  try {
    buffer.asTypedList(samples.length).setAll(0, samples);
    return _musicHeard(buffer, samples.length);
  } finally {
    malloc.free(buffer);
  }
}
