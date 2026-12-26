import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/prompt/chat_prompt.dart';
import 'package:flan/providers/tokenizer_provider.dart';
import 'package:flan/screens/settings/chat_prompt_screen.dart';
import 'package:flan/screens/settings/prompt_edit_screen.dart';
import 'package:flan/services/default_seeder_service.dart';
import 'package:flan/widgets/settings/settings_prompt_list_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 150 && target.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(target, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool multiple = false}) async {
    await tester.runAsync(() async {
      await DefaultSeederService().seedDefaultChatPrompts();
      if (multiple) {
        await helper.createChatPrompt(
          ChatPrompt(name: 'Template B', isDefault: true),
        );
      }
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => TokenizerProvider(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: const ChatPromptScreen(),
        ),
      ),
    );
    await waitFor(tester, find.byType(SettingsPromptListItem));
  }

  Future<void> checkCopy(WidgetTester tester, String expectedName) async {
    await tester.runAsync(() async {
      final prompts = await helper.readAllChatPrompts();
      expect(prompts, hasLength(2));
      final original = prompts.singleWhere((p) => p.isDefault);
      final copy = prompts.singleWhere((p) => !p.isDefault);
      expect(copy.name, expectedName);
      expect(copy.isSelected, isFalse);
      expect(original.isSelected, isTrue);
      expect(copy.items, hasLength(original.items.length));
      expect(copy.items.first.id, isNot(original.items.first.id));
      final ids =
          (await helper.readPromptConditions(
            copy.id!,
          )).map((c) => c.id).toSet();
      final presets = await helper.readPromptConditionPresets(copy.id!);
      expect(
        presets,
        hasLength(
          (await helper.readPromptConditionPresets(original.id!)).length,
        ),
      );
      for (final preset in presets) {
        final values = await helper.readPromptConditionPresetValues(preset.id!);
        for (final value in values) {
          expect(ids, contains(value.conditionId));
        }
      }
    });
  }

  testWidgets(
    'a template stays unsaved on cancel and creates an independent prompt on save',
    (tester) async {
      await open(tester);
      Future<void> start() async {
        await tester.tap(find.byType(FloatingActionButton));
        await waitFor(tester, find.byIcon(Icons.check));
        expect(find.text('새 프롬프트'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          isEmpty,
        );
      }

      await start();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        expect(await helper.readAllChatPrompts(), hasLength(1));
      });
      await start();
      await tester.enterText(find.byType(TextField).first, '독립 사본');
      await tester.tap(find.byIcon(Icons.check).first);
      await waitFor(
        tester,
        find.widgetWithText(SettingsPromptListItem, '독립 사본'),
      );
      await checkCopy(tester, '독립 사본');
    },
  );

  testWidgets('copy keeps all content and remaps condition references', (
    tester,
  ) async {
    await open(tester);
    final row = tester.widget<SettingsPromptListItem>(
      find.byType(SettingsPromptListItem),
    );
    row.onCopy!();
    final expected = '${row.title} (복사본)';
    await waitFor(tester, find.text(expected));
    await checkCopy(tester, expected);
  });

  testWidgets('dismissing the template chooser does not open a blank editor', (
    tester,
  ) async {
    await open(tester, multiple: true);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(PromptEditScreen), findsNothing);
    expect(find.byType(SettingsPromptListItem), findsNWidgets(2));
  });
}
