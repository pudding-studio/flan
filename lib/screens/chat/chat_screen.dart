import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../mixins/chat_room_pagination_mixin.dart';
import '../../utils/chat_room_importer.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/chat/chat_room_list_entry.dart';
import '../../widgets/common/common_appbar.dart';
import 'chat_room_screen.dart';
import 'branch_tree_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with ChatRoomPaginationMixin {
  bool _isLoading = true;
  bool _isEditMode = false;
  final Set<int> _selectedChatRoomIds = {};
  String _sortMethod = 'date';

  @override
  void initState() {
    super.initState();
    initPagination();
  }

  @override
  void dispose() {
    disposePagination();
    super.dispose();
  }

  @override
  void onChatRoomsLoaded() {
    _sortChatRooms();
    resolveCoverImages();
  }

  @override
  Future<void> loadChatRooms() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    await super.loadChatRooms();
    if (mounted) setState(() => _isLoading = false);
  }

  void _sortChatRooms() {
    switch (_sortMethod) {
      case 'date':
        chatRooms.sort((a, b) => b.chatRoom.updatedAt.compareTo(a.chatRoom.updatedAt));
        break;
      case 'name':
        chatRooms.sort((a, b) => a.chatRoom.name.compareTo(b.chatRoom.name));
        break;
      case 'message_count':
        chatRooms.sort((a, b) => b.messageCount.compareTo(a.messageCount));
        break;
    }
  }

  void _toggleEditMode() {
    setState(() {
      _isEditMode = !_isEditMode;
      if (!_isEditMode) {
        _selectedChatRoomIds.clear();
      }
    });
  }

  void _toggleChatRoomSelection(int id) {
    setState(() {
      if (_selectedChatRoomIds.contains(id)) {
        _selectedChatRoomIds.remove(id);
      } else {
        _selectedChatRoomIds.add(id);
      }
    });
  }

  Future<void> _importChatRoom() async {
    final success =
        await ChatRoomImporter.importWithCharacterPicker(context, paginationDb);
    if (success) loadChatRooms();
  }

  Future<void> _deleteSelectedChatRooms() async {
    if (_selectedChatRoomIds.isEmpty) return;

    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.chatRoomDeleteTitle,
      content:
          l10n.chatRoomDeleteSelectedContent(_selectedChatRoomIds.length),
      confirmText: l10n.commonDelete,
      isDestructive: true,
    );

    if (confirmed == true) {
      try {
        for (final id in _selectedChatRoomIds) {
          await paginationDb.deleteChatRoom(id);
        }
        setState(() {
          _selectedChatRoomIds.clear();
          _isEditMode = false;
        });
        loadChatRooms();
        if (!mounted) return;
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatRoomDeletedSelected,
        );
      } catch (e) {
        debugPrint('Error deleting chat rooms: $e');
        if (!mounted) return;
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatRoomDeleteFailed,
        );
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPadding = screenWidth * 0.05;

    return Scaffold(
      appBar: CommonAppBar(
        title: _isEditMode
          ? l10n.chatSelectedCount(_selectedChatRoomIds.length)
          : l10n.chatTitle,
        showBackButton: false,
        showCloseButton: _isEditMode,
        onClosePressed: _toggleEditMode,
        actions: [
          if (!_isEditMode)
            CommonAppBarIconButton(
              icon: Icons.account_tree_outlined,
              tooltip: l10n.branchTree,
              onPressed: () async {
                final room = await BranchTreeScreen.choose(context);
                if (!mounted || room == null || !context.mounted) return;
                await Navigator.push(context, MaterialPageRoute(
                  builder: (_) => ChatRoomScreen(chatRoomId: room),
                ));
                if (mounted) await loadChatRooms();
              },
            ),
          if (!_isEditMode)
            CommonAppBarIconButton(
              icon: Icons.edit_outlined,
              onPressed: _toggleEditMode,
              tooltip: l10n.commonEdit,
            ),
          if (_isEditMode)
            CommonAppBarIconButton(
              icon: Icons.delete_outline,
              onPressed: _selectedChatRoomIds.isEmpty ? null : _deleteSelectedChatRooms,
              tooltip: l10n.commonDelete,
            ),
          if (!_isEditMode)
            CommonAppBarPopupMenuButton<String>(
              tooltip: l10n.commonMore,
              onSelected: (String value) {
                if (value == 'import') {
                  _importChatRoom();
                } else if (value == 'date' || value == 'name' || value == 'message_count') {
                  setState(() {
                    _sortMethod = value;
                    _sortChatRooms();
                  });
                }
              },
              itemBuilder: (BuildContext context) {
                return [
                  PopupMenuItem<String>(
                    value: 'import',
                    child: Row(
                      children: [
                        const Icon(Icons.download_outlined, size: 20),
                        const SizedBox(width: 12),
                        Text(l10n.chatRoomImport),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(
                    enabled: false,
                    child: Text(
                      l10n.chatSortMethod,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.6),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'date',
                    child: Row(
                      children: [
                        if (_sortMethod == 'date')
                          const Icon(Icons.check, size: 20)
                        else
                          const SizedBox(width: 20),
                        const SizedBox(width: 12),
                        Text(l10n.chatSortRecent),
                      ],
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'name',
                    child: Row(
                      children: [
                        if (_sortMethod == 'name')
                          const Icon(Icons.check, size: 20)
                        else
                          const SizedBox(width: 20),
                        const SizedBox(width: 12),
                        Text(l10n.chatSortName),
                      ],
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: 'message_count',
                    child: Row(
                      children: [
                        if (_sortMethod == 'message_count')
                          const Icon(Icons.check, size: 20)
                        else
                          const SizedBox(width: 20),
                        const SizedBox(width: 12),
                        Text(l10n.chatSortMessageCount),
                      ],
                    ),
                  ),
                ];
              },
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : chatRooms.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        size: 80,
                        color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.chatEmptyTitle,
                        style: TextStyle(
                          fontSize: 16,
                          color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.5),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.chatEmptySubtitle,
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  controller: chatScrollController,
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 16.0),
                  itemCount: chatRooms.length + (hasMoreChats ? 1 : 0),
                  separatorBuilder: (context, index) => const SizedBox(height: 20.0),
                  itemBuilder: (context, index) {
                    if (index >= chatRooms.length) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16.0),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final data = chatRooms[index];
                    return ChatRoomListEntry(
                      data: data,
                      db: paginationDb,
                      onChanged: loadChatRooms,
                      isEditMode: _isEditMode,
                      isSelected: _selectedChatRoomIds.contains(data.chatRoom.id),
                      onTap: () async {
                        if (_isEditMode) {
                          _toggleChatRoomSelection(data.chatRoom.id!);
                        } else {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => ChatRoomScreen(
                                chatRoomId: data.chatRoom.id!,
                              ),
                            ),
                          );
                          loadChatRooms();
                        }
                      },
                    );
                  },
                ),
    );
  }
}
