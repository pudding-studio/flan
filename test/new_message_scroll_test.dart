import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/chat/chat_room_screen.dart';
import 'package:flan/screens/chat/widgets/chat_message_bubble.dart';
import 'package:flan/screens/chat/widgets/chat_room_input_bar.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final db = DatabaseHelper.instance;
  final list = find.byType(ScrollablePositionedList);
  final notice = find.text('새로운 메시지');
  final longText = List.generate(80, (i) => 'Line $i').join('\n');
  late ChatFixture fixture;
  late NavigatorState nav;

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(finder, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {int? target}) async {
    nav.push(
      MaterialPageRoute<void>(
        builder:
            (_) => ChatRoomScreen(
              chatRoomId: fixture.room,
              initialMessageId: target,
              initialQuery: target == null ? null : 'Reader',
            ),
      ),
    );
    await waitFor(tester, list);
  }

  Future<void> prepare(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'app_locale': 'ko',
      'tutorial_completed': true,
    });
    await tester.runAsync(() async {
      final database = await db.database;
      fixture = await seedChat(database, 'Reader');
      await database.update(
        'chat_messages',
        {'content': longText},
        where: 'id = ?',
        whereArgs: [fixture.messages[1]],
      );
    });
    await tester.pumpWidget(const MyApp());
    await waitFor(tester, find.text('Reader'));
    nav = Navigator.of(tester.element(find.byType(CharacterScreen)));
  }

  Future<int> reply(WidgetTester tester, String text) async {
    final task = GenerationTask((fixture.room, GenerationArea.chat), 'reply');
    await tester.runAsync(
      () => GenerationTasks.instance.run(task, (task) async {
        task.replyId = await db.createChatMessage(
          ChatMessage(
            chatRoomId: fixture.room,
            role: MessageRole.assistant,
            content: text,
            tokenCount: 10,
          ),
        );
      }),
    );
    await tester.pumpAndSettle();
    return task.replyId!;
  }

  Finder message(int id) => find.byWidgetPredicate(
    (w) => w is ChatMessageBubble && w.message.id == id,
  );

  Rect bubble(WidgetTester tester, int id) => tester.getRect(message(id));

  void expectBeginning(WidgetTester tester, int id) {
    final rect = bubble(tester, id);
    final viewport = tester.getRect(list);
    expect(rect.top, closeTo(viewport.top, 1));
    expect(rect.bottom, greaterThan(viewport.bottom));
    expect(notice, findsNothing);
  }

  Future<void> readOlder(WidgetTester tester) async {
    await open(tester);
    await tester.drag(list, const Offset(0, 360));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up), findsWidgets);
  }

  group('message editing', () {
    final editor = find.byWidgetPredicate(
      (w) => w is ChatMessageBubble && w.isEditing,
    );
    final field = find.descendant(of: editor, matching: find.byType(TextField));
    final save = find.descendant(
      of: editor,
      matching: find.byIcon(Icons.check),
    );
    final cancel = find.descendant(
      of: editor,
      matching: find.byIcon(Icons.close),
    );

    Future<void> openPhone(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      await prepare(tester);
      await open(tester);
    }

    Future<void> edit(WidgetTester tester, int id) async {
      await tester.tap(
        find.descendant(
          of: message(id),
          matching: find.byIcon(Icons.edit_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(editor, findsOneWidget);
      expect(tester.widget<ChatMessageBubble>(editor).message.id, id);
      expect(field.hitTestable(), findsOneWidget);
      await tester.tapAt(tester.getTopLeft(field) + const Offset(24, 16));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      for (final bottom in [70.0, 150.0, 260.0, 320.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: bottom);
        await tester.pump(const Duration(milliseconds: 35));
        await tester.pump();
        final viewport = tester.getRect(list);
        expect(
          tester.getRect(field).top,
          greaterThanOrEqualTo(viewport.top - 1),
        );
        expect(
          tester.getRect(save).bottom,
          lessThanOrEqualTo(viewport.bottom + 1),
        );
        expect(
          tester.getCenter(save).dx,
          greaterThan(tester.getCenter(cancel).dx),
        );
        expect(field.hitTestable(), findsOneWidget);
        expect(save.hitTestable(), findsOneWidget);
        expect(cancel.hitTestable(), findsOneWidget);
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'saving above a long reply keeps the draft and reading position',
      (tester) async {
        await openPhone(tester);
        final replyId = await reply(tester, longText);
        expectBeginning(tester, replyId);
        await tester.drag(list, const Offset(0, 130));
        await tester.pumpAndSettle();
        final id = fixture.messages.last;
        final draft =
            tester
                .widget<ChatRoomInputBar>(find.byType(ChatRoomInputBar))
                .controller;
        draft.text = 'Unsent';
        final before = bubble(tester, id);
        await edit(tester, id);
        expect(tester.widget<TextField>(field).controller!.text, 'Reader 2');
        await tester.tap(field);
        await tester.enterText(field, 'Updated');
        final nextReply = await reply(tester, longText);
        expect(field.hitTestable(), findsOneWidget);
        await tester.tap(save);
        await waitFor(tester, find.text('메시지가 수정되었습니다'));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(editor, findsNothing);
        expect(draft.text, 'Unsent');
        expect(bubble(tester, id).top, closeTo(before.top, 1));
        final updated = await tester.runAsync(() => db.readChatMessage(id));
        expect(updated!.content, 'Updated');
        expect(updated.editedAt, isNotNull);
        expect(
          (await tester.runAsync(() => db.readChatMessage(replyId)))!.content,
          longText,
        );
        await tester.tap(notice);
        await tester.pumpAndSettle();
        expectBeginning(tester, nextReply);
      },
    );

    testWidgets(
      'inline save stays tappable where the floating arrows would cover it',
      (tester) async {
        await openPhone(tester);
        await reply(tester, longText);
        await tester.drag(list, const Offset(0, 307));
        await tester.pumpAndSettle();
        final arrows = find.byIcon(Icons.keyboard_arrow_up);
        expect(arrows, findsWidgets);
        final id = fixture.messages.last;
        final before = bubble(tester, id);
        await edit(tester, id);
        expect(arrows, findsNothing);
        await tester.enterText(field, '   ');
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(editor, findsOneWidget);
        await tester.enterText(field, longText);
        await tester.pumpAndSettle();
        expect(field.hitTestable(), findsOneWidget);
        expect(save.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(field).top,
          greaterThanOrEqualTo(tester.getRect(list).top),
        );
        await tester.tap(cancel);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(arrows, findsWidgets);
        expect(bubble(tester, id), before);
      },
    );

    testWidgets(
      'a long message scrolls inside the editor and cancel keeps its text',
      (tester) async {
        await openPhone(tester);
        final id = fixture.messages[1];
        final before = bubble(tester, id);
        await edit(tester, id);
        final input = tester.widget<TextField>(field).controller!;
        expect(input.text, longText);

        final scroll = tester.state<ScrollableState>(
          find.descendant(of: field, matching: find.byType(Scrollable)),
        );
        expect(scroll.position.pixels, 0);
        final controls = tester.getRect(save);
        await tester.drag(field, const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(scroll.position.pixels, greaterThan(0));
        expect(tester.getRect(save), controls);
        await tester.enterText(field, '$longText end');
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(720, 360);
        tester.view.viewInsets = const FakeViewPadding(bottom: 210);
        await tester.pumpAndSettle();
        expect(tester.getRect(field).bottom, lessThanOrEqualTo(150));
        expect(
          scroll.position.pixels,
          closeTo(scroll.position.maxScrollExtent, 1),
        );
        expect(save.hitTestable(), findsOneWidget);
        tester.view.physicalSize = const Size(360, 720);
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();

        await tester.tap(cancel);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(editor, findsNothing);
        expect(bubble(tester, id), before);
        expect(
          (await tester.runAsync(() => db.readChatMessage(id)))!.content,
          longText,
        );
      },
    );

    testWidgets('a failed save keeps the edit available for retry', (
      tester,
    ) async {
      await openPhone(tester);
      final id = fixture.messages[1];
      await edit(tester, id);
      final database = (await tester.runAsync(() => db.database))!;
      await tester.runAsync(
        () => database.execute(
          "CREATE TRIGGER fail_edit BEFORE UPDATE ON chat_messages "
          "BEGIN SELECT RAISE(ABORT, 'test'); END;",
        ),
      );
      await tester.enterText(field, 'Retry');
      final check = tester.getRect(save);
      await tester.tap(save);
      await waitFor(tester, find.text('메시지 수정 중 오류가 발생했습니다'));
      expect(tester.getRect(save), check);
      expect(tester.widget<TextField>(field).controller!.text, 'Retry');
      await tester.runAsync(() => database.execute('DROP TRIGGER fail_edit'));
      await tester.tap(save);
      await waitFor(tester, find.text('메시지가 수정되었습니다'));
      expect(
        (await tester.runAsync(() => db.readChatMessage(id)))!.content,
        'Retry',
      );
    });
  });

  testWidgets(
    'a long reply opens at its beginning and the down arrow still goes to the end',
    (tester) async {
      await prepare(tester);
      await open(tester);
      final id = await reply(tester, longText);
      expectBeginning(tester, id);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down).last);
      await tester.pumpAndSettle();
      expect(
        bubble(tester, id).bottom,
        closeTo(tester.getRect(list).bottom, 1),
      );
    },
  );

  testWidgets(
    'reading history stays still and the chip opens the first of two replies',
    (tester) async {
      await prepare(tester);
      await readOlder(tester);
      final before = bubble(tester, fixture.messages[1]);
      final id = await reply(tester, longText);
      await reply(tester, longText);
      expect(bubble(tester, fixture.messages[1]), before);
      expect(notice, findsOneWidget);
      await tester.tap(notice);
      await tester.pumpAndSettle();
      expectBeginning(tester, id);
    },
  );

  testWidgets('scrolling back to the new reply reveals its first line', (
    tester,
  ) async {
    await prepare(tester);
    await readOlder(tester);
    final id = await reply(tester, longText);
    expect(notice, findsOneWidget);
    await tester.drag(list, const Offset(0, -410));
    await tester.pumpAndSettle();
    expectBeginning(tester, id);
  });

  testWidgets(
    'a reply received on another page opens at its beginning only once',
    (tester) async {
      await prepare(tester);
      final id = await reply(tester, longText);
      await open(tester);
      expectBeginning(tester, id);
      nav.pop();
      await tester.pumpAndSettle();
      await open(tester);
      expect(
        bubble(tester, id).bottom,
        closeTo(tester.getRect(list).bottom, 1),
      );
    },
  );

  testWidgets('leaving without tapping the chip keeps the first unread reply', (
    tester,
  ) async {
    await prepare(tester);
    await readOlder(tester);
    final id = await reply(tester, longText);
    expect(notice, findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();
    await open(tester);
    expectBeginning(tester, id);
  });

  testWidgets(
    'an explicit search target takes precedence over an unread reply',
    (tester) async {
      await prepare(tester);
      await reply(tester, longText);
      await open(tester, target: fixture.messages[0]);
      final selected = tester
          .widgetList<ChatMessageBubble>(find.byType(ChatMessageBubble))
          .where((item) => item.isCurrentSearchMatch);
      expect(selected.single.message.id, fixture.messages[0]);
    },
  );

  testWidgets(
    'a deleted unread reply does not prevent opening the next reply',
    (tester) async {
      await prepare(tester);
      final removed = await reply(tester, longText);
      await tester.runAsync(() => db.deleteChatMessage(removed));
      await open(tester);
      final id = await reply(tester, longText);
      expectBeginning(tester, id);
    },
  );

  testWidgets('a short reply stays fully visible at the bottom', (
    tester,
  ) async {
    await prepare(tester);
    await open(tester);
    final id = await reply(tester, 'Hello');
    final rect = bubble(tester, id);
    expect(rect.top, greaterThan(tester.getRect(list).top));
    expect(rect.bottom, closeTo(tester.getRect(list).bottom, 1));
    expect(notice, findsNothing);
  });
}
