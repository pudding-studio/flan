import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/reply_notification_keys.dart';
import '../platform/reply_vibration.dart';
import '../services/reply_notification_service.dart';

class SoundNotificationProvider extends ChangeNotifier {
  SoundNotificationProvider({ReplyNotificationService? service})
    : _service = service ?? ReplyNotificationService() {
    initialized = _load();
  }

  final ReplyNotificationService _service;
  late final Future<void> initialized;
  SharedPreferences? _prefs;
  bool _disposed = false;

  bool get enabled => _prefs?.get(ReplyNotificationKeys.soundEnabled) == true;
  bool get vibrationEnabled =>
      _prefs?.get(ReplyNotificationKeys.vibrationEnabled) == true;
  int get volume => _level(ReplyNotificationKeys.volume) ?? 100;
  int? get vibrationStrength => _level(ReplyNotificationKeys.strength);
  Future<VibrationControl> get vibrationControl => _service.vibrationControl;

  int? _level(String key) {
    final value = _prefs?.get(key);
    return value is int ? value.clamp(0, 100) : null;
  }

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    if (!_disposed) notifyListeners();
  }

  Future<void> _save(String key, Object? value) async {
    if (_prefs == null) await initialized;
    if (_disposed) return;
    final prefs = _prefs!;
    if (prefs.get(key) == value) return;
    // SharedPreferences updates its in-memory cache before the disk write.
    final write = switch (value) {
      bool flag => prefs.setBool(key, flag),
      int level => prefs.setInt(key, level),
      _ => prefs.remove(key),
    };
    notifyListeners();
    await write;
  }

  Future<void> setEnabled(bool value) =>
      _save(ReplyNotificationKeys.soundEnabled, value);

  Future<void> setVibrationEnabled(bool value) =>
      _save(ReplyNotificationKeys.vibrationEnabled, value);

  Future<void> setVolume(int value) =>
      _save(ReplyNotificationKeys.volume, value.clamp(0, 100));

  Future<void> setVibrationStrength(int? value) =>
      _save(ReplyNotificationKeys.strength, value?.clamp(0, 100));

  Future<bool> previewSound() => _service.playSound(volume);
  Future<bool> previewVibration() => _service.playVibration(vibrationStrength);

  Future<void> notifyReply() async {
    // The first reply may be what creates this provider.
    await initialized;
    if (_disposed) return;
    await Future.wait([
      if (enabled) _service.playSound(volume),
      if (vibrationEnabled) _service.playVibration(vibrationStrength),
    ]);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_service.dispose());
    super.dispose();
  }
}
