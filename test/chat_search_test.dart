import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/screens/chat/controllers/chat_search_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

class _TestScroll extends ItemScrollController {
  @override
  bool isAttached = true;
  final jumps = <int>[];

  @override
  void jumpTo({required int index, double alignment = 0}) {
    if (!isAttached) throw StateError('Detached list');
    jumps.add(index);
  }
}

void main() {
  late _TestScroll scroll;
  late List<ChatMessage> visible;
  late ChatSearchController controller;
  ChatMessage message(int id, String text) =>
      ChatMessage(id: id, chatRoomId: 1, role: MessageRole.user, content: text);

  setUp(() {
    scroll = _TestScroll();
    visible = [
      message(1, 'Apple APPLE ![apple](apple.png)'),
      message(2, '사과'),
      message(3, 'apple'),
    ];
    controller = ChatSearchController(
      messagesProvider: () => visible,
      displayContentBuilder: (content, index) => content,
      itemScrollController: scroll,
      itemPositionsListener: ItemPositionsListener.create(),
    );
    // The chat host schedules a rebuild on every controller notification.
    controller.addListener(WidgetsBinding.instance.scheduleFrame);
  });

  testWidgets('only visible panel text contributes to search', (tester) async {
    visible = [message(1, '<div style="color:red">Level 7<img src="badge"></div>')];
    controller.toggle();
    controller.search('badge');
    expect(controller.matches, isEmpty);
    controller.search('color');
    expect(controller.matches, isEmpty);
    controller.search('level');
    expect(controller.matches, [(0, 0)]);
    await tester.pumpAndSettle();
    controller.dispose();
  });

  testWidgets(
    'external search selects the requested occurrence without keyboard focus',
    (tester) async {
      controller.openResult(3, 'apple');
      expect(controller.isCurrentMessage(2), isTrue);
      expect(controller.currentIndex, 2);
      expect(controller.inputController.text, 'apple');
      expect(controller.focusNode.hasFocus, isFalse);
      expect(scroll.jumps, [0]);
      await tester.pumpAndSettle();
      controller.dispose();
    },
  );

  testWidgets('hidden source text falls back to the requested bubble', (
    tester,
  ) async {
    controller.openResult(1, 'apple.png');
    expect(controller.isSearching, isFalse);
    expect(scroll.jumps, [2]);
    controller.dispose();
  });

  testWidgets(
    'occurrences wrap in both directions and image links do not match',
    (tester) async {
      controller.toggle();
      controller.search('apple');
      expect(controller.matches, [(0, 0), (0, 1), (2, 0)]);
      expect(scroll.jumps, [2]);
      controller.navigate(-1);
      expect(scroll.jumps.last, 0);
      expect(controller.isCurrentMessage(2), isTrue);
      controller.navigate(1);
      controller.navigate(1);
      expect(controller.currentOccurrenceIn(0), 1);
      await tester.pump();
      expect(controller.highlightKey, isNotNull);
      await tester.pump();
      expect(controller.highlightKey, isNull);
      controller.dispose();
    },
  );

  testWidgets('only the latest query can request or release the highlight', (
    tester,
  ) async {
    controller.toggle();
    controller.search('apple');
    await tester.pump();
    final old = controller.highlightKey;
    expect(old, isNotNull);
    controller.search('사과');
    await tester.pump();
    expect(controller.highlightKey, isNotNull);
    expect(controller.highlightKey, isNot(old));
    controller.search('');
    expect(controller.highlightKey, isNull);
    expect(controller.currentIndex, -1);
    controller.toggle();
    await tester.pump();
    controller.dispose();
  });

  testWidgets('closing after a jump cancels pending frame work', (
    tester,
  ) async {
    controller.toggle();
    controller.search('apple');
    controller.toggle();
    await tester.pump();
    expect(controller.matches, isEmpty);
    expect(controller.highlightKey, isNull);
    controller.toggle();
    controller.search('사과');
    controller.dispose();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a detached list skips jumping until mounted and ignores stale queries',
    (tester) async {
      scroll.isAttached = false;
      controller.toggle();
      controller.search('apple');
      controller.search('사과');
      expect(scroll.jumps, isEmpty);
      scroll.isAttached = true;
      await tester.pump();
      expect(scroll.jumps, [1]);
      controller.dispose();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reveal and deletion preserve the selected message without scrolling',
    (tester) async {
      visible = visible.take(2).toList();
      controller.toggle();
      controller.search('apple');
      controller.navigate(1);
      expect(scroll.jumps, [1, 1]);
      visible.add(message(3, 'apple'));
      controller.refresh();
      expect(controller.matches, hasLength(3));
      expect(controller.currentOccurrenceIn(0), 1);
      expect(scroll.jumps, [1, 1]);
      controller.navigate(1);
      expect(scroll.jumps.last, 0);
      visible.removeAt(0);
      controller.refresh();
      expect(controller.currentIndex, 0);
      expect(controller.isCurrentMessage(1), isTrue);
      visible.clear();
      controller.refresh();
      expect(controller.currentIndex, -1);
      await tester.pumpWidget(const SizedBox());
      expect(controller.highlightKey, isNull);
      controller.dispose();
    },
  );
}
