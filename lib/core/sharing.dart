import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'abc.dart';
import 'tune.dart';

/// Linux has no system share sheet, so sharing there means saving a file.
final canShare = !Platform.isLinux;
final canSaveFiles = Platform.isLinux || Platform.isMacOS || Platform.isWindows;

/// Shares [tunes] as an ABC file. iPads and Macs show the choices at [origin].
Future<void> shareTunes(List<Tune> tunes, {required String name, Rect? origin}) async {
  final folder = Directory(p.join((await getTemporaryDirectory()).path, 'shared'));
  await folder.create(recursive: true);
  final file = File(p.join(folder.path, abcFileName(name)));
  await file.writeAsString(writeAbc(tunes, DateTime.now()));
  await SharePlus.instance.share(
    ShareParams(
      subject: name,
      text: tunes.length == 1 ? tunes.single.link : null,
      files: [XFile(file.path, mimeType: 'text/vnd.abc')],
      sharePositionOrigin: origin,
    ),
  );
}

/// Asks where to save [tunes] as an ABC file. Returns the path, if saved.
Future<String?> saveTunes(List<Tune> tunes, {required String name}) async {
  final location = await getSaveLocation(
    suggestedName: abcFileName(name),
    acceptedTypeGroups: const [
      XTypeGroup(label: 'ABC', extensions: ['abc'], uniformTypeIdentifiers: ['org.tunepal.abc']),
    ],
  );
  if (location == null) return null;
  final path = p.extension(location.path).isEmpty ? '${location.path}.abc' : location.path;
  await File(path).writeAsString(writeAbc(tunes, DateTime.now()));
  return path;
}

/// Asks for an ABC file and reads it. Null if none was chosen.
Future<List<Tune>?> openAbcFile() async {
  // Few systems know ABC as a type, so phones have to offer every file
  final file = await openFile(
    acceptedTypeGroups: canSaveFiles
        ? const [
            XTypeGroup(
              label: 'ABC',
              extensions: ['abc', 'txt'],
              uniformTypeIdentifiers: ['org.tunepal.abc', 'public.plain-text'],
            ),
          ]
        : const [],
  );
  if (file == null) return null;
  return parseAbc(decodeAbc(await file.readAsBytes()));
}

/// ABC files that other apps open or share with this one.
class AbcInbox {
  static const _channel = MethodChannel('org.tunepal/files');

  /// Calls [onTunes] for each file, starting with any that launched the app.
  static Future<void> listen(void Function(List<Tune>) onTunes) async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') onTunes(_read(call.arguments));
    });
    final waiting = await _channel.invokeListMethod<Object?>('ready');
    waiting?.forEach((file) => onTunes(_read(file)));
  }

  static List<Tune> _read(Object? file) => switch (file) {
    final Uint8List bytes => parseAbc(decodeAbc(bytes)),
    final String text => parseAbc(text),
    _ => const [],
  };
}
