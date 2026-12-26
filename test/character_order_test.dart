import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/character/character.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:reorderable_grid_view/reorderable_grid_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  Future<List<int>> seed() async => [
    for (var i = 0; i < 3; i++)
      await helper.createCharacter(Character(name: 'Item $i', sortOrder: i)),
  ];

  Future<List<int>> order() async {
    final db = await helper.database;
    final rows = await db.query(
      'characters',
      columns: ['id'],
      orderBy: 'sort_order',
    );
    return rows.map((row) => row['id'] as int).toList();
  }

  test('failed reorders always roll back the entire sequence', () async {
    final ids = await seed();
    await expectLater(
      helper.updateCharacterOrder([ids.last, ids.last, ids.first]),
      throwsArgumentError,
    );
    await expectLater(
      helper.updateCharacterOrder([ids.last, -1, ids.first]),
      throwsStateError,
    );
    expect(await order(), ids);
    final db = await helper.database;
    await db.execute('''
      CREATE TRIGGER reject_order BEFORE UPDATE OF sort_order ON characters
      WHEN NEW.id = ${ids[1]}
      BEGIN SELECT RAISE(ABORT, 'forced'); END
    ''');
    await expectLater(
      helper.updateCharacterOrder(ids.reversed),
      throwsException,
    );
    expect(await order(), ids);
    expect((await helper.readCharacter(ids.last))!.sortOrder, 2);
  });

  test(
    'back-to-back moves preserve the last order and unrelated edits',
    () async {
      final ids = await seed();
      final latest = (await helper.readCharacter(ids.first))!.copyWith(
        name: 'edited',
        nickname: 'alias',
        updatedAt: DateTime(2025, 1, 3),
      );
      await helper.updateCharacter(latest);
      final expected = [ids[1], ids[2], ids.first];
      await Future.wait([
        helper.updateCharacterOrder(ids.reversed),
        helper.updateCharacterOrder(expected),
      ]);
      expect(await order(), expected);
      expect(
        (await helper.readCharacter(ids.first))!.toMap(),
        latest.copyWith(sortOrder: 2).toMap(),
      );
    },
  );

  for (final grid in [true, false]) {
    testWidgets(
      '${grid ? "grid" : "list"} moves an item down one place and back',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'tutorial_completed': true,
          'app_locale': 'ko',
          'character_sort_method': 'custom',
          'character_is_grid_view': grid,
        });
        PackageInfo.setMockInitialValues(
          appName: 'Flan',
          packageName: 'com.flanapp.flan',
          version: '1.0.0',
          buildNumber: '1',
          buildSignature: '',
        );
        final ids = (await tester.runAsync(seed))!;
        await tester.pumpWidget(const MyApp());
        final view = find.byType(
          grid ? ReorderableGridView : ReorderableListView,
        );
        for (var i = 0; i < 200 && view.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();
        expect(view, findsOneWidget);
        await tester.runAsync(() async {
          final db = await helper.database;
          await db.update(
            'characters',
            {'nickname': 'newer'},
            where: 'id = ?',
            whereArgs: [ids.first],
          );
        });
        Future<void> move(int from, int to, List<int> expected) async {
          final callback =
              grid
                  ? tester.widget<ReorderableGridView>(view).onReorder
                  : tester.widget<ReorderableListView>(view).onReorder;
          callback(from, to);
          await tester.pumpAndSettle();
          for (var i = 0; i < 100; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
            final stored = await tester.runAsync(order);
            if (stored?.first == expected.first) break;
          }
          expect(await tester.runAsync(order), expected);
        }

        await move(0, grid ? 1 : 2, [ids[1], ids.first, ids.last]);
        await move(1, 0, ids);
        expect(
          (await tester.runAsync(
            () => helper.readCharacter(ids.first),
          ))!.nickname,
          'newer',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
