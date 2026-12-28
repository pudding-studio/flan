import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../database/database_helper.dart';

/// Persists only the composer. Edits to an existing bubble use a separate field.
class ChatDraftController extends TextEditingController {
  ChatDraftController(this.room, this.onSaveError) {
    addListener(_edited);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) flush();
      },
    );
  }

  final int room;
  final VoidCallback onSaveError;
  final _db = DatabaseHelper.instance;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  String _observed = '';
  bool _initialized = false;
  bool _dirty = false;
  bool _closed = false;
  Future<void>? _pending;

  Future<void> restore() async {
    if (_initialized) return;
    final saved = await _db.readChatDraft(room);
    if (_closed || _initialized) return;
    _initialized = true;
    _observed = saved;
    value = TextEditingValue(
      text: saved,
      selection: TextSelection.collapsed(offset: saved.length),
    );
  }

  void _edited() {
    if (text == _observed) return;
    _initialized = true;
    _observed = text;
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), flush);
  }

  Future<void> flush() {
    _timer?.cancel();
    if (!_dirty) return _pending ?? Future.value();
    _dirty = false;
    final snapshot = _observed;
    return _pending = _db.saveChatDraft(room, snapshot).catchError((Object _) {
      if (!_closed && snapshot == _observed) {
        _dirty = true;
        onSaveError();
      }
    });
  }

  // The matching draft was cleared by the same transaction as the message.
  void sent(String? submitted) {
    if (submitted == null) return;
    _initialized = true;
    if (submitted != text) return;
    _timer?.cancel();
    _dirty = false;
    _observed = '';
    clear();
  }

  @override
  void dispose() {
    _closed = true;
    _lifecycle.dispose();
    unawaited(flush());
    super.dispose();
  }
}
