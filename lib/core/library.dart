import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'native.dart';
import 'tune.dart';

/// Rhythms to filter by. The order matches METERS in tool/build_database.py.
enum Rhythm {
  any('All rhythms'),
  reels('Reels, hornpipes and polkas'),
  jigs('Jigs and slides'),
  slipJigs('Slip jigs'),
  waltzes('Waltzes'),
  unusualJigs('3/8 tunes'),
  unusualHornpipes('3/2 and 6/4 tunes');

  const Rhythm(this.label);
  final String label;
}

const _accents = {
  'áàâäãå': 'a',
  'éèêëẽ': 'e',
  'íìîïĩ': 'i',
  'óòôöõø': 'o',
  'úùûüũ': 'u',
  'ýỳŷÿ': 'y',
  'ç': 'c',
  'ñ': 'n',
  'ł': 'l',
  'æ': 'ae',
  'ß': 'ss',
  "'`‘’": '',
};

/// Lower case without accents or apostrophes, as tool/build_database.py stores titles.
String foldTitle(String text) {
  var folded = text.toLowerCase();
  _accents.forEach((from, to) {
    folded = folded.replaceAll(RegExp('[$from]'), to);
  });
  // Accents typed as separate combining characters
  return folded.replaceAll(RegExp('[\u0300-\u036f]'), '');
}

/// The tune collection. Everything runs on the device.
class TuneLibrary {
  TuneLibrary._(this._db, this._index, this._tuneOfKey);

  final Database _db;
  final SearchIndex _index;
  final Int32List _tuneOfKey;

  /// Copies the bundled database out on first run and after updates.
  static Future<TuneLibrary> open() async {
    final folder = await getApplicationSupportDirectory();
    await folder.create(recursive: true);
    final data = await rootBundle.load('assets/data/tunes.db');
    final file = File(p.join(folder.path, 'tunes.db'));
    if (!await _sameContents(file, data)) {
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      await temporary.rename(file.path);
    }
    return openFile(file.path);
  }

  // SQLite's header has a change counter but a rebuilt file resets it, so
  // compare samples from across the whole file
  static Future<bool> _sameContents(File file, ByteData data) async {
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      return false;
    }
    const block = 4096;
    final reader = await file.open();
    try {
      final step = (data.lengthInBytes ~/ 256).clamp(block, data.lengthInBytes);
      for (var at = 0; at + block <= data.lengthInBytes; at += step) {
        await reader.setPosition(at);
        final stored = await reader.read(block);
        final bundled = data.buffer.asUint8List(data.offsetInBytes + at, block);
        for (var i = 0; i < block; i++) {
          if (stored[i] != bundled[i]) return false;
        }
      }
      return true;
    } finally {
      await reader.close();
    }
  }

  static Future<TuneLibrary> openFile(String path) async {
    final (address, tunes) = await Isolate.run(() => _load(path));
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    Tune.shortSources = {
      for (final row in db.select('SELECT name, short_name FROM sources'))
        row.columnAt(0) as String: row.columnAt(1) as String,
    };
    return TuneLibrary._(db, SearchIndex(address), tunes);
  }

  static (int, Int32List) _load(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    final keys = <String>[];
    final tunes = <int>[];
    final sources = <int>[];
    final meters = <int>[];
    final rows = db.select('''
      SELECT search_key, tune, source, meter_group
      FROM keys JOIN tunes ON tunes.id = keys.tune ORDER BY position''');
    for (final row in rows) {
      keys.add(row.columnAt(0) as String);
      tunes.add(row.columnAt(1) as int);
      sources.add(row.columnAt(2) as int);
      meters.add(row.columnAt(3) as int);
    }
    db.close();
    final index = SearchIndex.build(keys, sources, meters);
    return (index.address, Int32List.fromList(tunes));
  }

  static const _columns = '''
    tunes.id, title, alt_title, type, key_sig, sources.name, tunepal_id, meter
    FROM tunes JOIN sources ON sources.id = tunes.source''';

  static Tune _tune(Row row, [double? match]) => Tune(
    id: row.columnAt(0) as int,
    title: row.columnAt(1) as String,
    altTitle: row.columnAt(2) as String,
    type: row.columnAt(3) as String,
    key: row.columnAt(4) as String,
    source: row.columnAt(5) as String,
    tunepalId: row.columnAt(6) as String,
    meter: row.columnAt(7) as String,
    match: match,
  );

  /// Tunes with [query] in a title, those that start with it first.
  List<Tune> searchTitles(String query, {Rhythm rhythm = Rhythm.any}) {
    final folded = foldTitle(query.trim());
    if (folded.isEmpty) return const [];
    final rows = _db.select(
      '''
      SELECT $_columns
      WHERE instr(folded, ?1) > 0 AND (?2 = 0 OR meter_group = ?2)
      ORDER BY instr(folded, ?1) > 1, folded, tunes.id LIMIT 200''',
      [folded, rhythm.index],
    );
    return [for (final row in rows) _tune(row)];
  }

  /// Finds the tunes closest to a recording.
  Future<({String notes, List<Tune> tunes})> searchPlayed(
    Float32List samples, {
    required int fundamental,
    Rhythm rhythm = Rhythm.any,
  }) async {
    final address = _index.address;
    final meter = rhythm.index;
    final (notes, matches) = await Isolate.run(() {
      final notes = transcribe(samples, fundamental);
      return (notes, SearchIndex(address).search(notes, meter: meter));
    });
    final length = notes.length.clamp(1, 200);
    final statement = _db.prepare('SELECT $_columns WHERE tunes.id = ?');
    final tunes = [
      for (final match in matches)
        _tune(
          statement.select([_tuneOfKey[match.key]]).first,
          1 - match.distance / length,
        ),
    ];
    statement.close();
    return (notes: notes, tunes: tunes);
  }

  /// Tune book names by their number in the original apps.
  Map<int, String> get sourceNames => {
    for (final row in _db.select('SELECT id, name FROM sources'))
      row.columnAt(0) as int: row.columnAt(1) as String,
  };

  String notation(int id) =>
      _db.select('SELECT notation FROM tunes WHERE id = ?', [id]).first.columnAt(0)
          as String;
}
