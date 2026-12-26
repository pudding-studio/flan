import 'dart:convert';

import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/screens/settings/api_key_screen.dart';
import 'package:flan/screens/settings/chat_model_screen.dart';
import 'package:flan/services/ai_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SharedPreferences> open(
    WidgetTester tester,
    Widget screen, {
    int active = 1,
  }) async {
    final keys = ['sample-a', 'sample-b', 'sample-c'];
    SharedPreferences.setMockInitialValues({
      'api_keys_google': jsonEncode(keys),
      'api_key_active_google': active,
      'api_key_google': keys[active],
      'api_key': keys[active],
      'api_key_anthropic': 'other',
    });
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ChatModelSettingsProvider(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return SharedPreferences.getInstance();
  }

  Future<void> remove(
    WidgetTester tester,
    int index, {
    bool cancel = false,
  }) async {
    final action = find.byIcon(Icons.delete_outline).at(index);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, cancel ? '취소' : '삭제'));
    await tester.pumpAndSettle();
  }

  for (final screen in [const ApiKeyScreen(), const ChatModelScreen()]) {
    testWidgets(
      '${screen.runtimeType}: removing a preceding key preserves the active account',
      (tester) async {
        final prefs = await open(tester, screen);
        await remove(tester, 0);
        expect(prefs.getInt('api_key_active_google'), 0);
        expect(await AiService().getApiKey('google'), 'sample-b');
        expect(prefs.getString('api_key'), 'sample-b');
        expect(prefs.getString('api_key_google'), 'sample-b');
        expect(await AiService().getApiKey('anthropic'), 'other');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('cancel, delete the active last key and clear the final key', (
    tester,
  ) async {
    final prefs = await open(tester, const ApiKeyScreen(), active: 2);
    await remove(tester, 2, cancel: true);
    expect(await AiService().getApiKey('google'), 'sample-c');
    await remove(tester, 2);
    expect(await AiService().getApiKey('google'), 'sample-b');
    await remove(tester, 1);
    await remove(tester, 0);
    for (final key in [
      'api_keys_google',
      'api_key_active_google',
      'api_key_google',
      'api_key',
    ]) {
      expect(prefs.containsKey(key), isFalse);
    }
    await expectLater(AiService().getApiKey('google'), throwsException);
  });
}
