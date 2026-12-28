import 'package:flutter/widgets.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../models/chat/chat_message.dart';
import '../../../utils/chat_content_formatter.dart';

/// Searches the rendered portion of the conversation, in message order.
class ChatSearchController extends ChangeNotifier {
  final List<ChatMessage> Function() messagesProvider;
  final String Function(String content) displayContentBuilder;
  final ItemScrollController itemScrollController;
  final ItemPositionsListener itemPositionsListener;

  ChatSearchController({
    required this.messagesProvider,
    required this.displayContentBuilder,
    required this.itemScrollController,
    required this.itemPositionsListener,
  });

  final TextEditingController inputController = TextEditingController();
  final FocusNode focusNode = FocusNode();
  bool _isSearching = false;
  bool _disposed = false;
  int _generation = 0;
  String _query = '';
  List<(int msgIdx, int occIdx)> _matches = [];
  Set<int> _matchedMessages = {};
  int _currentIndex = -1;
  int? _currentMessageId;
  GlobalKey? _highlightKey;

  bool get isSearching => _isSearching;
  List<(int msgIdx, int occIdx)> get matches => _matches;
  int get currentIndex => _currentIndex;
  GlobalKey? get highlightKey => _highlightKey;

  bool isMatchedMessage(int messageIndex) =>
      _matchedMessages.contains(messageIndex);

  int currentOccurrenceIn(int messageIndex) =>
      isCurrentMessage(messageIndex) ? _matches[_currentIndex].$2 : -1;

  bool isCurrentMessage(int messageIndex) =>
      _currentIndex >= 0 && _matches[_currentIndex].$1 == messageIndex;

  void toggle() {
    if (_disposed) return;
    _isSearching = !_isSearching;
    if (_isSearching) {
      focusNode.requestFocus();
      notifyListeners();
    } else {
      focusNode.unfocus();
      inputController.clear();
      search('');
    }
  }

  // An external search can target the second or later matching message.
  // Do not focus the keyboard when entering from the result list.
  void openResult(int messageId, String query) {
    if (_disposed) return;
    _isSearching = true;
    _query = query;
    inputController.text = query;
    _currentMessageId = messageId;
    _find(keepPosition: true);
    if (_currentMessageId == messageId) {
      _scrollToResult();
      return;
    }
    // Formatting rules can hide part of the searchable source text.
    final messages = messagesProvider();
    final index = messages.indexWhere((m) => m.id == messageId);
    toggle();
    if (index != -1 && itemScrollController.isAttached) {
      itemScrollController.jumpTo(index: messages.length - 1 - index, alignment: 0.4);
    }
  }

  void search(String query) {
    if (_disposed) return;
    _query = query;
    _find(keepPosition: false);
    if (_matches.isNotEmpty) _scrollToResult();
  }

  /// Keep the same occurrence after edits, deletion, or revealing buffered
  /// replies. A content update must not initiate a new scroll.
  void refresh() {
    if (_disposed || _query.isEmpty) return;
    _find(keepPosition: true);
  }

  void _find({required bool keepPosition}) {
    _generation++;
    _highlightKey = null;
    final oldOccurrence = _currentIndex >= 0 ? _matches[_currentIndex].$2 : 0;
    final messages = messagesProvider();
    final matches = <(int, int)>[];
    final matchedMessages = <int>{};
    final query = _query.toLowerCase();
    int? retained;
    for (int i = 0; query.isNotEmpty && i < messages.length; i++) {
      final content =
          displayContentBuilder(messages[i].content)
              .replaceAll(ChatContentFormatter.imageMarkdownPattern, '')
              .toLowerCase();
      int start = 0;
      int occurrence = 0;
      while (true) {
        final pos = content.indexOf(query, start);
        if (pos == -1) break;
        if (keepPosition &&
            _currentMessageId != null &&
            messages[i].id == _currentMessageId &&
            occurrence == oldOccurrence) {
          retained = matches.length;
        }
        matchedMessages.add(i);
        matches.add((i, occurrence++));
        start = pos + query.length;
      }
    }
    _matches = matches;
    _matchedMessages = matchedMessages;
    _currentIndex = matches.isEmpty ? -1 : (retained ?? 0);
    _currentMessageId =
        _currentIndex < 0 ? null : messages[matches[_currentIndex].$1].id;
    notifyListeners();
  }

  void navigate(int direction) {
    if (_disposed || _matches.isEmpty) return;
    final messages = messagesProvider();
    final next = (_currentIndex + direction) % _matches.length;
    final index = _matches[next].$1;
    if (index >= messages.length) {
      refresh();
      return;
    }
    _currentIndex = next;
    _currentMessageId = messages[index].id;
    _highlightKey = null;
    notifyListeners();
    _scrollToResult();
  }

  void _scrollToResult() {
    if (_disposed || !_isSearching || _currentIndex < 0) return;
    final generation = ++_generation;
    final messageIndex = _matches[_currentIndex].$1;
    final listIndex = messagesProvider().length - 1 - messageIndex;
    if (listIndex < 0) return;
    bool active() => !_disposed && generation == _generation && _isSearching;

    void ensureVisible() {
      if (!active()) return;
      final key = GlobalKey();
      _highlightKey = key;
      notifyListeners();
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!active()) return;
        final ctx = key.currentContext;
        if (ctx != null && ctx.mounted) {
          await Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            alignment: 0,
          );
        }
        if (!active()) return;
        _highlightKey = null;
        notifyListeners();
      });
    }

    void go() {
      if (!active() || !itemScrollController.isAttached) return;
      final positions = itemPositionsListener.itemPositions.value;
      if (positions.any((p) => p.index == listIndex)) {
        ensureVisible();
      } else {
        itemScrollController.jumpTo(index: listIndex, alignment: 0.5);
        WidgetsBinding.instance.addPostFrameCallback((_) => ensureVisible());
      }
    }

    if (itemScrollController.isAttached) {
      go();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => go());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    inputController.dispose();
    focusNode.dispose();
    super.dispose();
  }
}
