import 'dart:io';

import 'package:vibration/vibration.dart';

import 'reply_vibration.dart' show VibrationControl;

Future<VibrationControl> detectVibrationControl() async {
  if (!await Vibration.hasVibrator()) return VibrationControl.unavailable;
  if (Platform.isIOS) {
    // Older iPhones fall back to a single system pulse without Core Haptics.
    return await Vibration.hasCustomVibrationsSupport()
        ? VibrationControl.amplitude
        : VibrationControl.fixed;
  }
  return await Vibration.hasAmplitudeControl()
      ? VibrationControl.amplitude
      : VibrationControl.duration;
}

Future<void> vibrate(int duration, int amplitude) =>
    Vibration.vibrate(duration: duration, amplitude: amplitude);
