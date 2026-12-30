import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/library.dart';
import 'core/my_tunes.dart';
import 'core/original_settings.dart';
import 'core/score.dart';
import 'ui/logo.dart';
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
  await bringOverSettings(preferences);
  return Services(library, await MyTunes.open(library), engraver, loadSoundFont(), preferences);
}

/// Tunepal's colours: the logo's green and grey on black.
const _green = Color(0xffb0d20d);
const _darkGreen = Color(0xff485506);

ThemeData _theme() {
  final colors = ColorScheme.fromSeed(seedColor: _green, brightness: Brightness.dark).copyWith(
    primary: _green,
    onPrimary: Colors.black,
    primaryContainer: _darkGreen,
    onPrimaryContainer: Colors.white,
    secondary: _green,
    onSecondary: Colors.black,
    secondaryContainer: _darkGreen,
    onSecondaryContainer: Colors.white,
    surface: Colors.black,
    onSurface: Colors.white,
    onSurfaceVariant: const Color(0xffc8c8c8),
    surfaceContainerLowest: Colors.black,
    surfaceContainerLow: const Color(0xff1a1a1a),
    surfaceContainer: const Color(0xff1a1a1a),
    surfaceContainerHigh: const Color(0xff282828),
    surfaceContainerHighest: const Color(0xff383838),
    outline: const Color(0xff999999),
    outlineVariant: const Color(0xff484848),
    surfaceTint: Colors.transparent,
  );
  return ThemeData(colorScheme: colors);
}

class TunepalApp extends StatelessWidget {
  const TunepalApp({super.key, required this.services});
  final Future<Services> services;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Tunepal',
    debugShowCheckedModeBanner: false,
    theme: _theme(),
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
                : const TunepalLogo(),
          ),
        );
      },
    ),
  );
}
