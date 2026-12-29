import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/library.dart';
import 'core/my_tunes.dart';
import 'core/score.dart';
import 'ui/shell.dart';

/// What the pages need, loaded once at startup.
class Services {
  const Services(this.library, this.myTunes, this.engraver, this.soundFont, this.preferences);
  final TuneLibrary library;
  final MyTunes myTunes;
  final ScoreEngraver engraver;
  final Future<Uint8List> soundFont;
  final SharedPreferences preferences;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    const notices = {
      'abc2svg': 'Copyright Jean-Francois Moine. GNU Lesser General Public License, version 3 or later.\nhttps://chiselapp.com/user/moinejf/repository/abc2svg',
      'QuickJS-ng': 'Copyright Fabrice Bellard, Charlie Gordon and contributors. MIT License.\nhttps://github.com/quickjs-ng/quickjs',
      'miniaudio': 'Copyright David Reid. Public domain or MIT No Attribution.\nhttps://miniaud.io',
      'TinySoundFont': 'Copyright Bernhard Schelling and Steve Folta. MIT License.\nhttps://github.com/schellingb/TinySoundFont',
      'Fluid SoundFont': 'Copyright Frank Wen. MIT License.',
    };
    for (final MapEntry(:key, :value) in notices.entries) {
      yield LicenseEntryWithLineBreaks([key], value);
    }
  });
  runApp(TunepalApp(services: _load()));
}

Future<Services> _load() async {
  final (library, engraver, preferences) = await (
    TuneLibrary.open(),
    ScoreEngraver.load(),
    SharedPreferences.getInstance(),
  ).wait;
  return Services(library, await MyTunes.open(library), engraver, loadSoundFont(), preferences);
}

ThemeData _theme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xff7da01f),
    brightness: brightness,
  ),
);

class TunepalApp extends StatelessWidget {
  const TunepalApp({super.key, required this.services});
  final Future<Services> services;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Tunepal',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: FutureBuilder(
      future: services,
      builder: (context, snapshot) {
        if (snapshot.data case final services?) return Shell(services: services);
        return Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Tunepal couldn\'t load its tunes.\n\n${snapshot.error}'),
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}
