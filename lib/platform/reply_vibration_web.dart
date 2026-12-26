import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'reply_vibration.dart' show VibrationControl;

@JS('navigator.vibrate')
external JSFunction? get _vibrate;

Future<VibrationControl> detectVibrationControl() async =>
    _vibrate == null ? VibrationControl.unavailable : VibrationControl.duration;

Future<void> vibrate(int duration, int amplitude) async {
  if (!web.window.navigator.vibrate(duration.toJS)) {
    throw StateError('Browser declined vibration');
  }
}
