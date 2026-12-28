import 'dart:async';

import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/services/ai_requests.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flan/services/play_updates.dart';
import 'package:flan/widgets/play_update_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.flanapp.flan/play_update');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late FutureOr<String> Function(String method) respond;

  setUp(() {
    calls = [];
    respond =
        (method) => switch (method) {
          'check' => 'available',
          'start' => 'downloading',
          'complete' => 'installing',
          _ => throw StateError(method),
        };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return respond(call.method);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> event(String value) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall('status', value)),
      (_) {},
    );
  }

  Future<PlayUpdates> show(
    WidgetTester tester, {
    String language = 'ko',
  }) async {
    final updates = PlayUpdates();
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: updates,
        child: MaterialApp(
          locale: Locale(language),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Column(
              children: [
                PlayUpdateNotice(),
                PlayUpdateNotice(inSettings: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return updates;
  }

  testWidgets(
    'only checks automatically, defers in the banner, and lets Settings retry consent',
    (tester) async {
      final updates = await show(tester);
      expect(calls, ['check']);
      expect(find.text('업데이트'), findsNWidgets(2));
      await tester.tap(find.byTooltip('나중에'));
      await tester.pump();
      expect(find.text('업데이트'), findsOneWidget);
      respond = (_) => 'cancelled';
      await tester.tap(find.text('업데이트'));
      await tester.pump();
      expect(updates.showNotice, isFalse);
      expect(calls, ['check', 'start']);
      respond = (_) => 'downloading';
      await tester.tap(find.text('업데이트'));
      await tester.pump();
      expect(updates.status, PlayUpdateStatus.downloading);
      await event('downloaded');
      await tester.pump();
      expect(calls, ['check', 'start', 'start']);
      expect(find.text('다시 시작'), findsNWidgets(2));
      await tester.tap(find.byTooltip('나중에'));
      await tester.pump();
      expect(find.text('다시 시작'), findsOneWidget);
      respond = (_) => 'installing';
      await tester.tap(find.text('다시 시작'));
      await tester.pump();
      expect(calls.last, 'complete');
    },
  );

  testWidgets(
    'ready on resume never interrupts chat, SNS, or a direct AI request',
    (tester) async {
      final updates = await show(tester);
      final release = Completer<void>();
      final tasks = GenerationTasks.instance;
      final running = [
        for (final area in [GenerationArea.chat, GenerationArea.community])
          tasks.run(GenerationTask((42, area), 'test'), (_) => release.future),
      ];
      respond = (_) => 'downloaded';
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      expect(updates.status, PlayUpdateStatus.downloaded);
      final restart = find.widgetWithText(FilledButton, '다시 시작').first;
      expect(tester.widget<FilledButton>(restart).onPressed, isNull);
      await updates.restart();
      expect(calls, ['check', 'check']);
      release.complete();
      await Future.wait(running);
      await tester.pump();
      final pressed = tester.widget<FilledButton>(restart).onPressed!;
      final held = Completer<void>();
      final direct = AiRequests.instance.run(
        AiRequest(
          owner: Object(),
          type: 'test',
          model: 'test',
          pricing: const ModelPricing.zero(),
        ),
        () => held.future,
      );
      pressed();
      await tester.pump();
      expect(tester.widget<FilledButton>(restart).onPressed, isNull);
      expect(calls, isNot(contains('complete')));
      held.complete();
      await direct;
      await tester.pump();
      respond = (_) => 'installing';
      await tester.tap(restart);
      await tester.pump();
      expect(calls.last, 'complete');
    },
  );

  testWidgets(
    'a late request cannot replace the download event, duplicate taps do not restart it',
    (tester) async {
      final updates = await show(tester);
      final slow = Completer<String>();
      respond = (_) => slow.future;
      final downloading = updates.download();
      await updates.download();
      await updates.check();
      await event('downloaded');
      slow.complete('downloading');
      await downloading;
      expect(updates.status, PlayUpdateStatus.downloaded);
      expect(calls, ['check', 'start']);
      final install = Completer<String>();
      respond = (_) => install.future;
      final installing = updates.restart();
      await updates.restart();
      install.complete('failed');
      await installing;
      expect(calls, ['check', 'start', 'complete']);
      expect(updates.status, PlayUpdateStatus.failed);
      respond = (_) => 'downloaded';
      await updates.check();
      expect(updates.status, PlayUpdateStatus.downloaded);
    },
  );

  testWidgets(
    'offline, no update and failed downloads are recoverable without forced installation',
    (tester) async {
      respond = (_) => throw PlatformException(code: 'offline');
      final updates = await show(tester);
      expect(updates.showNotice, isFalse);
      respond = (_) => 'current';
      await updates.check();
      expect(updates.status, PlayUpdateStatus.current);
      expect(updates.showNotice, isFalse);
      await event('failed');
      expect(updates.showNotice, isTrue);
      await updates.restart();
      expect(calls, ['check', 'check']);
    },
  );

  testWidgets(
    'a missing cancellation event is recovered by the next foreground check',
    (tester) async {
      final updates = await show(tester);
      await updates.download();
      expect(updates.status, PlayUpdateStatus.downloading);
      await updates.check();
      expect(updates.status, PlayUpdateStatus.available);
      expect(updates.showNotice, isFalse);
      await updates.download();
      await event('downloaded');
      expect(updates.showNotice, isTrue);
      updates.later();
      respond = (_) => throw PlatformException(code: 'offline');
      await updates.check();
      expect(updates.status, PlayUpdateStatus.downloaded);
      expect(updates.showNotice, isFalse);
      expect(calls, ['check', 'start', 'check', 'start', 'check']);
    },
  );

  testWidgets(
    'a stalled check times out silently and a manual retry gets fresh state',
    (tester) async {
      final delayed = Completer<String>();
      respond = (_) => delayed.future;
      final updates = await show(tester);
      await tester.pump(const Duration(seconds: 21));
      expect(updates.pending, isFalse);
      expect(updates.showNotice, isFalse);
      respond = (_) => 'available';
      await updates.check();
      delayed.complete('current');
      await tester.pump();
      expect(updates.status, PlayUpdateStatus.available);
      expect(updates.showNotice, isTrue);
    },
  );

  testWidgets(
    'disposing a screen while a check is pending ignores late results',
    (tester) async {
      final response = Completer<String>();
      respond = (_) => response.future;
      final updates = PlayUpdates();
      updates.dispose();
      response.complete('downloaded');
      await tester.pump();
      await event('available');
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in ['en', 'ko', 'ja']) {
    testWidgets('compact update notice fits in $locale', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await show(tester, language: locale);
      for (final status in [
        'available',
        'downloading',
        'downloaded',
        'installing',
        'failed',
      ]) {
        await event(status);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
