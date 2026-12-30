// Plays a tune's notes the way a person might: with the lilt of its rhythm,
// accents on the beat, breaths between phrases, and nothing quite exact.
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'native.dart';
import 'score.dart';

/// How a rhythm is played.
class Feel {
  const Feel({
    this.swing = 0.5,
    this.lilt = (1 / 3, 2 / 3),
    this.offBeat = 0.8,
    this.beats = const [1, 0.88],
  });

  /// Where the second of a pair of quavers comes in the beat.
  final double swing;

  /// Where the second and third of three quavers come in the beat.
  final (double, double) lilt;

  /// How loud notes off the beat are.
  final double offBeat;

  /// How loud each beat of the bar is, repeating.
  final List<double> beats;

  static const _jig = Feel(lilt: (0.375, 0.675), offBeat: 0.76, beats: [1, 0.92]);

  /// For the rhythm [type] a tune is listed as.
  static Feel of(String type) {
    final name = type.toLowerCase();
    bool has(String part) => name.contains(part);
    // Slip jigs before jigs, and so on, as some names contain others
    if (has('slip') || has('hop')) return const Feel(lilt: (0.37, 0.67), offBeat: 0.77, beats: [1, 0.86, 0.9]);
    if (has('jig')) return _jig;
    if (has('slide')) return const Feel(lilt: (0.39, 0.69), offBeat: 0.72, beats: [1, 0.88]);
    if (has('three-two') || has('triple')) return const Feel(swing: 0.54, lilt: (0.375, 0.675));
    if (has('hornpipe')) return const Feel(swing: 0.63, offBeat: 0.76, beats: [1, 0.86, 0.95, 0.86]);
    if (has('barn') || has('schottis') || has('scottis') || has('fling') || has('highland')) {
      return const Feel(swing: 0.6, offBeat: 0.77, beats: [1, 0.86, 0.94, 0.86]);
    }
    if (has('reel')) return const Feel(swing: 0.545, offBeat: 0.8, beats: [1, 0.88, 0.95, 0.88]);
    // The lift in a polka is off the beat
    if (has('polka')) return const Feel(swing: 0.515, offBeat: 0.96, beats: [0.94, 0.86]);
    if (has('waltz') || has('vals') || has('mazurka')) {
      return const Feel(swing: 0.54, lilt: (0.35, 0.67), offBeat: 0.8, beats: [1, 0.82, 0.85]);
    }
    if (has('strathspey')) return const Feel(offBeat: 0.8, beats: [1, 0.86, 0.94, 0.86]);
    if (has('march')) return const Feel(swing: 0.53, lilt: (0.36, 0.67), beats: [1, 0.88]);
    if (has('air') || has('lament') || has('hymn')) return const Feel(offBeat: 0.9, beats: [1, 0.94]);
    // Not listed. In three quavers to the beat it's most likely a jig
    return const Feel(swing: 0.53, lilt: (0.37, 0.67), offBeat: 0.8, beats: [1, 0.9]);
  }
}

/// A note with a loudness, up to 1.
typedef PlayedNote = ({double start, double duration, double pitch, double loudness});

/// Every note exactly as written.
List<PlayedNote> playExactly(List<Note> notes) => [
  for (final note in notes)
    // A slight gap so that repeated notes are heard separately
    (start: note.start, duration: note.duration * 0.95, pitch: note.pitch, loudness: 0.8),
];

class _Beat {
  _Beat(this.start, this.length, this.number, this.isJig);
  final double start;
  final double length;

  /// In the bar.
  final int number;

  /// Whether it's a jig's kind of beat, of three quavers.
  final bool isJig;

  /// Where notes start in it, from 0 to 1.
  final places = <double>{};
}

