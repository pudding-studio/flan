import 'package:flan/database/database_helper.dart';
import 'package:flan/main.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/screens/character/character_screen.dart';
import 'package:flan/screens/chat/chat_room_screen.dart';
import 'package:flan/screens/chat/widgets/chat_message_bubble.dart';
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

  Rect bubble(WidgetTester tester, int id) {
    return tester.getRect(
      find.byWidgetPredicate(
        (w) => w is ChatMessageBubble && w.message.id == id,
      ),
    );
  }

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
