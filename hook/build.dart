// Builds native/ into one library on every platform. The transcriber is
// compiled from the Android app's sources, so there is only one copy of it.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

const _transcriber = '../tunepal/app/src/main/cpp';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.iOS || os == OS.macOS;
    final windows = os == OS.windows;

    await CBuilder.library(
      name: 'tunepal_core',
      assetName: 'core/native.dart',
      sources: [
        'native/core.cpp',
        'native/script.c',
        apple ? 'native/audio_apple.m' : 'native/audio.c',
        'native/third_party/quickjs/quickjs-amalgam.c',
        for (final file in [
          'transcriber',
          'pitchspeller',
          'PitchDetector',
          'FuzzyHistogram',
          'FFT',
          'Yin',
          'SpectralPitch',
          'MelodyTracker',
        ])
          '$_transcriber/$file.cpp',
      ],
      includes: [
        'native',
        'native/third_party/quickjs',
        'native/third_party/miniaudio',
        'native/third_party/tsf',
        _transcriber,
      ],
      flags: windows
          ? ['/std:c11', '/experimental:c11atomics', '/EHsc', '/utf-8']
          : ['-fvisibility=hidden', '-w'],
      defines: {
        if (windows) ...{
          '_USE_MATH_DEFINES': null,
          'NOMINMAX': null,
          'WIN32_LEAN_AND_MEAN': null,
        } else
          '_GNU_SOURCE': null,
      },
      frameworks: [
        'Foundation',
        'CoreFoundation',
        'CoreAudio',
        'AudioToolbox',
        if (os == OS.iOS) 'AVFoundation',
      ],
      libraries: [
        if (apple) 'c++',
        if (os == OS.linux) ...['stdc++', 'm', 'dl', 'pthread'],
        if (os == OS.android) ...['c++_static', 'c++abi', 'm', 'dl', 'log'],
      ],
    ).run(input: input, output: output);
  });
}
