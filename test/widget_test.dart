import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/settings/settings_screen.dart';
import 'package:flan/screens/tutorial/tutorial_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();

  testWidgets(
    'first launch shows onboarding even with malformed optional preferences',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'app_locale': 'ko',
        'api_keys_google': '{',
        'api_keys_anthropic': '[null, ""]',
        'custom_models': 'not an array',
      });
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      expect(find.byType(TutorialScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('legacy keys and an explicit completion flag skip onboarding', () async {
    for (final setting in [
      {'api_key': 'example'},
      {'api_key_openai': 'example'},
      {'api_keys_google': '["example"]'},
      {'api_keys_google': '{', 'tutorial_completed': true},
      {'custom_models': '[{"id":"custom"}]'},
    ]) {
      SharedPreferences.setMockInitialValues(setting);
      expect(await isTutorialCompleted(), isTrue);
    }
  });

  testWidgets('returning users can view stored characters and open settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'app_locale': 'ko',
      'tutorial_completed': true,
    });
    PackageInfo.setMockInitialValues(
      appName: 'Flan',
      packageName: 'com.flanapp.flan',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await tester.runAsync(
      () => DatabaseHelper.instance.createCharacter(Character(name: '테스트 캐릭터')),
    );
    await tester.pumpWidget(const MyApp());
    for (var i = 0; i < 100 && find.text('테스트 캐릭터').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(find.byType(CharacterScreen), findsOneWidget);
    expect(find.text('테스트 캐릭터'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(tester.takeException(), isNull);
  });
}
