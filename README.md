# Tunepal (Flutter)

One Tunepal app for Android, iOS, Windows, macOS and Linux. Play a tune or search
by title, see the score, hear it, and keep, edit and share tunes in My Tunes.
Everything runs on the device.

Android is the only version that has been run so far. The iOS, macOS, Windows and
Linux apps haven't been built yet.

## Set up

1. Install [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later.
2. Put the original Tunepal project beside this one, in a folder named `tunepal`.
   The transcriber's source and the tune collection come from there. It's a
   private repository, so this one can't be built without access to it.
3. Build the tune database, which isn't in git:

       python3 tool/build_database.py

4. Run it:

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
| `lib/core/my_tunes.dart` | The player's saved tunes |
| `lib/core/abc.dart` | Reads and writes ABC files, compatible with the original app's |
| `lib/core/sharing.dart` | Sharing, saving and opening ABC files |
| `lib/core/score.dart` | Runs abc2svg and turns its output into shapes to draw |
| `lib/core/native.dart` | Bindings to the native library |
| `native/core.cpp` | Transcription and search |
| `native/script.c` | JavaScript engine for abc2svg |
| `native/audio.c` | Recording, playback, audio files and the synth |
| `hook/build.dart` | Builds the native library on every platform |

The transcriber is compiled straight from `../tunepal/app/src/main/cpp`, so a change
there reaches both this app and the Android one.

## Tests

    flutter test

The tests use the real native library and database. To save pictures of the
screens, set `SCREENSHOTS` to a folder that exists.

## Regenerating the SoundFont

`assets/sounds/tunepal.sf2` holds eight instruments cut from FluidR3 GM
(in Debian and Ubuntu's `fluid-soundfont-gm` package):

    python3 tool/subset_soundfont.py FluidR3_GM.sf2 assets/sounds/tunepal.sf2

To change the instruments, edit `PROGRAMS` in that script and
`lib/core/instruments.dart`.

## Licences

abc2svg is LGPL-3.0-or-later. Its licence needs checking against the App Store's
terms before an iOS release. QuickJS-ng, TinySoundFont and FluidR3 are MIT, and
miniaudio is public domain or MIT-0. The texts are in `third_party_licenses/`.
