// Runs the real native library and tune collection.
// Needs assets/data/tunes.db (python3 tool/build_database.py).
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunepal/core/abc.dart';
import 'package:tunepal/core/library.dart';
import 'package:tunepal/core/native.dart' as native;
import 'package:tunepal/core/performance.dart';
import 'package:tunepal/core/score.dart';
import 'package:tunepal/core/set_player.dart';

const _recording = 'test/data/banish_misfortune.mp3';

void main() {
  late TuneLibrary library;
  final scripts = [
    File('assets/js/abc2svg.js').readAsStringSync(),
    File('assets/js/playback.js').readAsStringSync(),
    File('assets/js/ornaments.js').readAsStringSync(),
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
    final oneills = library.books.firstWhere((book) => book.name.startsWith("O'Neill's"));
    final inBook = await library.searchPlayed(clip, fundamental: 3, books: {oneills.id});
    expect(inBook.tunes, hasLength(100));
    expect(inBook.tunes.map((t) => t.source).toSet(), {oneills.name});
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
    final all = library.searchTitles('banish misf');
    final books = {for (final book in library.books.where((book) => book.count > 1000)) book.id: book.name};
    final found = library.searchTitles('banish misf', books: books.keys.toSet());
    expect(found.length, inExclusiveRange(1, all.length));
    expect(found.map((t) => t.id), all.where((t) => books.containsValue(t.source)).map((t) => t.id));
    expect(library.searchTitles('  '), isEmpty);
    expect(library.searchTitles("'"), isEmpty);
    expect(library.searchTitles("'; DROP TABLE tunes"), isEmpty);
  });

  test('every tune can be browsed from its book', () async {
    expect(library.books, hasLength(34));
    expect(library.books.fold(0, (sum, book) => sum + book.count), 66962);
    for (final book in library.books.where((book) => book.count < 2000)) {
      expect((await library.browse(book)).ids, hasLength(book.count));
    }

    final session = library.books.firstWhere((book) => book.name == 'thesession.org');
    final all = await library.browse(session);
    expect(all.ids, hasLength(session.count));
    expect(all.ids.toSet(), hasLength(session.count));
    for (final MapEntry(key: letter, value: i) in all.letters.entries.where((e) => e.key != '#')) {
      expect(foldTitle(library.tune(all.ids[i]).title), startsWith(letter.toLowerCase()));
      if (i > 0) expect(foldTitle(library.tune(all.ids[i - 1]).title), isNot(startsWith(letter.toLowerCase())));
    }

    final oneills = library.books.firstWhere((book) => book.name.startsWith("O'Neill"));
    final jigs = await library.browse(oneills, query: 'banish', rhythm: Rhythm.jigs, byTitle: false);
    expect(jigs.ids.map((id) => library.tune(id).title), ['Banish misfortune']);
    expect(jigs.letters, isEmpty);
  });

  const abc = 'X:1\nT:Test\nR:jig\nM:6/8\nL:1/8\nK:D\n|:~F2D DED|1 d3 d2:|2 d3 d3|]\n';

  test('plays repeats and endings in order', () {
    final score = ScoreEngraver.engraveSync(scripts, abc, 700);
    expect(score.errors, isEmpty);
    final pitches = score.notes.map((n) => n.pitch.toInt());
    expect(pitches, [67, 66, 64, 66, 62, 62, 64, 62, 74, 74, 67, 66, 64, 66, 62, 62, 64, 62, 74, 74]);
    expect(score.blocks.expand((b) => b.shapes).whereType<ScoreText>().map((t) => t.text), contains('Test'));

    // Notes, clefs and rests are private-use characters in the music font
    final glyphs = score.blocks
        .expand((b) => b.shapes)
        .whereType<ScoreText>()
        .where((t) => t.text.runes.first >= 0xe000);
    expect(glyphs, isNotEmpty);
    expect(glyphs.map((t) => t.font.family).toSet(), {'music'});
  });

  group('plays', () {
    // Pitches with their lengths in milliseconds, at 250 to a quaver
    String played(String music) => ScoreEngraver.engraveSync(
      scripts, 'X:1\nT:Test\nM:6/8\nL:1/8\nK:G\n$music\n', 700,
    ).notes.map((n) => '${n.pitch.toInt()}:${(n.duration * 1000).round()}').join(' ');

    for (final (name, music, expected) in [
      ('a long roll as note, cut, tap', '~G3|', '67:250 69:45 67:205 66:45 67:205'),
      ('a short roll as cut, tap', '~G2|', '69:45 67:205 66:45 67:205'),
      ('a roll on a quaver as a cut', '~G|', '69:45 67:205'),
      ('a roll in the tune\'s key', '~F2|', '67:45 66:205 64:45 66:205'),
      ('a roll marked R', 'RG2|', '69:45 67:205 66:45 67:205'),
      ('a trill', 'TG|', '67:83 69:83 67:83'),
      ('mordents', 'PG2 MG2|', '67:55 69:55 67:390 67:55 66:55 67:390'),
      ('a turn', '!turn!G2|', '69:55 67:55 66:55 67:335'),
      ('slides', 'JG2 +slide+G2|', '66:55 67:445 66:55 67:445'),
      ('a grace note as a cut on the beat', '{a}G3 A3|', '81:45 67:705 69:750'),
      ('a slashed grace note the same way', 'A3|{/a}G3|', '69:750 81:45 67:705'),
      ('grace notes on each repeat', '|:{a}G2:|', '81:45 67:455 81:45 67:455'),
      ('grace notes at the end of a bar', 'A2{GB}|c2|', '69:390 67:55 71:55 72:500'),
      ('a roll on the top of a chord', '~[Gc]2|', '67:500 74:45 72:205 71:45 72:205'),
    ]) {
      test(name, () => expect(played(music), expected));
    }
  });

  test('a note with no length has no place in the beat', () {
    final score = ScoreEngraver.engraveSync(scripts, 'X:1\nT:T\nM:4/4\nL:1/8\nK:D\nD0 DEFG|ABcd dcBA|\n', 700);
    expect(score.onsets.every((onset) => onset.rate.isFinite && onset.rate > 0), isTrue);
  });

  test('one unplayable note doesn\'t stop a tune from opening', () {
    final score = ScoreEngraver.engraveSync(scripts, library.notation(67055), 700);
    expect(score.notes.length, greaterThan(140));
    expect(score.notes.every((n) => n.duration.isFinite), isTrue);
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

  group('following the score', () {
    Score engrave(String music, [double width = 700]) =>
        ScoreEngraver.engraveSync(scripts, 'X:1\nT:T\nM:4/4\nL:1/4\nK:D\n$music\n', width);
    NoteBox boxOf(Score score, int note) =>
        score.blocks.firstWhere((block) => block.notes.containsKey(note)).notes[note]!;

    test('goes from note to note, and back for a repeat', () {
      final score = engrave('|:DFAd:|');
      expect(score.seconds, closeTo(4, 0.01));
      final lefts = [
        for (var i = 0; i < 8; i++) boxOf(score, score.playingAt(i * 0.5 + 0.25).single).left,
      ];
      for (var i = 0; i < 4; i++) {
        if (i > 0) expect(lefts[i], greaterThan(lefts[i - 1] + 5));
        expect(lefts[i + 4], lefts[i]);
      }
      // Higher notes are nearer the top
      expect(boxOf(score, score.playingAt(1.75).single).top, lessThan(boxOf(score, score.playingAt(0.25).single).top));
    });

    test('works for chords, voices and tunes with no meter', () {
      expect(engrave('[DFA]d').playingAt(0.25), hasLength(1));
      expect(engrave('V:1\ndcBA|\nV:2\nD4|').playingAt(1.25), hasLength(2));
      final free = ScoreEngraver.engraveSync(scripts, 'X:1\nT:T\nM:none\nL:1/4\nK:D\nDFAd\n', 700);
      expect(free.marks, hasLength(4));
    });

    test('finds every note that plays, on a phone too', () {
      for (final id in [67055, 67380, ...library.searchTitles('cooley').take(8).map((tune) => tune.id!)]) {
        final score = ScoreEngraver.engraveSync(scripts, library.notation(id), 366);
        final drawn = {for (final block in score.blocks) ...block.notes.keys};
        expect({for (final mark in score.marks) mark.time}, containsAll({for (final onset in score.onsets) onset.time}));
        expect(score.marks.every((mark) => drawn.contains(mark.note)), isTrue, reason: 'tune $id');
      }
    });
  });

  test('the whistle sounds an octave above the music, with a whistle\'s overtones', () {
    final plan = schedule([(start: 0, duration: 1, pitch: 69, loudness: 0.8)], 1, 1, 78);
    final audio = native.synthesiseEvents(soundFont, plan.events, plan.seconds)!;
    final pcm = Pointer<Int16>.fromAddress(audio.address).asTypedList(audio.frames * 2);
    double strength(double frequency) {
      // Its pitch wavers a little, so take short stretches
      var sum = 0.0;
      for (var from = 10000; from < 30000; from += 2000) {
        var re = 0.0, im = 0.0;
        for (var i = from; i < from + 2000; i++) {
          final angle = 2 * math.pi * frequency * i / native.RenderedAudio.rate;
          re += pcm[i * 2] * math.cos(angle);
          im += pcm[i * 2] * math.sin(angle);
        }
        sum += math.sqrt(re * re + im * im);
      }
      return sum;
    }

    expect(strength(880), greaterThan(10 * strength(440)));
    expect(strength(2640), greaterThan(strength(1760)));
    expect(strength(2640), greaterThan(0.1 * strength(880)));
    native.discardAudio(audio);
  });

  test('synth plays the right pitch', () {
    final plan = schedule([(start: 0, duration: 1, pitch: 69, loudness: 0.8)], 1, 1, 73);
    final audio = native.synthesiseEvents(soundFont, plan.events, plan.seconds)!;
    final pcm = Pointer<Int16>.fromAddress(audio.address).asTypedList(audio.frames * 2);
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

  group('a set', () {
    const timeline = SetTimeline([100, 50], 3);

    test('knows where each tune comes', () {
      expect(timeline.total, 450);
      expect(timeline.placeAt(0), setStart);
      expect(timeline.placeAt(250), (part: 0, pass: 2, through: 0.5));
      expect(timeline.placeAt(300), (part: 1, pass: 0, through: 0.0));
      expect(timeline.placeAt(450), (part: 1, pass: 2, through: 1.0));
      for (final frame in [0, 99, 100, 299, 300, 449]) {
        expect(timeline.frameOf(timeline.placeAt(frame)), closeTo(frame, 1));
      }
      // Slower, and with fewer repeats
      expect(const SetTimeline([200, 100], 3).frameOf((part: 1, pass: 0, through: 0.5)), 650);
      expect(const SetTimeline([100, 50], 1).frameOf((part: 1, pass: 2, through: 0)), 100);
    });

    // How strong a pitch is in stereo sound, a half second from a time
    double strength(Float32List pcm, double seconds, int pitch) {
      final frequency = 440 * math.pow(2, (pitch - 69) / 12);
      var re = 0.0, im = 0.0;
      final from = (seconds * native.RenderedAudio.rate).round();
      for (var i = from; i < from + native.RenderedAudio.rate ~/ 2; i++) {
        final angle = 2 * math.pi * frequency * i / native.RenderedAudio.rate;
        re += pcm[i * 2] * math.cos(angle);
        im += pcm[i * 2] * math.sin(angle);
      }
      return math.sqrt(re * re + im * im);
    }

    test('plays each tune in turn, as many times as asked, and stops', () async {
      // A second each of A and D, and one that can't play between them
      final tunes = parseAbc(
        'X:1\nT:One\nM:4/4\nL:1/4\nK:C\nA2|\n\nX:2\nT:Silent\nK:C\n|\n\nX:3\nT:Two\nM:4/4\nL:1/4\nK:C\nd2|\n',
      );
      final sounds = await SetSounds(ScoreEngraver(scripts)).make(tunes, soundFont, 1, 73);
      expect(sounds.map((sound) => sound != null), [true, false, true]);
      final made = [for (final sound in sounds) ?sound];
      final lengths = [for (final sound in made) sound.loopFrames];
      const rate = native.RenderedAudio.rate;
      expect(lengths, everyElement(closeTo(rate, 2)));

      expect(native.playLoad(made, repeats: 2), 0);
      final pcm = native.playMix(rate * 7);
      for (final (second, on, off) in [(0, 69, 74), (1, 69, 74), (2, 74, 69), (3, 74, 69)]) {
        final at = second + 0.3;
        expect(strength(pcm, at, on), greaterThan(5 * strength(pcm, at, off)), reason: 'second $second');
      }
      expect(native.playPosition(), SetTimeline(lengths, 2).total);
      expect(pcm.sublist(rate * 2 * 6).every((sample) => sample.abs() < 0.001), isTrue);
      expect(pcm.every((sample) => sample.abs() < 1), isTrue);
      native.playStop();
    });

    test('carries on from the middle', () async {
      final tunes = parseAbc('X:1\nT:One\nL:1/4\nK:C\nA2|\n\nX:2\nT:Two\nL:1/4\nK:C\nd2|\n');
      final sounds = await SetSounds(ScoreEngraver(scripts)).make(tunes, soundFont, 1, 73);
      final made = [for (final sound in sounds) sound!];
      final start = SetTimeline([for (final sound in made) sound.loopFrames], 3).frameOf((part: 1, pass: 0, through: 0));
      expect(native.playLoad(made, repeats: 3, startFrame: start), 0);
      final pcm = native.playMix(native.RenderedAudio.rate);
      expect(strength(pcm, 0.3, 74), greaterThan(5 * strength(pcm, 0.3, 69)));
      expect(native.playPosition(), start + native.RenderedAudio.rate);
      native.playStop();
    });

    test('of one tune can still loop forever', () {
      final plan = schedule([(start: 0, duration: 1, pitch: 69, loudness: 0.8)], 1, 1, 73);
      final audio = native.synthesiseEvents(soundFont, plan.events, plan.seconds)!;
      expect(native.playLoad([audio]), 0);
      final pcm = native.playMix(native.RenderedAudio.rate * 5);
      expect(strength(pcm, 4.3, 69), greaterThan(100));
      expect(native.playPosition(), lessThan(audio.loopFrames));
      native.playStop();
    });
  });

  group('played naturally', () {
    ({List<Note> exact, List<PlayedNote> natural}) play(String type, String meter, String music) {
      final score = ScoreEngraver.engraveSync(scripts, 'X:1\nT:T\nM:$meter\nL:1/8\nK:D\n$music\n', 700);
      return (exact: score.notes, natural: playNaturally(score.notes, score.onsets, Feel.of(type)));
    }

    // Where the notes come in each beat, on average
    double place(List<PlayedNote> notes, double beat, int note, int perBeat) {
      var sum = 0.0, n = 0;
      for (var i = note; i < notes.length; i += perBeat) {
        sum += notes[i].start / beat - i ~/ perBeat;
        n++;
      }
      return sum / n;
    }

    test('hornpipes swing, and reels barely', () {
      const music = 'DEFG ABcd|dcBA GFED|DEFG ABcd|dcBA GFED|';
      expect(place(play('hornpipe', '4/4', music).natural, 0.5, 1, 2), closeTo(0.63, 0.02));
      expect(place(play('reel', '4/4', music).natural, 0.5, 1, 2), closeTo(0.545, 0.02));
    });

    test('jigs lilt', () {
      final notes = play('jig', '6/8', 'DEF GAB|cBA GFE|DEF GAB|cBA GFE|').natural;
      expect(place(notes, 0.75, 1, 3), closeTo(0.375, 0.02));
      expect(place(notes, 0.75, 2, 3), closeTo(0.675, 0.02));
    });

    test('dotted notes and triplets keep the rhythm they have', () {
      expect(place(play('hornpipe', '4/4', 'D>EF>G A>Bc>d|').natural, 0.5, 1, 2), closeTo(0.75, 0.03));
      expect(place(play('hornpipe', '4/4', '(3DEF (3GAB (3cBA (3GFE|').natural, 0.5, 1, 3), closeTo(1 / 3, 0.03));
    });

    test('a pickup leads into the first beat', () {
      // Two quavers before the bar, so the beat is at the start of each pair
      final notes = play('hornpipe', '4/4', 'DE|FGAB cdef|gfed cB|').natural;
      expect(place(notes, 0.5, 1, 2), closeTo(0.63, 0.02));
      expect(notes[2].loudness, greaterThan(notes[1].loudness));
    });

    test('the beat is louder', () {
      final notes = play('reel', '4/4', 'DDDD DDDD|DDDD DDDD|DDDD DDDD|').natural;
      double average(int from, int every) {
        final some = [for (var i = from; i < notes.length; i += every) notes[i].loudness];
        return some.reduce((a, b) => a + b) / some.length;
      }

      expect(average(0, 8), greaterThan(average(1, 2) + 0.08));
    });

    test('is the same length and the same every time', () {
      const music = '|:~D3 E {g}F2 GA|B2 AG FEDC:|';
      final (:exact, :natural) = play('reel', '4/4', music);
      expect(natural, play('reel', '4/4', music).natural);
      expect(natural, hasLength(exact.length));
      expect(natural.first.start, 0);
      for (final (i, note) in natural.indexed) {
        expect(note.start, closeTo(exact[i].start, 0.05));
      }
    });

    test('works for tunes of every kind', () async {
      var checked = 0;
      for (final book in library.books) {
        final found = await library.browse(book, byTitle: false);
        for (var i = 0; i < found.ids.length; i += found.ids.length ~/ 6 + 1) {
          final tune = library.withNotation(library.tune(found.ids[i]));
          final score = ScoreEngraver.engraveSync(scripts, tune.notation!, 700);
          final natural = playNaturally(score.notes, score.onsets, Feel.of(tune.type));
          for (final (n, note) in natural.indexed) {
            final exact = score.notes[n];
            expect(note.duration, inExclusiveRange(0, exact.duration * 1.6 + 0.03), reason: '${tune.title} ${found.ids[i]} note $n');
            expect(note.start, closeTo(exact.start, 0.2), reason: '${tune.title} ${found.ids[i]} note $n');
            expect(note.loudness, inInclusiveRange(0.3, 1));
          }
          checked++;
        }
      }
      expect(checked, greaterThan(150));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
