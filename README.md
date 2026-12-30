# Tunepal (Flutter)

One Tunepal app for Android, iOS, Windows, macOS and Linux. Play a tune or search
by title, browse the tune books, see the score, hear it, and keep, edit, play and share tunes and sets in My Tunes.
Everything runs on the device.

Android is the only version that has been run so far. The iOS, macOS, Windows and
Linux apps haven't been built yet.

## Set up

1. Install [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later.
2. Run it:

       flutter run

A Linux desktop build also needs these packages:

    sudo apt install clang cmake ninja-build libgtk-3-dev

iOS and macOS builds need a Mac with Xcode. Windows builds need Visual Studio
with the C++ desktop workload.

## How it fits together

| Path | What it does |
|---|---|
| `lib/ui/` | The screens |
| `lib/core/library.dart` | Tune database, title search and search by playing |
| `lib/core/my_tunes.dart` | The player's saved tunes and sets |
| `lib/core/abc.dart` | Reads and writes ABC files, compatible with the original app's |
| `lib/core/sharing.dart` | Sharing, saving and opening ABC files |
| `lib/core/score.dart` | Runs abc2svg and turns its output into shapes to draw |
| `assets/js/ornaments.js` | How rolls, cuts and other ornaments are played |
| `lib/core/performance.dart` | Swing, accents and breaths for each kind of tune |
| `lib/core/set_player.dart` | Plays the tunes in a set one after another |
| `lib/core/native.dart` | Bindings to the native library |
| `native/core.cpp` | Transcription and search |
| `native/transcriber/` | Turns a recording into notes, from the original apps |
| `native/script.c` | JavaScript engine for abc2svg |
| `native/audio.c` | Recording, playback, audio files and the synth |
| `hook/build.dart` | Builds the native library on every platform |

`assets/data/tunes.db` holds the tune collection. `tool/build_database.py` makes it
from the original project's database.

## Backup

On Android, My Tunes, sets and settings are in the phone's backup to the player's
Google account. `android/app/src/main/res/xml/backup_rules.xml` lists what goes in,
so add any new file of the player's there. Google allows 25 MB. On iOS they are in
the iCloud backup. To back up now, and see whether it works:

    adb shell bmgr backupnow org.tunepal.next

## Updating the original Android app

Normal builds are a separate app, `org.tunepal.next`. This builds an update to the
released one, `org.tunepal`, which brings over My Tunes, the instrument's key and
the chosen tune books. The build number has to be above the released app's:

    flutter build appbundle --build-number 71 --build-name 2.0.0 --android-project-arg=released=true

It's signed with the debug key until a release signing config is added.

## Tests

    flutter test

The tests use the real native library and database. To save pictures of the
screens, set `SCREENSHOTS` to a folder that exists.

## Icons

`python3 tool/make_icons.py` makes every platform's icon from `assets/icon.png`.

## Regenerating the SoundFont

`assets/sounds/tunepal.sf2` holds eight instruments cut from FluidR3 GM
(in Debian and Ubuntu's `fluid-soundfont-gm` package), and a tin whistle that
`tool/tin_whistle.py` makes from scratch, modelled on recordings of D whistles.
It needs NumPy:

    python3 tool/subset_soundfont.py FluidR3_GM.sf2 assets/sounds/tunepal.sf2

To change only the whistle, use a copy of `tunepal.sf2` as the source. To change the
other instruments, edit `PROGRAMS` in that script and
`lib/core/instruments.dart`.

## Licences

`native/transcriber/FFT.cpp` is based on code from Audacity, which is under the GPL.
abc2svg is LGPL-3.0-or-later. Its licence needs checking against the App Store's
terms before an iOS release. QuickJS-ng, TinySoundFont and FluidR3 are MIT, and
miniaudio is public domain or MIT-0. The texts are in `third_party_licenses/`.
