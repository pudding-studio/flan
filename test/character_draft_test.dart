import 'dart:convert';
import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/providers/localization_provider.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/character/character_edit_screen.dart';
import 'package:flan/services/agent/agent_tools.dart';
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
          home: const Scaffold(),
          initialRoute: '/edit',
          routes: {'/edit': (_) => CharacterEditScreen(characterId: id)},
        ),
      ),
    );
    if (id != null) {
      final loading = find.byType(CircularProgressIndicator);
      for (var i = 0; i < 150 && loading.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }
    await tester.pumpAndSettle();
    return prefs;
  }

  test(
    'creating and modifying agent records preserves manual drafts',
    () async {
      final db = DatabaseHelper.instance;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('autosave_character_new', 'manual new');
      final result = await CreateCharacterTool(db).execute({'name': 'agent'});
      expect(result.success, isTrue);
      expect(prefs.getString('autosave_character_new'), 'manual new');
      final id = result.data['id'] as int;
      final key = 'autosave_character_$id';
      await prefs.setString(key, 'manual edit');
      final args = {'characterId': id, 'name': 'one'};
      for (final (create, update, remove) in [
        (CreatePersonaTool(db), UpdatePersonaTool(db), DeletePersonaTool(db)),
        (
          CreateStartScenarioTool(db),
          UpdateStartScenarioTool(db),
          DeleteStartScenarioTool(db),
        ),
        (
          CreateCharacterBookTool(db),
          UpdateCharacterBookTool(db),
          DeleteCharacterBookTool(db),
        ),
      ]) {
        final created = await create.execute(args);
        expect(created.success, isTrue);
        final entry = {'id': created.data['id'] as int};
        expect(
          (await update.execute({...entry, 'name': 'two'})).success,
          isTrue,
        );
        expect((await remove.execute(entry)).success, isTrue);
        expect(prefs.getString(key), 'manual edit');
      }
      await db.deleteCharacter(id);
      expect(prefs.containsKey(key), isFalse);
      expect(prefs.getString('autosave_character_new'), 'manual new');
    },
  );

  testWidgets(
    'restoring an edit keeps newer agent changes to unrelated fields',
    (tester) async {
      final db = DatabaseHelper.instance;
      final id =
          (await tester.runAsync(
            () => db.createCharacter(Character(name: '원본', nickname: '기존')),
          ))!;
      final prefs = await open(tester, id: id);
      await tester.enterText(find.byType(EditableText).first, '수동 편집');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      final key = 'autosave_character_$id';
      final draft = prefs.getString(key)!;
      expect(jsonDecode(draft)['editedFields'], ['name']);
      await tester.runAsync(() async {
        await UpdateCharacterTool(db).execute({'id': id, 'nickname': '새 별명'});
        await CreatePersonaTool(
          db,
        ).execute({'characterId': id, 'name': '새 페르소나'});
      });
      expect(prefs.getString(key), draft);
      await open(tester, id: id);
      expect(find.textContaining('덮어쓸 수 있습니다'), findsOneWidget);
      await tester.tap(find.text('불러오기'));
      await tester.pumpAndSettle();
      expect(find.text('수동 편집'), findsOneWidget);
      expect(find.text('새 별명'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.check).first);
      for (var i = 0; i < 150 && prefs.containsKey(key); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();
      expect(prefs.containsKey(key), isFalse);
      final saved = await tester.runAsync(() => db.readCharacter(id));
      expect(saved!.name, '수동 편집');
      expect(saved.nickname, '새 별명');
      expect(
        (await tester.runAsync(() => db.readPersonas(id)))!.single.name,
        '새 페르소나',
      );
    },
  );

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
