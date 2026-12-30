import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:tunepal/core/abc.dart';
import 'package:tunepal/core/library.dart';
import 'package:tunepal/core/my_tunes.dart';
import 'package:tunepal/core/sharing.dart';
import 'package:tunepal/core/tune.dart';

const _two = '''
Some text before the first tune

X: 7
T:The Kesh % a comment
T:Kincora
R:jig
M:6/8
K:G
GAB|
T:Not a title

X:8
T:Second
K:Dmix
DEF|
''';

void main() {
  group('ABC files', () {
    test('are read tune by tune', () {
      final tunes = parseAbc(_two.replaceAll('\n', '\r\n'));
      expect(tunes.map((t) => t.title), ['The Kesh', 'Second']);
      expect(tunes.first.altTitle, 'Kincora');
      expect((tunes.first.type, tunes.first.meter, tunes.first.key), ('jig', '6/8', 'G'));
      expect(tunes.last.key, 'Dmix');
      expect(parseAbc('no tunes here'), isEmpty);
      // The same file again is the same tunes
      expect(parseAbc(_two).first.tunepalId, tunes.first.tunepalId);
      expect(tunes.first.tunepalId, isNot(tunes.last.tunepalId));
    });

    test('keep IDs and sources when shared', () {
      const id = "103-01.abc-3-A~merry~christmas é&+";
      final tune = tuneFromAbc('X:5\nT:A\nK:G\nGAB|', tunepalId: id, source: "O'Neill's 1001");
      final text = writeAbc([tune, tune], DateTime(2026));
      final read = parseAbc(text);
      expect(read, hasLength(2));
      expect((read.first.tunepalId, read.first.source), (id, "O'Neill's 1001"));
      expect(read.first.notation, isNot(contains('Tunepal')));
      expect(sameMusic(read.last, tune), isTrue);

      // How TuneIndex and Tune.updateFromNotation read it in the original app
      const prefix = 'I:Tunepal ID:', suffix = 'Tunepal source:';
      final line = LineSplitter.split(text).firstWhere((l) => l.startsWith(prefix));
      final space = line.indexOf(' ', prefix.length);
      expect(Uri.decodeQueryComponent(line.substring(prefix.length, space)), id);
      expect(line.substring(line.indexOf(suffix) + suffix.length), "O'Neill's 1001");
    });

    test('from the original app are recognised', () {
      final own = parseAbc('X:1\nI:Tunepal ID:2020-01-01+x Tunepal source:All\nT:Mine\nK:D\nD|').single;
      expect((own.tunepalId, own.source, own.link), ('2020-01-01 x', '', null));
    });

    test('decode older encodings', () {
      expect(decodeAbc(latin1.encode('T:Seán')), 'T:Seán');
      expect(decodeAbc([0xef, 0xbb, 0xbf, ...utf8.encode('T:Seán')]), 'T:Seán');
    });

    test('get safe names', () {
      expect(abcFileName('What? A/B: "Tune"'), 'What AB Tune.abc');
      expect(abcFileName('../..'), 'Tune.abc');
    });
  });

  group('My Tunes', () {
    late MyTunes mine;
    List<String> titles() => [for (final tune in mine.tunes) tune.title];
    Tune tune(String title) => tuneFromAbc('X:1\nT:$title\nK:D\nDEF|');
    setUp(() {
      mine = MyTunes(sqlite3.openInMemory());
      mine.add([tune('A'), tune('B'), tune('C'), tune('D')]);
    });

    test('adds at the top, once', () {
      expect(mine.add([tune('E'), tune('A'), tune('E')]), 1);
      expect(titles(), ['E', 'A', 'B', 'C', 'D']);
    });

    test('moves both ways', () {
      mine.move(0, 2);
      expect(titles(), ['B', 'C', 'A', 'D']);
      mine.move(3, 0);
      expect(titles(), ['D', 'B', 'C', 'A']);
    });

    test('puts a removed tune back in its place with its star', () {
      mine.setStarred(mine.tunes[1], true);
      expect(titles(), ['B', 'A', 'C', 'D']);
      for (final title in ['B', 'C']) {
        final removed = mine.tunes.firstWhere((tune) => tune.title == title);
        final position = mine.remove(removed);
        expect(titles(), isNot(contains(title)));
        mine.add([removed], position: position);
        expect(titles(), ['B', 'A', 'C', 'D']);
      }
      expect(mine.tunes.first.starred, isTrue);
    });

    test('keeps starred tunes first, and puts them back without a star', () {
      mine.setStarred(mine.tunes[3], true);
      mine.setStarred(mine.tunes[2], true);
      expect(titles(), ['B', 'D', 'A', 'C']);
      mine.add([tune('E')]);
      expect(titles(), ['B', 'D', 'E', 'A', 'C']);
      // Only as far as the other starred ones, and the other way round
      mine.move(0, 4);
      expect(titles(), ['D', 'B', 'E', 'A', 'C']);
      mine.move(4, 0);
      expect(titles(), ['D', 'B', 'C', 'E', 'A']);
      mine.move(0, 1);
      mine.setStarred(mine.tunes[0], false);
      mine.setStarred(mine.tunes[0], false);
      expect(titles(), ['C', 'E', 'B', 'A', 'D']);
    });

    test('edits in place', () {
      mine.save(tuneFromAbc('X:1\nT:New\nK:G\nG|', tunepalId: mine.tunes[2].tunepalId));
      expect(titles(), ['A', 'B', 'New', 'D']);
    });

    test('keeps a friend\'s version apart from an edited one', () {
      final id = mine.tunes.first.tunepalId;
      final theirs = tuneFromAbc('X:1\nT:A\nK:D\nD2F|', tunepalId: id);
      final same = tuneFromAbc('X:9\nT:A\nK:D\nDEF|', tunepalId: id);
      expect(mine.separate([same]).single.tunepalId, id);
      expect(mine.add(mine.separate([theirs])), 1);
      expect(mine.tunes, hasLength(5));
    });

    test('brings over the original app\'s tunes', () async {
      final library = await TuneLibrary.openFile('assets/data/tunes.db');
      const path = 'test/data/itunepal.sqlite';
      final original = sqlite3.open(path, mode: OpenMode.readOnly);
      final expected = original.select('SELECT title, tunepalid, source FROM tuneindex ORDER BY id DESC');
      mine.removeAll();
      final count = mine.importOriginal(path, library.sourceNames);
      expect(count, expected.map((row) => row['tunepalid']).toSet().length);
      expect(mine.tunes.first.title, expected.first['title']);
      expect(mine.tunes.where((t) => t.source.isNotEmpty), isNotEmpty);
      expect(mine.importOriginal(path, library.sourceNames), 0);
      original.close();
      expect(File('$path-wal').existsSync(), isFalse);
    });
  });

  group('Sets', () {
    late Database db;
    late MyTunes mine;
    Tune tune(String title, {String source = ''}) =>
        tuneFromAbc('X:1\nT:$title\nK:D\nDEF|', tunepalId: 'id $title', source: source);
    List<String> titles(int id) => [for (final tune in mine.findSet(id)!.tunes) tune.title];
    setUp(() => mine = MyTunes(db = sqlite3.openInMemory()));

    test('are kept in order, newest first', () {
      final first = mine.createSet('First', [tune('A'), tune('B')]);
      final second = mine.createSet('Second');
      mine.setTunes(first, [tune('B'), tune('C'), tune('A')]);
      mine.renameSet(second, 'Renamed');
      // As after a restart
      mine = MyTunes(db);
      expect(mine.sets.map((set) => set.name), ['Renamed', 'First']);
      expect(titles(first), ['B', 'C', 'A']);
      expect(mine.findSet(first)!.tunes.first.notation, contains('DEF|'));
      expect(mine.tunes, isEmpty);
    });

    test('come back where they were when undeleted', () {
      for (final name in ['A', 'B', 'C']) {
        mine.createSet(name, [tune('In $name')]);
      }
      final set = mine.sets[1];
      final position = mine.removeSet(set);
      expect(mine.sets.map((set) => set.name), ['C', 'A']);
      mine.restoreSet(set, position);
      expect(mine.sets.map((set) => set.name), ['C', 'B', 'A']);
      expect(mine.sets[1].tunes.single.title, 'In B');
    });

    test('follow edits, and outlast My Tunes', () {
      final id = mine.createSet('Set', [tune('A'), tune('B')]);
      mine.save(tuneFromAbc('X:1\nT:Edited\nK:G\nG|', tunepalId: 'id A'));
      expect(titles(id), ['Edited', 'B']);
      mine.removeAll();
      expect(titles(id), ['Edited', 'B']);
    });

    test('keep their name, order and tunes when shared', () {
      final tunes = [tune('B', source: 'thesession.org'), tune('A')];
      final file = readAbcFile(writeAbc(tunes, DateTime(2026), setName: 'Friday\nnight: X:1'));
      expect(file.setName, 'Friday night: X:1');
      expect(file.tunes.map((tune) => (tune.tunepalId, tune.source)), [('id B', 'thesession.org'), ('id A', '')]);
      expect(sameMusic(file.tunes.first, tunes.first), isTrue);

      expect(readAbcFile(writeAbc(tunes, DateTime(2026))).setName, isNull);
      expect(readAbcFile('X:1\nT:A\nK:D\nD|\n\nTunepal set: No').setName, isNull);
      expect(
        setText('Friday', tunes),
        'Friday\n1. B\nhttps://tunepal.org/index.html#!/tune/id+B\n2. A',
      );
    });
  });
}
