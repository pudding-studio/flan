import 'package:audioplayers/audioplayers.dart';

import '../platform/reply_vibration.dart';

/// Previews and incoming replies use the same device settings and asset.
class ReplyNotificationService {
  ReplyNotificationService({
    AudioPlayer Function()? createPlayer,
    Future<VibrationControl> Function() detectControl = detectVibrationControl,
    Future<void> Function(int, int) pulse = vibrate,
  }) : _createPlayer = createPlayer ?? AudioPlayer.new,
       _detectControl = detectControl,
       _pulse = pulse;

  final AudioPlayer Function() _createPlayer;
  final Future<VibrationControl> Function() _detectControl;
  final Future<void> Function(int, int) _pulse;
  AudioPlayer? _player;
  bool _disposed = false;

  late final Future<VibrationControl> vibrationControl = _detectControl()
      .catchError((Object _) => VibrationControl.unavailable);

  Future<bool> playSound(int volume) async {
    if (_disposed || volume <= 0) return false;
    try {
      final player = _player ??= _createPlayer();
      await player.stop();
      if (_disposed) return false;
      await player.play(
        AssetSource('sounds/notification.wav'),
        volume: volume.clamp(0, 100) / 100,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> playVibration(int? strength) async {
    final level = strength?.clamp(0, 100);
    if (_disposed || level == 0) return false;
    try {
      final control = await vibrationControl;
      if (_disposed || control == VibrationControl.unavailable) return false;

      // Preserve the original device-default pulse until the user adjusts it.
      const durationMs = 250;
      final duration =
          control == VibrationControl.duration && level != null
              ? (durationMs * level / 100).round().clamp(1, durationMs)
              : durationMs;
      final amplitude =
          control == VibrationControl.amplitude && level != null
              ? (255 * level / 100).round().clamp(1, 255)
              : -1;
      await _pulse(duration, amplitude);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _player?.dispose();
    } catch (_) {
      // A player that failed to initialize can also fail to release.
    }
  }
}