/// [notes] as a person might play them. It takes just as long overall, and is the
/// same every time.
List<PlayedNote> playNaturally(List<Note> notes, List<Onset> onsets, Feel feel) {
  if (notes.isEmpty) return const [];
  final random = math.Random(notes.length);
  // Mostly small, and never far out
  double wobble() => (random.nextDouble() + random.nextDouble() + random.nextDouble()) / 1.5 - 1;

  final beats = _beats(onsets);
  final end = notes.map((note) => note.start + note.duration).reduce(math.max);

  // Points in the written time, and when they are played. Everything between is
  // stretched to fit, so ornaments move along with their notes.
  final written = <double>[], played = <double>[];
  void point(double from, double to) {
    if (written.isNotEmpty && (from <= written.last + 0.001 || to <= played.last + 0.001)) return;
    written.add(from);
    played.add(to);
  }

  var drift = 0.0;
  for (final beat in beats) {
    if (beat.start < 0.001 || beat.start > end - 0.001) {
      if (beat.start > end - 0.001) break;
      point(beat.start, beat.start);
    } else {
      // Drifts a little ahead and behind, but always comes back
      drift = drift * 0.7 + wobble() * 0.006;
      point(beat.start, beat.start + drift);
    }
    for (final (from, to) in _shape(beat, feel)) {
      point(beat.start + from * beat.length, beat.start + to * beat.length + drift);
    }
  }
  while (written.isNotEmpty && (written.last > end - 0.001 || played.last > end - 0.001)) {
    written.removeLast();
    played.removeLast();
  }
  point(end, end);

  var segment = 0;
  double when(double time) {
    if (time <= written.first) return time - written.first + played.first;
    if (time >= end) return time;
    // Notes come roughly in order
    if (written[segment] > time) segment = 0;
    while (written[segment + 1] < time) {
      segment++;
    }
    final along = (time - written[segment]) / (written[segment + 1] - written[segment]);
    return played[segment] + along * (played[segment + 1] - played[segment]);
  }

  final middle = notes.fold(0.0, (sum, note) => sum + note.pitch) / notes.length;
  final result = <PlayedNote>[];
  final lastOfPitch = <double, int>{};
  var at = 0;
  for (final note in notes) {
    final start = when(note.start) + (note.quick || note.start < 0.001 ? 0 : wobble() * 0.003);
    final length = when(note.start + note.duration) - start;

    while (at + 1 < beats.length && beats[at + 1].start <= note.start + 0.002) {
      at++;
    }
    // A repeat with several voices can go back
    while (at > 0 && beats[at].start > note.start + 0.002) {
      at--;
    }
    var loudness = feel.offBeat;
    if (beats.isNotEmpty) {
      final beat = beats[at], place = (note.start - beat.start) / beat.length;
      if (place.abs() < 0.12) {
        loudness = feel.beats[beat.number % feel.beats.length];
      } else if (beat.isJig && place > 0.6) {
        // The third quaver leads into the next beat
        loudness = feel.offBeat + 0.06;
      }
    }
    if (note.quick) loudness *= 0.85;
    // Players tend to push a little as the tune climbs
    loudness += (note.pitch - middle).clamp(-12, 12) * 0.006 + wobble() * 0.05;

    // Long notes end in a breath, and quick runs are joined up
    final gap = note.quick
        ? 0.0
        : note.duration > 0.45
        ? math.min(0.09, length * 0.14)
        : length * 0.04;
    final before = lastOfPitch[note.pitch];
    if (before != null) {
      // The same note again needs a gap to be heard
      final last = result[before];
      final room = start - last.start;
      if (room > 0 && last.duration > room - 0.012) {
        result[before] = (
          start: last.start,
          duration: math.max(room * 0.5, room - math.max(0.012, room * 0.1)),
          pitch: last.pitch,
          loudness: last.loudness,
        );
      }
    }
    lastOfPitch[note.pitch] = result.length;
    result.add((
      start: start,
      duration: math.max(0.01, length - gap),
      pitch: note.pitch,
      loudness: (loudness * 0.85).clamp(0.3, 1.0),
    ));
  }
  return result;
}

List<_Beat> _beats(List<Onset> onsets) {
  final beats = <int, _Beat>{};
  for (final onset in onsets) {
    if (!(onset.beat > 0) || !onset.rate.isFinite || onset.rate <= 0) continue;
    final number = (onset.at / onset.beat + 0.001).floor();
    final into = math.max(0.0, onset.at - number * onset.beat);
    final start = onset.time - into / onset.rate;
    // To the nearest hundredth of a second, as the sums aren't exact
    final beat = beats[(start * 100).round()] ??= _Beat(
      start,
      onset.beat / onset.rate,
      number,
      onset.beat == 576,
    );
    beat.places.add(into / onset.beat);
  }
  return beats.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}

// Where to move points within a beat. Only for quavers that are written even:
// triplets and dotted notes have their rhythm already.
List<(double, double)> _shape(_Beat beat, Feel feel) {
  bool only(List<double> allowed) =>
      beat.places.every((place) => allowed.any((other) => (place - other).abs() < 0.02));
  bool any(double place) => beat.places.any((other) => (place - other).abs() < 0.02);

  if (beat.isJig) {
    const sixths = [0.0, 1 / 6, 1 / 3, 0.5, 2 / 3, 5 / 6];
    if (!only(sixths) || any(0.5) && !any(1 / 3)) return const [];
    return [(1 / 3, feel.lilt.$1), (2 / 3, feel.lilt.$2)];
  }
  if (!only(const [0, 0.25, 0.5, 0.75]) || !any(0.5)) return const [];
  return [(0.5, feel.swing)];
}

/// Lays out [notes] for the synth, and returns them with the loop length.
({Float32List events, double seconds}) schedule(
  List<PlayedNote> notes,
  double seconds,
  double speed,
  int program,
) {
  // Pipes can't play louder or softer, and an accordion doesn't do it by much
  final expression = switch (program) { 109 => 0.0, 21 => 0.6, _ => 1.0 };
  final events = Float32List(notes.length * 5);
  for (final (i, note) in notes.indexed) {
    // Starting grace notes can fall just before zero
    events[i * 5] = math.max(0, note.start / speed);
    events[i * 5 + 1] = note.duration / speed;
    events[i * 5 + 2] = note.pitch;
    events[i * 5 + 3] = program.toDouble();
    events[i * 5 + 4] = 0.8 + (note.loudness - 0.8) * expression;
  }
  return (events: events, seconds: seconds / speed);
}

/// Makes the sound of [score] on its own isolate. [type] is the tune's rhythm.
Future<RenderedAudio?> synthesise(
  Uint8List soundFont,
  Score score, {
  required String type,
  required double speed,
  required int program,
  required bool natural,
}) {
  final notes = score.notes, onsets = score.onsets;
  return Isolate.run(() {
    var seconds = 0.0;
    for (final note in notes) {
      seconds = math.max(seconds, note.start + note.duration);
    }
    final played = natural ? playNaturally(notes, onsets, Feel.of(type)) : playExactly(notes);
    final plan = schedule(played, seconds, speed, program);
    return synthesiseEvents(soundFont, plan.events, plan.seconds);
  });
}
