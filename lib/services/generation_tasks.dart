import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat/chat_message.dart';
import '../models/chat/unified_model.dart';
import '../models/news/news_article.dart';
import '../models/prompt/prompt_parameters.dart';
import 'ai_requests.dart';
import 'ai_service.dart';

enum GenerationArea { chat, community, news, diary }

typedef GenerationKey = (int room, GenerationArea area);

enum GenerationPhase { preparing, waiting, saving, summarizing }

enum GenerationEvent { changed, sent, saved, finished, emotion }

typedef GenerationListener =
    Future<void> Function(
      GenerationTask task,
      GenerationEvent event,
      Object? error,
    );

/// One user action, including all the HTTP calls needed to publish a news batch.
class GenerationTask {
  GenerationTask(this.key, this.type, {this.targetId, this.date});

  final GenerationKey key;
  final String type;
  final int? targetId;
  final String? date;
  final started = DateTime.now();
  final _client = AiService();
  final postIds = <int>[], commentIds = <int>[], articleIds = <int>[];
  final articles = <int, List<NewsArticle>>{};
  GenerationPhase phase = GenerationPhase.preparing;
  int retry = 0;
  String? unsentText;
  ChatMessage? sentMessage;
  int? sentMessageId;
  String? emotion;
  Object? summaryError;
  int? replyId;
  bool _cancelled = false;
  bool _published = false;
  Future<void> Function()? _notify;

  int get room => key.$1;
  bool get canStop =>
      !_cancelled &&
      !_published &&
      (phase == GenerationPhase.preparing || phase == GenerationPhase.waiting);
  AiRequest? get request =>
      AiRequests.instance.active
          .where((r) => identical(r.owner, _client))
          .firstOrNull;

  void cancel() {
    if (!canStop) return;
    _cancelled = true;
    request?.cancel();
    _changed();
  }

  void check() {
    if (_cancelled) throw const RequestCancelled();
  }

  void _changed() {
    unawaited(GenerationTasks.instance._emit(this, GenerationEvent.changed));
  }

  /// Resolve settings before calling this method so cancellation during
  /// preparation cannot start a late HTTP request.
  Future<AiResponse> send({
    required String systemPrompt,
    required List<Map<String, dynamic>> contents,
    required UnifiedModel model,
    PromptParameters? promptParameters,
    int? characterId,
    String? logType,
  }) async {
    check();
    phase = GenerationPhase.waiting;
    retry = 0;
    _changed();
    final response = await _client.sendMessage(
      systemPrompt: systemPrompt,
      contents: contents,
      model: model,
      promptParameters: promptParameters,
      characterId: characterId,
      chatRoomId: room,
      logType: logType ?? type,
      onRetry: (attempt) {
        retry = attempt;
        _changed();
      },
    );
    check();
    return response;
  }

  Future<void> sent(ChatMessage message) async {
    sentMessageId = message.id;
    sentMessage = message;
    await GenerationTasks.instance._emit(this, GenerationEvent.sent);
    unsentText = null;
    sentMessage = null;
  }

  Future<void> emotionPicked(String? value) async {
    if (value == null) return;
    emotion = value;
    await GenerationTasks.instance._emit(this, GenerationEvent.emotion);
  }

  /// Once the database write starts, the action is no longer cancellable.
  void saving() {
    check();
    phase = GenerationPhase.saving;
    _changed();
  }

  Future<void> published({bool summarizing = false}) async {
    check();
    if (_published) return;
    _published = true;
    if (summarizing) phase = GenerationPhase.summarizing;
    final notify = _notify;
    if (notify != null) unawaited(_notifyOnce(notify));
    await GenerationTasks.instance._emit(this, GenerationEvent.saved);
  }

  Future<void> _notifyOnce(Future<void> Function() notify) async {
    try {
      await notify();
    } catch (_) {
      // Device failures must never turn a saved reply into a retry.
    }
  }
}

/// A route can come and go without taking ownership of the running operation.
/// Failed operations retain retry data in memory only, without the screen.
class GenerationTasks extends ChangeNotifier {
  GenerationTasks._();
  static final instance = GenerationTasks._();

  final chatRevision = ValueNotifier<int>(0);
  // Keep the first unseen reply even if the room was closed during generation.
  final _unreadReplies = <int, int>{};
  int? firstUnreadReply(int room) => _unreadReplies[room];
  void markRepliesRead(int room) => _unreadReplies.remove(room);

  final _running = <GenerationKey, GenerationTask>{};
  final _failed = <GenerationKey, GenerationTask>{};
  final _observers = <GenerationKey, Set<GenerationListener>>{};

  Iterable<GenerationTask> get active => _running.values;
  GenerationTask? current(GenerationKey key) => _running[key];
  GenerationTask? failed(GenerationKey key) => _failed[key];

  void observe(GenerationKey key, GenerationListener listener) =>
      (_observers[key] ??= {}).add(listener);

  void detach(GenerationKey key, GenerationListener listener) {
    final observers = _observers[key];
    observers?.remove(listener);
    if (observers != null && observers.isEmpty) _observers.remove(key);
  }

  void discard(GenerationKey key) => _failed.remove(key);

  Future<void> _emit(
    GenerationTask task,
    GenerationEvent event, [
    Object? error,
  ]) async {
    if (event == GenerationEvent.saved && task.key.$2 == GenerationArea.chat) {
      // Regeneration can become a new reply if its original was deleted.
      if (task.replyId != null && task.replyId != task.targetId) {
        _unreadReplies.putIfAbsent(task.room, () => task.replyId!);
      }
      chatRevision.value++;
    }
    notifyListeners();
    final listeners = _observers[task.key]?.toList() ?? [];
    for (final listener in listeners) {
      try {
        await listener(task, event, error);
      } catch (e, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: stack),
        );
      }
    }
  }

  Future<void> run(
    GenerationTask task,
    Future<void> Function(GenerationTask) work, {
    Future<void> Function()? notify,
  }) async {
    final key = task.key;
    if (_running.containsKey(key)) return;
    _running[key] = task;
    task._notify = notify;
    final previous = _failed.remove(key);
    if (previous != null) task.articles.addAll(previous.articles);
    Object? failure;
    try {
      await _emit(task, GenerationEvent.changed);
      task.check();
      await work(task);
      await task.published();
    } catch (error) {
      failure = task._cancelled ? const RequestCancelled() : error;
      if (!task._published && failure is! RequestCancelled) {
        _failed[key] = task;
        if (_failed.length > 32) _failed.remove(_failed.keys.first);
      }
    } finally {
      task._notify = null;
      _running.remove(key);
      await _emit(task, GenerationEvent.finished, failure);
    }
  }

  void clear({int? room, bool cancelRunning = true}) {
    _unreadReplies.removeWhere((key, _) => room == null || key == room);
    _failed.removeWhere((key, _) => room == null || key.$1 == room);
    if (!cancelRunning) return;
    for (final task in active.toList()) {
      if (room == null || task.room == room) task.cancel();
    }
  }
}
