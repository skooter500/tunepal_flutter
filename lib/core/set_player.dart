import 'dart:math' as math;
import 'dart:typed_data';

import 'native.dart' as native;
import 'performance.dart';
import 'score.dart';
import 'tune.dart';

/// A place in a set: [part] of the tunes that can play, the time through it, and
/// how far through that, up to 1.
typedef SetPlace = ({int part, int pass, double through});

const SetPlace setStart = (part: 0, pass: 0, through: 0);

/// When each tune in a set comes, in audio frames.
class SetTimeline {
  const SetTimeline(this.lengths, this.repeats);

  /// Once through each tune.
  final List<int> lengths;
  final int repeats;

  int get total => lengths.fold(0, (sum, length) => sum + length * repeats);

  SetPlace placeAt(int frame) {
    for (final (part, length) in lengths.indexed) {
      if (frame < length * repeats) {
        return (part: part, pass: frame ~/ length, through: frame % length / length);
      }
      frame -= length * repeats;
    }
    return (part: math.max(0, lengths.length - 1), pass: repeats - 1, through: 1);
  }

  int frameOf(SetPlace place) {
    if (place.part >= lengths.length) return 0;
    var frame = 0;
    for (final length in lengths.take(place.part)) {
      frame += length * repeats;
    }
    // There may be fewer repeats than there were
    final pass = math.min(place.pass, repeats - 1);
    return frame + ((pass + place.through) * lengths[place.part]).floor();
  }
}

/// Makes the sound for a set of tunes, and remembers their scores.
class SetSounds {
  SetSounds(this._engraver);
  final ScoreEngraver _engraver;
  final _scores = <String, Score>{};

  // Each one takes memory for its own copy of the instruments
  static const _atOnce = 3;

  /// The sound of each tune, or null for one that can't be played.
  Future<List<native.RenderedAudio?>> make(
    List<Tune> tunes,
    Uint8List soundFont,
    double speed,
    int program, {
    bool natural = true,
  }) async {
    final sounds = <native.RenderedAudio?>[];
    for (var i = 0; i < tunes.length; i += _atOnce) {
      sounds.addAll(
        await Future.wait([
          for (final tune in tunes.skip(i).take(_atOnce)) _sound(tune, soundFont, speed, program, natural),
        ]),
      );
    }
    return sounds;
  }

  Future<native.RenderedAudio?> _sound(Tune tune, Uint8List soundFont, double speed, int program, bool natural) async {
    final notation = tune.notation!;
    try {
      final score = _scores[notation] ??= await _engraver.engrave(notation, 800);
      if (score.notes.isEmpty) return null;
      return await synthesise(
        soundFont,
        score,
        type: tune.type,
        speed: speed,
        program: program,
        natural: natural,
      );
    } catch (_) {
      return null;
    }
  }
}
