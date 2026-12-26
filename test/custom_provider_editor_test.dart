import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/custom_provider.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/settings/custom_model_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('provider addresses support local servers and require a valid host', () {
    for (final invalid in [
      '',
      'server',
      'https://',
      'file:///tmp/a',
      'http://a b',
      'https://host/#v1',
    ]) {
      expect(CustomProvider.parseBaseUrl(invalid), isNull, reason: invalid);
    }
    expect(
      CustomProvider.parseBaseUrl(' http://localhost:11434/v1 ')!.host,
      'localhost',
    );
    expect(
      CustomProvider.parseBaseUrl('https://example.invalid/api?a=b')!.query,
      'a=b',
    );
  });

  testWidgets(
    'provider editor validates the destination and saves the selected API format',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(780, 1260);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatModelSettingsProvider()),
            ChangeNotifierProvider(create: (_) => TokenizerProvider()),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ko'),
            home: CustomModelScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText);
      await tester.enterText(fields.at(0), '모의 서버');
      await tester.enterText(fields.at(1), 'relative/path');
      await tester.tap(find.text('Gemini'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();
      expect(find.textContaining('서버 주소'), findsOneWidget);
      expect(find.text('API 키를 입력해주세요'), findsOneWidget);
      expect(await CustomProviderRepository.loadAll(), isEmpty);

      await tester.enterText(fields.at(1), 'https://example.invalid/v1beta');
      await tester.enterText(fields.at(2), 'fake');
      final increase = find.byKey(const ValueKey('retryCountIncrease'));
      final decrease = find.byKey(const ValueKey('retryCountDecrease'));
      expect(tester.widget<IconButton>(decrease).onPressed, isNull);
      for (var i = 0; i < 12; i++) {
        await tester.tap(increase);
      }
      await tester.pump();
      expect(tester.widget<IconButton>(increase).onPressed, isNull);
      await tester.tap(decrease);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();
      final provider = (await CustomProviderRepository.loadAll()).single;
      expect(provider.name, '모의 서버');
      expect(provider.baseUrl, 'https://example.invalid/v1beta');
      expect(provider.apiFormat, ApiFormat.gemini);
      expect(provider.apiKey, 'fake');
      expect(provider.retryCount, 9);
      expect(tester.takeException(), isNull);
    },
  );
}
