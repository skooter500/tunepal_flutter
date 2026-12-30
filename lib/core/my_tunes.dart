import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'abc.dart';
import 'library.dart';
import 'tune.dart';

/// Tunes to play one after another.
class TuneSet {
  const TuneSet(this.id, this.name, this.tunes);
  final int id;
  final String name;

  /// With their ABC, so that a set doesn't depend on My Tunes.
  final List<Tune> tunes;

  bool has(Tune tune) => tunes.any((other) => other.tunepalId == tune.tunepalId);
}

/// The player's own tune book and sets. Tunes are newest first until the
/// player reorders them.
class MyTunes extends ChangeNotifier {
  MyTunes(this._db) {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS my_tunes (
        id INTEGER PRIMARY KEY, position INTEGER NOT NULL, tunepal_id TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL, alt_title TEXT NOT NULL, type TEXT NOT NULL, key_sig TEXT NOT NULL,
        meter TEXT NOT NULL, source TEXT NOT NULL, notation TEXT NOT NULL,
        starred INTEGER NOT NULL DEFAULT 0)''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS sets (
        id INTEGER PRIMARY KEY, position INTEGER NOT NULL, name TEXT NOT NULL)''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS set_tunes (
        id INTEGER PRIMARY KEY, set_id INTEGER NOT NULL, position INTEGER NOT NULL,
        tunepal_id TEXT NOT NULL, title TEXT NOT NULL, alt_title TEXT NOT NULL,
        type TEXT NOT NULL, key_sig TEXT NOT NULL, meter TEXT NOT NULL,
        source TEXT NOT NULL, notation TEXT NOT NULL)''');
    _load();
  }

  final Database _db;
  var _tunes = <Tune>[];

  /// Starred ones first. They keep their place among the rest, for when the star
  /// is taken off.
  List<Tune> get tunes => List.unmodifiable(_tunes);

  var _sets = <TuneSet>[];

  /// Newest first.
  List<TuneSet> get sets => List.unmodifiable(_sets);

  static Future<MyTunes> open(TuneLibrary library) async {
    final folder = await getApplicationSupportDirectory();
    final file = File(p.join(folder.path, 'my_tunes.db'));
    final myTunes = MyTunes(sqlite3.open(file.path));
    // The original app's, when this one is installed as its update
    if (Platform.isAndroid) {
      final original = p.join(folder.parent.path, 'databases', 'itunepal.sqlite');
      await myTunes.bringOver(original, library);
      await myTunes.removeOriginalCollection(p.dirname(original));
    }
    return myTunes;
  }

  void _load() {
    _tunes = [
      for (final row in _db.select('SELECT * FROM my_tunes ORDER BY starred DESC, position'))
        _read(row, savedId: row['id'] as int, starred: row['starred'] != 0),
    ];
    final setTunes = <int, List<Tune>>{};
    for (final row in _db.select('SELECT * FROM set_tunes ORDER BY position')) {
      (setTunes[row['set_id'] as int] ??= []).add(_read(row));
    }
    _sets = [
      for (final row in _db.select('SELECT id, name FROM sets ORDER BY position'))
        TuneSet(row['id'] as int, row['name'] as String, setTunes[row['id']] ?? const []),
    ];
  }

  static Tune _read(Row row, {int? savedId, bool starred = false}) => Tune(
    savedId: savedId,
    tunepalId: row['tunepal_id'] as String,
    title: row['title'] as String,
    altTitle: row['alt_title'] as String,
    type: row['type'] as String,
    key: row['key_sig'] as String,
    meter: row['meter'] as String,
    source: row['source'] as String,
    notation: row['notation'] as String,
    starred: starred,
  );

  void _change(void Function() work) {
    _db.execute('BEGIN');
    try {
      work();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    _load();
    notifyListeners();
  }

  Tune? find(String tunepalId) =>
      _tunes.where((tune) => tune.tunepalId == tunepalId).firstOrNull;

  /// Gives tunes from a file their own IDs where they differ from the player's
  /// saved version, such as a friend's setting, so that both can be kept.
  List<Tune> separate(List<Tune> opened) => [
    for (final tune in opened)
      if (find(tune.tunepalId) case final saved? when !sameMusic(saved, tune))
        tuneFromAbc(tune.notation!)
      else
        tune,
  ];

  /// Adds [added] at the top, or from [position]. Skips any that are here
  /// already, and returns how many were new.
  int add(List<Tune> added, {int position = 0}) {
    final known = {for (final tune in _tunes) tune.tunepalId};
    final fresh = [
      for (final tune in added)
        if (known.add(tune.tunepalId)) tune,
    ];
    if (fresh.isEmpty) return 0;
    _change(() {
      _db.execute(
        'UPDATE my_tunes SET position = position + ? WHERE position >= ?',
        [fresh.length, position],
      );
      for (final (i, tune) in fresh.indexed) {
        _db.execute(
          '''
          INSERT INTO my_tunes (position, tunepal_id, title, alt_title, type, key_sig,
            meter, source, notation, starred) VALUES (?,?,?,?,?,?,?,?,?,?)''',
          [
            position + i,
            tune.tunepalId,
            tune.title,
            tune.altTitle,
            tune.type,
            tune.key,
            tune.meter,
            tune.source,
            tune.notation!,
            tune.starred ? 1 : 0,
          ],
        );
      }
    });
    return fresh.length;
  }

  /// Saves an edited tune over the one with the same ID, or adds it. Sets with
  /// the tune get the new version too.
  void save(Tune tune) {
    add([tune]);
    _change(() {
      for (final table in ['my_tunes', 'set_tunes']) {
        _db.execute(
          '''
          UPDATE $table SET title = ?, alt_title = ?, type = ?, key_sig = ?, meter = ?,
            notation = ? WHERE tunepal_id = ?''',
          [tune.title, tune.altTitle, tune.type, tune.key, tune.meter, tune.notation!, tune.tunepalId],
        );
      }
    });
  }

  void setStarred(Tune tune, bool starred) => _change(
    () => _db.execute('UPDATE my_tunes SET starred = ? WHERE tunepal_id = ?', [
      starred ? 1 : 0,
      tune.tunepalId,
    ]),
  );

  /// Removes a tune, and returns the position to [add] it back at.
  int remove(Tune tune) {
    final row = _db.select('SELECT position FROM my_tunes WHERE tunepal_id = ?', [tune.tunepalId]).firstOrNull;
    if (row == null) return 0;
    _change(() => _db.execute('DELETE FROM my_tunes WHERE tunepal_id = ?', [tune.tunepalId]));
    return row.columnAt(0) as int;
  }

  void removeAll() => _change(() => _db.execute('DELETE FROM my_tunes'));

  /// Moves the tune at [from] so that it ends up at [to], or as near as it can
  /// get with the starred tunes staying first.
  void move(int from, int to) {
    final tune = _tunes[from];
    final group = [for (final other in _tunes) if (other.starred == tune.starred) other];
    final first = _tunes.indexOf(group.first);
    group.insert((to - first).clamp(0, group.length - 1), group.removeAt(from - first));
    _change(() {
      // Shares out the same positions, so the other tunes keep theirs
      final positions = [
        for (final row in _db.select(
          'SELECT position FROM my_tunes WHERE starred = ? ORDER BY position',
          [tune.starred ? 1 : 0],
        ))
          row.columnAt(0) as int,
      ];
      for (final (i, other) in group.indexed) {
        _db.execute('UPDATE my_tunes SET position = ? WHERE id = ?', [positions[i], other.savedId]);
      }
    });
  }

  TuneSet? findSet(int id) => _sets.where((set) => set.id == id).firstOrNull;

  /// Makes a set, and returns its ID.
  int createSet(String name, [List<Tune> tunes = const []]) {
    late int id;
    _change(() {
      _db.execute('UPDATE sets SET position = position + 1');
      _db.execute('INSERT INTO sets (position, name) VALUES (0, ?)', [name]);
      id = _db.lastInsertRowId;
      _writeSetTunes(id, tunes);
    });
    return id;
  }

  void renameSet(int id, String name) =>
      _change(() => _db.execute('UPDATE sets SET name = ? WHERE id = ?', [name, id]));

  /// Changes which tunes are in a set, or their order.
  void setTunes(int id, List<Tune> tunes) => _change(() => _writeSetTunes(id, tunes));

  /// Removes a set, and returns what [restoreSet] needs to undo it.
  int removeSet(TuneSet set) {
    final position =
        _db.select('SELECT position FROM sets WHERE id = ?', [set.id]).first.columnAt(0) as int;
    _change(() {
      _db.execute('DELETE FROM sets WHERE id = ?', [set.id]);
      _db.execute('DELETE FROM set_tunes WHERE set_id = ?', [set.id]);
    });
    return position;
  }

  void restoreSet(TuneSet set, int position) => _change(() {
    _db.execute('UPDATE sets SET position = position + 1 WHERE position >= ?', [position]);
    // Another set may have its old ID by now
    _db.execute('INSERT INTO sets (position, name) VALUES (?, ?)', [position, set.name]);
    _writeSetTunes(_db.lastInsertRowId, set.tunes);
  });

  void _writeSetTunes(int id, List<Tune> tunes) {
    _db.execute('DELETE FROM set_tunes WHERE set_id = ?', [id]);
    for (final (i, tune) in tunes.indexed) {
      _db.execute(
        '''
        INSERT INTO set_tunes (set_id, position, tunepal_id, title, alt_title, type,
          key_sig, meter, source, notation) VALUES (?,?,?,?,?,?,?,?,?,?)''',
        [id, i, tune.tunepalId, tune.title, tune.altTitle, tune.type, tune.key, tune.meter, tune.source, tune.notation!],
      );
    }
  }

  /// Adds the tunes from the original Android app's database at [path], once.
  /// If that fails it's tried again the next time, and the original is never changed.
  Future<void> bringOver(String path, TuneLibrary library) async {
    if (_db.userVersion > 0) return;
    Directory? copy;
    try {
      if (await File(path).exists()) {
        // If the app was stopped partway through a change, SQLite needs to finish or
        // undo it from these other files, which it can't do without writing
        copy = await Directory(p.dirname(path)).createTemp('import');
        for (final suffix in ['', '-journal', '-wal']) {
          final file = File('$path$suffix');
          if (await file.exists()) await file.copy(p.join(copy.path, 'original$suffix'));
        }
        importOriginal(p.join(copy.path, 'original'), library);
      }
      _db.userVersion = 1;
    } catch (error) {
      debugPrint('Couldn\'t bring over the original My Tunes: $error');
    } finally {
      try {
        await copy?.delete(recursive: true);
      } on FileSystemException catch (_) {}
    }
  }

  /// Deletes the original app's 54 MB copy of the tune collection from [folder],
  /// once the player's own tunes have been brought over. Those are in another
  /// file, which stays.
  Future<void> removeOriginalCollection(String folder) async {
    if (_db.userVersion == 0) return;
    for (final suffix in ['', '-journal', '-wal', '-shm', '.tmp']) {
      final file = File(p.join(folder, 'tunepal.db$suffix'));
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (error) {
        debugPrint('Couldn\'t delete ${file.path}: $error');
      }
    }
  }

  /// Copies the tunes from the original Android app's database at [path].
  int importOriginal(String path, TuneLibrary library) {
    final db = sqlite3.open(path, mode: OpenMode.readWrite);
    try {
      // Some columns were added over the years, so any might be missing. Text is
      // read as bytes, as one bad character would otherwise stop everything
      final columns = {
        for (final row in db.select('PRAGMA table_info(tuneindex)')) row['name'] as String,
      };
      const wanted = ['tunepalid', 'title', 'alt_title', 'notation', 'tune_type', 'key_sig', 'source', 'starred'];
      final rows = db.select('''
        SELECT ${[
          for (final name in wanted)
            columns.contains(name) ? 'CAST($name AS BLOB) AS $name' : 'NULL AS $name',
        ].join(', ')}
        FROM tuneindex ORDER BY id DESC''');
      final sources = library.sourceNames;
      final tunes = <String, Tune>{};
      for (final row in rows) {
        var tune = _original(row, sources, library);
        if (tunes[tune.tunepalId] case final other?) {
          if (sameMusic(other, tune)) continue;
          // Two versions of a tune
          tune = tuneFromAbc(tune.notation!, tunepalId: newTunepalId(), source: tune.source).withDetails(tune);
        }
        tunes[tune.tunepalId] = tune;
      }
      return add(tunes.values.toList());
    } finally {
      db.close();
    }
  }

  static Tune _original(Row row, Map<int, String> sourceNames, TuneLibrary library) {
    String text(String column) => switch (row[column]) {
      final List<int> bytes => utf8.decode(bytes, allowMalformed: true),
      _ => '',
    };
    final id = text('tunepalid'), title = text('title');
    var notation = text('notation').replaceAll(RegExp(r'\r\n?'), '\n');
    if (notation.trim().isEmpty) {
      // At least keep the name if there's no music to be found
      notation = library.find(id)?.notation ?? 'X:1\nT:$title\nK:C\n';
    }
    final read = tuneFromAbc(notation, tunepalId: id.isEmpty ? null : id);
    return Tune(
      tunepalId: read.tunepalId,
      title: title.isEmpty ? read.title : title,
      altTitle: text('alt_title'),
      type: text('tune_type').isEmpty ? read.type : text('tune_type'),
      key: text('key_sig').isEmpty ? read.key : text('key_sig'),
      meter: read.meter,
      source: sourceNames[int.tryParse(text('source'))] ?? '',
      notation: read.notation,
      starred: (num.tryParse(text('starred')) ?? 0) != 0,
    );
  }
}
