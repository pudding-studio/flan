import 'package:flutter/material.dart';
import '../models/chat/chat_room_summary.dart';
import '../database/database_helper.dart';
import '../services/generation_tasks.dart';

mixin ChatRoomPaginationMixin<T extends StatefulWidget> on State<T> {
  static const int pageSize = 15;

  final DatabaseHelper paginationDb = DatabaseHelper.instance;
  final ScrollController chatScrollController = ScrollController();
  List<ChatRoomSummary> chatRooms = [];
  bool isLoadingMoreChats = false;
  bool hasMoreChats = true;
  int chatDbOffset = 0;
  int _loadVersion = 0;

  void _replySaved() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    _loadPage(chatDbOffset > pageSize ? chatDbOffset : pageSize);
  }

  int? get paginationCharacterId => null;

  void initPagination() {
    GenerationTasks.instance.chatRevision.addListener(_replySaved);
    chatScrollController.addListener(_onChatScroll);
    loadChatRooms();
  }

  void disposePagination() {
    GenerationTasks.instance.chatRevision.removeListener(_replySaved);
    chatScrollController.removeListener(_onChatScroll);
    chatScrollController.dispose();
  }

  void _onChatScroll() {
    if (chatScrollController.position.pixels >=
        chatScrollController.position.maxScrollExtent - 200) {
      loadMoreChatRooms();
    }
  }

  Future<void> loadChatRooms() => _loadPage(pageSize);

  Future<void> _loadPage(int limit) async {
    final version = ++_loadVersion;
    try {
      final result = await paginationDb.readChatRoomSummaries(
        characterId: paginationCharacterId,
        limit: limit,
      );

      if (!mounted || _loadVersion != version) return;
      setState(() {
        chatRooms = result.summaries;
        chatDbOffset = result.queriedCount;
        hasMoreChats = result.queriedCount >= limit;
        onChatRoomsLoaded();
      });
    } catch (e) {
      debugPrint('Error loading chat rooms: $e');
    }
  }

  Future<void> loadMoreChatRooms() async {
    if (isLoadingMoreChats || !hasMoreChats) return;
    isLoadingMoreChats = true;
    final version = _loadVersion;

    try {
      final result = await paginationDb.readChatRoomSummaries(
        characterId: paginationCharacterId,
        limit: pageSize,
        offset: chatDbOffset,
      );

      if (!mounted || _loadVersion != version) return;
      setState(() {
        chatRooms.addAll(result.summaries);
        chatDbOffset += result.queriedCount;
        hasMoreChats = result.queriedCount >= pageSize;
        onChatRoomsLoaded();
      });
    } catch (e) {
      debugPrint('Error loading more chat rooms: $e');
    } finally {
      isLoadingMoreChats = false;
    }
  }

  void onChatRoomsLoaded() {}

  Future<void> resolveCoverImages() async {
    for (final data in chatRooms) {
      final cover = data.coverImage;
      if (cover != null && cover.imageData == null && cover.path != null) {
        cover.imageData = await cover.resolveImageData();
      }
    }
    if (mounted) setState(() {});
  }
}
