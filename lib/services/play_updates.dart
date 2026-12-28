import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ai_requests.dart';
import 'generation_tasks.dart';

enum PlayUpdateStatus {
  checking,
  unavailable,
  current,
  available,
  downloading,
  downloaded,
  installing,
  failed,
}

/// A download belongs to Google Play, so leaving a screen must not cancel it.
class PlayUpdates extends ChangeNotifier {
  static const _channel = MethodChannel('com.flanapp.flan/play_update');
  late final AppLifecycleListener _lifecycle;
  PlayUpdateStatus _status = PlayUpdateStatus.checking;
  PlayUpdateStatus? _deferred;
  bool _disposed = false;
  int _revision = 0;
  bool _pending = false;

  PlayUpdates() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'status') _accept(call.arguments as String?);
    });
    _lifecycle = AppLifecycleListener(onResume: check);
    unawaited(check());
  }

  PlayUpdateStatus get status => _status;
  bool get pending => _pending;
  bool get showNotice =>
      _deferred != _status &&
      _status != PlayUpdateStatus.checking &&
      _status != PlayUpdateStatus.current &&
      _status != PlayUpdateStatus.unavailable;

  bool get generating =>
      GenerationTasks.instance.active.isNotEmpty ||
      AiRequests.instance.active.isNotEmpty;

  void later() {
    _deferred = _status;
    notifyListeners();
  }

  Future<void> check() => _request('check');

  Future<void> download() async {
    if (_status != PlayUpdateStatus.available || _pending) return;
    _deferred = null;
    await _request('start');
  }

  Future<void> restart() async {
    // Recheck at the tap, even if a task started since the last frame.
    if (_status != PlayUpdateStatus.downloaded || generating || _pending) {
      return;
    }
    _deferred = null;
    await _request('complete');
  }

  Future<void> _request(String method) async {
    if (_disposed || _pending) return;
    _pending = true;
    final revision = _revision;
    notifyListeners();
    String? result;
    try {
      final operation = _channel.invokeMethod<String>(method);
      // Do not expire Google's consent screen while the user is reading it.
      result =
          await (method == 'start'
              ? operation
              : operation.timeout(const Duration(seconds: 20)));
    } on Exception {
      result = method == 'check' ? 'unavailable' : 'failed';
    }
    // A Play listener can already have delivered a more recent state.
    if (_disposed || revision != _revision) return;
    if (result == 'unavailable' &&
        method == 'check' &&
        (_status == PlayUpdateStatus.downloading ||
            _status == PlayUpdateStatus.downloaded)) {
      // A transient check failure must not hide an existing download.
      _pending = false;
      notifyListeners();
      return;
    }
    _accept(result);
  }

  void _accept(String? result) {
    _revision++;
    _pending = false;
    // Play can also return to "available" after a cancelled download while
    // our activity was paused. Let the user retry from Settings in either case.
    if (result == 'cancelled' ||
        (result == 'available' && _status == PlayUpdateStatus.downloading)) {
      _status = PlayUpdateStatus.available;
      _deferred = _status;
    } else {
      _status =
          PlayUpdateStatus.values.asNameMap()[result] ??
          PlayUpdateStatus.unavailable;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle.dispose();
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
