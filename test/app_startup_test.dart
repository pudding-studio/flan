import 'dart:async';

import 'package:flan/widgets/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'storage failure can be retried without exposing the error or starting twice',
    (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final retry = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        AppStartup(
          initialize: () {
            if (++calls == 1) throw StateError('sensitive database path');
            return retry.future;
          },
          child: const Text('ready', textDirection: TextDirection.ltr),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('sensitive'), findsNothing);
      expect(find.text('ready'), findsNothing);
      expect(find.text('재시도'), findsOneWidget);
      await tester.tap(find.text('재시도'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('재시도'), findsNothing);
      retry.complete();
      await tester.pumpAndSettle();
      expect(find.text('ready'), findsOneWidget);
      expect(calls, 2);
    },
  );

  testWidgets('a rebuild while loading reuses the pending initialization', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    Widget app() => AppStartup(
      initialize: () {
        calls++;
        return pending.future;
      },
      child: const Text('ready', textDirection: TextDirection.ltr),
    );
    await tester.pumpWidget(app());
    await tester.pumpWidget(app());
    expect(calls, 1);
    expect(find.text('ready'), findsNothing);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('ready'), findsOneWidget);
  });
}
