// Runs the real native library and tune collection.
// Needs assets/data/tunes.db (python3 tool/build_database.py).
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunepal/core/library.dart';
import 'package:tunepal/core/native.dart' as native;
import 'package:tunepal/core/score.dart';

const _recording = '../tunepal/banish misfortune.mp3';

void main() {
  late TuneLibrary library;
  final scripts = [
    File('assets/js/abc2svg.js').readAsStringSync(),
    File('assets/js/playback.js').readAsStringSync(),
  ];
  final soundFont = File('assets/sounds/tunepal.sf2').readAsBytesSync();
  setUpAll(() async => library = await TuneLibrary.openFile('assets/data/tunes.db'));

  test('finds a tune from a session recording', () async {
    final samples = native.decodeFile(_recording)!;
    final clip = Float32List.sublistView(samples, 0, 12 * 22050);
    final result = await library.searchPlayed(clip, fundamental: 3);
    expect(result.tunes.first.title, 'Banish Misfortune');
    expect(result.tunes.first.match, greaterThan(0.6));

    final jigs = await library.searchPlayed(clip, fundamental: 3, rhythm: Rhythm.jigs);
    expect(jigs.tunes.first.title, 'Banish Misfortune');
    final waltzes = await library.searchPlayed(clip, fundamental: 3, rhythm: Rhythm.waltzes);
    expect(waltzes.tunes.map((t) => t.title), isNot(contains('Banish Misfortune')));
  });

  test('the wait before playing is cut, however long', () async {
    final music = Float32List.sublistView(native.decodeFile(_recording)!, 0, 12 * 22050);
    final random = math.Random(1);
    for (final seconds in [0, 3, 8]) {
      final recording = Float32List(seconds * 22050 + music.length);
      for (var i = 0; i < recording.length; i++) {
        recording[i] = 300 * (random.nextDouble() - 0.5);
      }
      // A knock while picking up the instrument
      if (seconds > 0) recording.fillRange(22050, 22050 + 800, 12000);
      recording.setAll(seconds * 22050, music);
      final cut = recording.length - native.trimToMusic(recording).length;
      expect(cut / 22050, closeTo(seconds, 0.15));
    }
    expect(native.trimToMusic(Float32List(0)), isEmpty);
    expect(native.trimToMusic(Float32List(22050)), hasLength(22050));
  });

  test('the countdown waits for the playing', () {
    final music = Float32List.sublistView(native.decodeFile(_recording)!, 0, 3 * 22050);
    final random = math.Random(2);
    Float32List room(int seconds) => Float32List.fromList([
      for (var i = 0; i < seconds * 22050; i++) 150 * (random.nextDouble() - 0.5),
    ]);
    expect(native.musicHeard(Float32List(0)), 0);
    expect(native.musicHeard(room(20)), 0);
    expect(native.musicHeard(room(1)..fillRange(9000, 9800, 12000)), 0);
    final playing = Float32List.fromList([...room(10), ...music]);
    expect(native.musicHeard(playing) / 22050, closeTo(3, 0.15));
    expect(native.musicHeard(music) / 22050, closeTo(3, 0.15));
  });

  test('a file that is not audio is refused', () {
    expect(native.decodeFile('pubspec.yaml'), isNull);
  });

  test('titles match whatever the case, accents and apostrophes', () {
    expect(library.searchTitles('BANISH misf').first.title.toLowerCase(), startsWith('banish misf'));
    final accented = library.searchTitles('Seán').map((t) => t.id).toSet();
    expect(accented, isNotEmpty);
    expect(library.searchTitles('sean').map((t) => t.id).toSet(), accented);
    final cooleys = library.searchTitles("Cooley's").map((t) => t.id).toList();
    expect(cooleys, isNotEmpty);
    expect(library.searchTitles('cooleys').map((t) => t.id), cooleys);
    expect(library.searchTitles('cooley’s').map((t) => t.id), cooleys);
    expect(library.searchTitles('  '), isEmpty);
    expect(library.searchTitles("'"), isEmpty);
    expect(library.searchTitles("'; DROP TABLE tunes"), isEmpty);
  });

  const abc = 'X:1\nT:Test\nR:jig\nM:6/8\nL:1/8\nK:D\n|:~F2D DED|1 d3 d2:|2 d3 d3|]\n';

  test('plays repeats and endings in order', () {
    final score = ScoreEngraver.engraveSync(scripts, abc, 700);
    expect(score.errors, isEmpty);
    final pitches = score.notes.map((n) => n.pitch.toInt());
    expect(pitches, [66, 62, 62, 64, 62, 74, 74, 66, 62, 62, 64, 62, 74, 74]);
    expect(score.blocks.expand((b) => b.shapes).whereType<ScoreText>().map((t) => t.text), contains('Test'));

    // Notes, clefs and rests are private-use characters in the music font
    final glyphs = score.blocks
        .expand((b) => b.shapes)
        .whereType<ScoreText>()
        .where((t) => t.text.runes.first >= 0xe000);
    expect(glyphs, isNotEmpty);
    expect(glyphs.map((t) => t.font.family).toSet(), {'music'});
  });

  test('a tune with a slur abc2svg can\'t place is still drawn', () {
    // "The sailor's return" from O'Neill's
    final score = ScoreEngraver.engraveSync(scripts, library.notation(67380), 366);
    expect(score.blocks, isNotEmpty);
    expect(score.notes.length, greaterThan(50));
  });

  test('scripts inside a tune are contained', () {
    expect(() => native.runScripts(['throw new Error("no")']), throwsA(isA<native.ScriptException>()));
    expect(native.runScripts(['typeof std + typeof os + typeof fetch']), 'undefinedundefinedundefined');
  });

  test('synth plays the right pitch', () {
    final plan = schedule([(start: 0, duration: 1, pitch: 69)], 1, 73);
    final audio = native.synthesise(soundFont, plan.events, plan.seconds)!;
    final pcm = Pointer<Float>.fromAddress(audio.address).asTypedList(audio.frames * 2);
    // Of the notes nearby, A 440 should be by far the strongest
    double strength(double frequency) {
      var re = 0.0, im = 0.0;
      for (var i = 10000; i < 30000; i++) {
        final angle = 2 * math.pi * frequency * i / native.RenderedAudio.rate;
        re += pcm[i * 2] * math.cos(angle);
        im += pcm[i * 2] * math.sin(angle);
      }
      return math.sqrt(re * re + im * im);
    }

    for (final other in [392.0, 415.3, 466.2, 493.9]) {
      expect(strength(440), greaterThan(5 * strength(other)));
    }
    native.discardAudio(audio);
  });
}
