import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat/chat_model.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/request_usage.dart';

class RequestCancelled implements Exception {
  const RequestCancelled();
  @override
  String toString() => 'Request cancelled';
}

/// Scoped to one logical send, including its backoff and provider retries.
/// No request text, credentials or response body is kept by the monitor.
class AiRequest {
  final Object owner;
  final String type;
  final String model;
  final ModelPricing pricing;
  final int? roomId;
  final DateTime started = DateTime.now();
  final _abort = Completer<void>();
  bool _done = false;
  int _retry = 0;
  final _clock = Stopwatch();
  bool _recorded = false;

  void beginAttempt() {
    check();
    _clock
      ..reset()
      ..start();
    _recorded = false;
  }

  RequestMeasurement? measure(UsageMetadata? usage, bool success) {
    if (cancelled || _recorded) return null;
    _recorded = true;
    _clock.stop();
    return RequestMeasurement(
      elapsedMs: _clock.elapsedMilliseconds,
      success: success,
      pricing: pricing,
      usage: usage,
    );
  }

  int get retry => _retry;
  bool get cancelled => _abort.isCompleted;

  AiRequest({
    required this.owner,
    required this.type,
    required this.model,
    required this.pricing,
    this.roomId,
  });

  void cancel() {
    if (!_done && !cancelled) _abort.complete();
  }

  void check() {
    if (cancelled) throw const RequestCancelled();
  }

  void retrying(int attempt) {
    check();
    _retry = attempt;
    AiRequests.instance._changed();
  }

  Future<void> wait(Duration delay) async {
    check();
    final done = Completer<void>();
    final timer = Timer(delay, done.complete);
    try {
      await Future.any([_abort.future, done.future]);
      check();
    } finally {
      timer.cancel();
    }
  }

  static Future<http.Response> post(
    Uri url, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final request = AiRequests.current;
    request?.check();
    final client = http.Client();
    try {
      final message =
          http.AbortableRequest(
              'POST',
              url,
              abortTrigger: request?._abort.future,
            )
            ..headers.addAll(headers)
            ..body = body;
      final response = await http.Response.fromStream(
        await client.send(message),
      );
      request?.check();
      return response;
    } catch (_) {
      request?.check();
      rethrow;
    } finally {
      client.close();
    }
  }
}

class AiRequests extends ChangeNotifier {
  AiRequests._();
  static final instance = AiRequests._();
  static final _key = Object();
  static AiRequest? get current => Zone.current[_key] as AiRequest?;
  final _active = <AiRequest>{};
  List<AiRequest> get active => List.unmodifiable(_active);

  void _changed() => notifyListeners();

  Future<T> run<T>(AiRequest request, Future<T> Function() send) async {
    _active.add(request);
    _changed();
    try {
      request.check();
      // A transport that cannot abort can still complete after the user
      // stopped. Only this race can deliver the result to the caller.
      final work = runZoned(send, zoneValues: {_key: request});
      final result = await Future.any<T>([
        work,
        request._abort.future.then<T>((_) => throw const RequestCancelled()),
      ]);
      request.check();
      return result;
    } catch (_) {
      request.check();
      rethrow;
    } finally {
      request._done = true;
      _active.remove(request);
      _changed();
    }
  }
}
