import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('org.tunepal/audio');

/// Asks to use the microphone where that has to happen before recording. Linux
/// and Windows have no such step.
Future<bool> requestMicrophone() async {
  if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return true;
  return await _channel.invokeMethod<bool>('requestMicrophone') ?? false;
}

/// Sets up iOS's audio session for playing back.
Future<void> preparePlayback() async {
  if (Platform.isIOS) await _channel.invokeMethod<void>('preparePlayback');
}

/// Stops the screen turning off, which would stop the music, while playing.
Future<void> keepAwake(bool awake) async {
  if (Platform.isAndroid || Platform.isIOS) await _channel.invokeMethod<void>('keepAwake', awake);
}
