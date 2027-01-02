import 'package:flan/database/database_helper.dart';
import 'package:flan/database/module_library.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/screens/character/tabs/persona_tab.dart';
import 'package:flan/screens/chat/widgets/drawer_lorebook_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    String locale = 'ko',
  }) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(locale),
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> wait(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 120 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(ready(), true);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'collapsed module controls, select, reorder and deselect in a narrow drawer',
    (tester) async {
      late ChatFixture chat;
      late ModuleLibrary db;
      late int first, second;
      await tester.runAsync(() async {
        final conn = await helper.database;
        chat = await seedChat(conn, 'A');
        db = ModuleLibrary(conn);
        first = await db.add(ExternalModule('First', {}));
        second = await db.add(ExternalModule('Second', {}));
        await db.select(chat.room, [first]);
      });
      var changes = 0;
      await pump(
        tester,
        DrawerLorebookPanel(
          folders: [],
          standaloneBooks: [],
          db: helper,
          characterId: chat.character,
          roomId: chat.room,
          onModulesChanged: () {
            changes++;
          },
        ),
      );
      expect(find.text('First'), findsNothing);
      await tester.tap(find.text('외부 모듈'));
      await wait(tester, () => find.text('First').evaluate().isNotEmpty);
      await tester.tap(find.text('Second'));
      await wait(tester, () => changes == 1);
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await wait(tester, () => changes == 2);
      expect(await tester.runAsync(() => db.selected(chat.room)), [
        second,
        first,
      ]);
      await tester.tap(find.text('First'));
      await wait(tester, () => changes == 3);
      expect(await tester.runAsync(() => db.selected(chat.room)), [second]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final lang in ['ko', 'ja', 'en']) {
    testWidgets('persona import fits a narrow $lang screen', (tester) async {
      await pump(
        tester,
        PersonaTab(personas: [], onUpdate: () {}),
        locale: lang,
      );
      expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
