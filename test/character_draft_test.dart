import 'dart:convert';
import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/providers/localization_provider.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/character/character_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();

  Future<SharedPreferences> open(
    WidgetTester tester, {
    int? id,
    String? draft,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (draft != null) {
      await prefs.setString('autosave_character_${id ?? 'new'}', draft);
    }
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LocalizationProvider()),
          ChangeNotifierProvider(create: (_) => TokenizerProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: CharacterEditScreen(characterId: id),
        ),
      ),
    );
    if (id != null) {
      for (var i = 0; i < 100 && find.text('불러오기').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('cancelling or dismissing recovery preserves the draft', (
    tester,
  ) async {
    final draft = jsonEncode({
      'name': '남길 초안',
      'timestamp': DateTime.now().toIso8601String(),
    });
    for (final cancel in [true, false]) {
      final prefs = await open(tester, draft: draft);
      if (cancel) {
        await tester.tap(find.text('취소'));
      } else {
        await tester.tapAt(const Offset(4, 4));
      }
      await tester.pumpAndSettle();
      expect(prefs.getString('autosave_character_new'), draft);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an older draft is recoverable until explicitly discarded', (
    tester,
  ) async {
    final draft = jsonEncode({
      'name': '오래된 초안',
      'timestamp':
          DateTime.now().subtract(const Duration(days: 40)).toIso8601String(),
    });
    final prefs = await open(tester, draft: draft);
    await tester.tap(find.text('불러오기'));
    await tester.pumpAndSettle();
    expect(find.text('오래된 초안'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await tester.tap(find.text('초안 삭제'));
    await tester.pumpAndSettle();
    expect(prefs.containsKey('autosave_character_new'), isFalse);
    expect(find.text('오래된 초안'), findsNothing);
  });

  testWidgets('closing immediately keeps work before a character has a name', (
    tester,
  ) async {
    final prefs = await open(tester);
    const key = 'autosave_character_new';
    expect(prefs.containsKey(key), isFalse);
    await tester.enterText(find.byType(EditableText).at(1), '별명');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(jsonDecode(prefs.getString(key)!)['nickname'], '별명');
  });

  testWidgets(
    'loading a saved character and leaving a restored draft does not overwrite it',
    (tester) async {
      final id = await tester.runAsync(
        () => DatabaseHelper.instance.createCharacter(Character(name: '원본')),
      );
      expect(id, isNotNull);
      final key = 'autosave_character_$id';
      final draft = jsonEncode({
        'name': '수정본',
        'timestamp': DateTime.now().toIso8601String(),
      });
      final prefs = await open(tester, id: id, draft: draft);
      expect(prefs.getString(key), draft);
      await tester.tap(find.text('불러오기'));
      await tester.pumpAndSettle();
      expect(find.text('수정본'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(prefs.getString(key), draft);
    },
  );

  testWidgets('old JSON image arrays and new base64 drafts both restore', (
    tester,
  ) async {
    final image =
        CoverImage(id: -1, characterId: 0, name: 'cover', order: 0).toMap()
          ..['image_data'] = [0, 1, 254, 255];
    final draft = jsonEncode({
      'name': '임시',
      'coverImages': [image],
      'timestamp': DateTime.now().toIso8601String(),
    });
    final prefs = await open(tester, draft: draft);
    await tester.tap(find.text('불러오기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '수정');
    await tester.pump(const Duration(milliseconds: 400));
    final next = prefs.getString('autosave_character_new')!;
    final decoded = jsonDecode(next);
    expect(base64Decode(decoded['coverImages'].single['image_data']), [
      0,
      1,
      254,
      255,
    ]);
    await tester.pumpWidget(const SizedBox());
    await open(tester, draft: next);
    await tester.tap(find.text('불러오기'));
    await tester.pumpAndSettle();
    expect(find.text('수정'), findsOneWidget);
  });
}
