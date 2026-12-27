import 'dart:async';

import 'package:flan/services/ai_requests.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tasks = GenerationTasks.instance;
  const first = (1, GenerationArea.community);
  tearDown(() {
    expect(tasks.active, isEmpty);
    tasks.clear();
  });

  test('only the matching room and feature are locked', () async {
    final release = Completer<void>();
    final calls = <GenerationKey>[];
    Future<void> start(GenerationKey key) =>
        tasks.run(GenerationTask(key, 'community'), (task) async {
          calls.add(key);
          await release.future;
        });
    final running = [
      start(first),
      start(first),
      start((2, GenerationArea.community)),
      start((1, GenerationArea.news)),
    ];
    expect(tasks.active, hasLength(3));
    release.complete();
    await Future.wait(running);
    expect(calls, [
      first,
      (2, GenerationArea.community),
      (1, GenerationArea.news),
    ]);
    await start(first);
    expect(calls, hasLength(4));
  });

  test('cancel before preparation blocks both work and notification', () async {
    final events = <String>[];
    final task = GenerationTask(first, 'community');
    final running = tasks.run(
      task,
      (_) async => events.add('started'),
      notify: () async => events.add('ding'),
    );
    task.cancel();
    await running;
    expect(events, isEmpty);
    expect(tasks.failed(first), isNull);
  });

  test('cancel between steps prevents saving a late response', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final events = <String>[];
    final task = GenerationTask(first, 'community');
    final running = tasks.run(task, (t) async {
      started.complete();
      await gate.future;
      t.saving();
      events.add('written');
    }, notify: () async => events.add('ding'));
    await started.future;
    task.cancel();
    gate.complete();
    await running;
    expect(events, isEmpty);
    expect(tasks.failed(first), isNull);
  });

  test(
    'saving is final, a failing notification cannot trigger a second send',
    () async {
      var played = 0;
      final task = GenerationTask(first, 'community');
      await tasks.run(
        task,
        (t) async {
          t.saving();
          t.cancel();
          await t.published();
          await t.published();
        },
        notify: () async {
          played++;
          throw StateError('speaker missing');
        },
      );
      expect(played, 1);
      expect(task.canStop, isFalse);
      expect(tasks.failed(first), isNull);
    },
  );

  test(
    'failed operations release the slot and a retry replaces the failure',
    () async {
      await tasks.run(
        GenerationTask(first, 'community'),
        (_) async => throw FormatException('unusable'),
      );
      expect(tasks.failed(first), isNotNull);
      expect(tasks.active, isEmpty);
      await tasks.run(
        GenerationTask(first, 'community'),
        (_) async => throw const RequestCancelled(),
      );
      expect(tasks.failed(first), isNull);
    },
  );
}
