import 'package:flutter/material.dart';
import '../../services/generation_tasks.dart';
import '../../l10n/app_localizations.dart';
import '../../mixins/chat_room_pagination_mixin.dart';
import '../../models/character/character.dart';
import '../../models/character/cover_image.dart';
import '../../models/character/persona.dart';
import '../../models/character/start_scenario.dart';
import '../../services/agent_summary_service.dart';
import '../../utils/chat_room_importer.dart';
import '../chat/chat_room_screen.dart';
import 'character_edit_screen.dart';
import 'tabs/character_info_tab.dart';
import 'tabs/character_chat_tab.dart';
import '../../widgets/common/common_appbar.dart';

class CharacterViewScreen extends StatefulWidget {
  final int characterId;

  const CharacterViewScreen({
    super.key,
    required this.characterId,
  });

  @override
  State<CharacterViewScreen> createState() => _CharacterViewScreenState();
}

class _CharacterViewScreenState extends State<CharacterViewScreen> with SingleTickerProviderStateMixin, ChatRoomPaginationMixin {
  late TabController _tabController;

  Character? _character;
  List<CoverImage> _coverImages = [];
  List<Persona> _personas = [];
  List<StartScenario> _startScenarios = [];
  bool _isLoading = true;
  bool _hasChanges = false;

  int? _selectedPersonaIndex;
  int? _selectedScenarioIndex;
  int? _chosenPersonaId;
  int? _chosenScenarioId;
  bool _openingChat = false;
  int _characterLoad = 0;

  @override
  int? get paginationCharacterId => widget.characterId;

  @override
  void onChatRoomsLoaded() {
    resolveCoverImages();
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadCharacterData();
    initPagination();
  }

  @override
  void dispose() {
    disposePagination();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _importChatRoom() async {
    final success =
        await ChatRoomImporter.importToCharacter(context, paginationDb, widget.characterId);
    if (success) loadChatRooms();
  }

  Future<void> _loadCharacterData({bool afterChat = false}) async {
    final version = ++_characterLoad;
    if (!afterChat) setState(() => _isLoading = true);

    try {
      final id = widget.characterId;
      final character = afterChat ? _character : await paginationDb.readCharacter(id);
      final coverImages = afterChat ? _coverImages : await paginationDb.readCoverImages(id);
      final personas = await paginationDb.readPersonas(id);
      final startScenarios = await paginationDb.readStartScenarios(id);
      final defaults = character == null ? null : await paginationDb.readChatDefaults(id);
      if (!mounted || version != _characterLoad) return;
      final personaId = defaults?.persona(personas.map((p) => p.id), chosen: _chosenPersonaId);
      final scenarioId = defaults?.scenario(startScenarios.map((s) => s.id), chosen: _chosenScenarioId);
      final persona = personas.indexWhere((p) => p.id == personaId);
      final scenario = startScenarios.indexWhere((s) => s.id == scenarioId);

      setState(() {
        _character = character;
        _coverImages = coverImages;
        _personas = personas;
        _startScenarios = startScenarios;
        _selectedPersonaIndex = persona < 0 ? null : persona;
        _selectedScenarioIndex = scenario < 0 ? null : scenario;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading character data: $e');
      if (!mounted || version != _characterLoad) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _navigateToEdit() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => CharacterEditScreen(
          characterId: widget.characterId,
        ),
      ),
    );

    if (mounted && result == true) {
      _hasChanges = true;
      _loadCharacterData();
    }
  }

  Future<void> _createNewChat() async {
    if (_character == null || _openingChat) return;
    _openingChat = true;
    final int chatRoomId;
    try {
      final characterId = widget.characterId;
      final chatRoom = await paginationDb.prepareNewChat(
        characterId,
        personaId: _chosenPersonaId,
        scenarioId: _chosenScenarioId,
      );
      if (!mounted) return;
      chatRoomId = await paginationDb.createChatRoom(chatRoom);

      await AgentSummaryService().seedFromCharacterBooks(
        chatRoomId: chatRoomId,
        characterId: characterId,
      );
    } catch (e) {
      debugPrint('Error creating chat: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).characterViewChatCreateFailed),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    } finally {
      _openingChat = false;
    }
    if (mounted) await _openChat(chatRoomId, isNew: true);
  }

  Future<void> _openChat(int chatRoomId, {bool isNew = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatRoomScreen(chatRoomId: chatRoomId),
      ),
    );
    _chosenPersonaId = null;
    _chosenScenarioId = null;
    if (isNew && !GenerationTasks.instance.active.any((task) => task.room == chatRoomId)) {
      try {
        await paginationDb.discardEmptyRoom(chatRoomId);
      } catch (e) {
        debugPrint('Error discarding empty chat: $e');
      }
    }
    if (!mounted) return;
    await _loadCharacterData(afterChat: true);
    if (mounted) loadChatRooms();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final l10n = AppLocalizations.of(context);
    if (_character == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Center(
          child: Text(l10n.chatRoomCannotLoad),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(_hasChanges);
        }
      },
      child: Scaffold(
        appBar: CommonAppBar(
          title: _character!.name,
          onBackPressed: () => Navigator.of(context).pop(_hasChanges),
          actions: [
            CommonAppBarIconButton(
              icon: Icons.download_outlined,
              onPressed: _importChatRoom,
              tooltip: l10n.chatRoomImport,
              offsetX: 0.0,
            ),
            CommonAppBarIconButton(
              icon: Icons.edit_outlined,
              onPressed: _navigateToEdit,
              tooltip: l10n.commonEdit,
              offsetX: 0.0,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: Transform.translate(
              offset: const Offset(0, -16),
              child: TabBar(
                controller: _tabController,
                tabs: [
                  Tab(text: l10n.characterViewTabInfo),
                  Tab(text: l10n.characterViewTabChat),
                ],
                labelColor: Theme.of(context).colorScheme.primary,
                unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
                indicatorColor: Theme.of(context).colorScheme.primary,
                indicatorSize: TabBarIndicatorSize.tab,
              ),
            ),
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            CharacterInfoTab(
              character: _character!,
              coverImages: _coverImages,
              personas: _personas,
              startScenarios: _startScenarios,
              selectedPersonaIndex: _selectedPersonaIndex,
              selectedScenarioIndex: _selectedScenarioIndex,
              onPersonaIndexChanged: (index) => setState(() {
                _selectedPersonaIndex = index;
                _chosenPersonaId = index == null ? null : _personas[index].id;
              }),
              onScenarioIndexChanged: (index) => setState(() {
                _selectedScenarioIndex = index;
                _chosenScenarioId = index == null ? null : _startScenarios[index].id;
              }),
              onNewChat: _createNewChat,
            ),
            CharacterChatTab(
              chatRooms: chatRooms,
              hasMoreChats: hasMoreChats,
              scrollController: chatScrollController,
              db: paginationDb,
              onChatRoomsChanged: loadChatRooms,
              onNewChat: _createNewChat,
              onChatRoomTap: (item) => _openChat(item.chatRoom.id!),
            ),
          ],
        ),
      ),
    );
  }
}
