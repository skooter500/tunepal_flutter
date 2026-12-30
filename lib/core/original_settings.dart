import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

/// Keeps the key of the player's instrument and their choice of tune books when
/// this app is installed as an update to the original one.
Future<void> bringOverSettings(SharedPreferences preferences) async {
  if (!Platform.isAndroid || (preferences.getBool('broughtOver') ?? false)) return;
  final folder = await getApplicationSupportDirectory();
  final file = File(p.join(folder.parent.path, 'shared_prefs', 'org.tunepal_preferences.xml'));
  try {
    if (await file.exists()) {
      final found = readOriginalSettings(await file.readAsString());
      if (found.fundamental case final fundamental?) await preferences.setInt('fundamental', fundamental);
      if (found.books.isNotEmpty) await preferences.setStringList('books', [for (final id in found.books) '$id']);
    }
  } catch (error) {
    debugPrint('Couldn\'t bring over the original settings: $error');
  }
  // They only save time, so it isn't worth trying again
  await preferences.setBool('broughtOver', true);
}

@visibleForTesting
({int? fundamental, List<int> books}) readOriginalSettings(String xml) {
  final values = {
    for (final entry in XmlDocument.parse(xml).rootElement.childElements)
      entry.getAttribute('name'): entry.getAttribute('value') ?? entry.innerText,
  };
  final fundamental = int.tryParse(values['fundamental'] ?? '');
  return (
    fundamental: fundamental != null && fundamental >= 0 && fundamental < 7 ? fundamental : null,
    // 0 is for all of them
    books: [
      for (final id in (values['tunebooks'] ?? '').split(','))
        if (int.tryParse(id.trim()) case final id? when id > 0) id,
    ],
  );
}
