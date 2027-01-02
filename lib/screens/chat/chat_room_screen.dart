import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../widgets/common/trash_actions.dart';
import '../../widgets/common/request_controls.dart';
import '../../services/generation_tasks.dart';
import '../../mixins/generation_screen.dart';
import 'chat_generation.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../../l10n/app_localizations.dart';
import '../../models/chat/chat_room.dart';
import '../../models/chat/chat_message.dart';
import '../../models/character/character.dart';
import '../../models/character/character_book_folder.dart';
import '../../models/character/cover_image.dart';
import '../../models/character/emotion_mode.dart';
import '../../utils/character_card_parser.dart';
import '../../models/character/persona.dart';
import '../../models/character/start_scenario.dart';
import '../../models/prompt/chat_prompt.dart';
import '../../models/prompt/prompt_regex_rule.dart';
import '../../utils/cbs/cbs_app_bridge.dart';
import '../../utils/cbs/cbs_context.dart';
import '../../utils/chat_content_formatter.dart';
import '../../utils/risu_display.dart';
import '../../utils/card_rules.dart';
import '../../database/module_library.dart';
import '../../utils/risu_markup.dart';
import '../../utils/risu_media.dart';
import '../../database/database_helper.dart';
import '../../database/risu_state.dart';
import '../../providers/tokenizer_provider.dart';
import '../../utils/common_dialog.dart';
import '../../utils/token_counter.dart';
import '../../services/auto_summary_service.dart';
import '../../services/chat_branch_service.dart';
import 'branch_tree_screen.dart';
import '../../models/chat/chat_message_metadata.dart';
import '../../models/chat/unified_model.dart';
import '../../models/chat/model_preset.dart';
import '../../utils/metadata_parser.dart';
import '../../widgets/common/common_appbar.dart';
import '../../providers/chat_background_provider.dart';
import '../../providers/chat_model_provider.dart';
import 'chat_send_errors.dart';
import 'controllers/chat_message_edit_controller.dart';
import 'controllers/chat_draft_controller.dart';
import 'controllers/chat_search_controller.dart';
import 'widgets/chat_message_bubble.dart';
import 'widgets/chat_room_character_avatar.dart';
import 'widgets/chat_room_drawer.dart';
import 'widgets/chat_room_header.dart';
import 'widgets/chat_room_input_bar.dart';
import 'widgets/chat_room_more_menu.dart';
import 'widgets/chat_room_scroll_buttons.dart';
import 'widgets/chat_room_search_app_bar.dart';
import 'widgets/chat_usage_metadata_dialog.dart';
import '../character/character_view_screen.dart';
import 'chat_sending_phase.dart';

class ChatRoomScreen extends StatefulWidget {
  final int chatRoomId;
  final int? initialMessageId;
  final String? initialQuery;

  const ChatRoomScreen({
    super.key,
    required this.chatRoomId,
    this.initialMessageId,
    this.initialQuery,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> with GenerationScreen<ChatRoomScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<ChatRoomDrawerState> _drawerKey = GlobalKey<ChatRoomDrawerState>();
  DrawerTab _drawerTab = DrawerTab.info;
  final DatabaseHelper _db = DatabaseHelper.instance;
  @override
  GenerationKey get generationKey => (widget.chatRoomId, GenerationArea.chat);
  int _loadVersion = 0;
  bool _openedResult = false;
  final AutoSummaryService _autoSummaryService = AutoSummaryService();
  late final _messageController = ChatDraftController(widget.chatRoomId, () {
    if (!mounted) return;
    CommonDialog.showSnackBar(
      context: context, message: AppLocalizations.of(context).chatDraftSaveFailed,
    );
  });
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener = ItemPositionsListener.create();

  ChatRoom? _chatRoom;
  Character? _character;
  StartScenario? _startScenario;
  List<ChatMessage> _messages = [];
  List<CoverImage> _coverImages = [];
  List<CoverImage> _backgroundImages = [];
  RisuAssets _assets = RisuAssets(const {});
  RisuDisplay? _display;
  CardRules? _cardRules;
  Map<String, String> _cardVars = {};
  CbsContext? _displayContext;
  // Subset of assets restricted to additional images. Used by the
  // conversation-view renderer to look up per-speaker avatars of the form
  // `${speakerName}_default` without falling back to cover images when no
  // such additional image exists.
  Map<String, String> _additionalImagePathMap = {};
  bool _isLoading = true;
  SendingPhase _sendingPhase = SendingPhase.none;
  SendingPhase get _currentPhase => switch (generation?.phase) {
    GenerationPhase.preparing => SendingPhase.preparing,
    GenerationPhase.waiting || GenerationPhase.saving => SendingPhase.waiting,
    GenerationPhase.summarizing => SendingPhase.summarizing,
    null => _sendingPhase,
  };
  bool get _isSending => _currentPhase != SendingPhase.none;
  late final ChatMessageEditController _editController =
      ChatMessageEditController(onChanged: () => setState(() {}));
  Map<int, ChatMessageMetadata> _metadataMap = {};
  int? _summaryThresholdIndex;
  Set<int> _summarizedMessageIds = {};
  bool _showMorePanel = false;
  bool _ignoreClosingKeyboard = false;
  bool _showScrollButtons = false;
  bool _arrowsOverlapEditor = false;
  // Number of latest messages withheld from the rendered list while the user
  // is scrolled up. Keeps the visible itemCount stable so the viewport never
  // jumps when new assistant messages arrive. Revealed when the user scrolls
  // back to the bottom or taps the "new messages" chip / scroll-to-bottom.
  int _hiddenNewMessageCount = 0;
  List<ChatPrompt> _chatPrompts = [];
  List<Persona> _personas = [];
  List<PromptRegexRule> _regexRules = [];
  final FocusNode _messageFocusNode = FocusNode();
  late final _inputFocusNodes = [
    _messageFocusNode,
    _searchController.focusNode,
    _editController.focusNode,
  ];

  int get _visibleMessageCount =>
      (_messages.length - _hiddenNewMessageCount).clamp(0, _messages.length);

  late final ChatSearchController _searchController = ChatSearchController(
    messagesProvider: () => _hiddenNewMessageCount == 0
        ? _messages
        : _messages.sublist(0, _visibleMessageCount),
    displayContentBuilder: (content, index) => _buildDisplayContent(content, index: index),
    itemScrollController: _itemScrollController,
    itemPositionsListener: _itemPositionsListener,
  );

  @override
  void initState() {
    super.initState();
    for (final node in _inputFocusNodes) {
      node.addListener(_onInputFocusChanged);
    }
    _itemPositionsListener.itemPositions.addListener(_onScrollChanged);
    _searchController.addListener(_onSearchChanged);
    _loadChatData();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  /// How far (as a share of the viewport height) the newest message must
  /// move away from the bottom before the user counts as scrolled up and
  /// the scroll buttons show.
  static const double _scrolledUpThreshold = 0.25;

  void _onScrollChanged() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) return;
    // The list is reversed: index 0 is the newest message, and its leading
    // edge sits at the bottom (0) until the user scrolls up.
    final newest = positions.where((p) => p.index == 0).firstOrNull;
    final nowShowButtons =
        newest == null || newest.itemLeadingEdge < -_scrolledUpThreshold;
    final wasShowingButtons = _showScrollButtons;
    // Reveal buffered messages on the transition from "scrolled up" back to
    // the bottom. Without the transition guard, being already at the bottom
    // when the chip arrives would immediately clear it with nothing to show.
    final shouldReveal = wasShowingButtons &&
        !nowShowButtons &&
        _hiddenNewMessageCount > 0;
    // Keep the unread-message logic independent of the arrows' visibility.
    final overlap = nowShowButtons &&
        _editController.overlapsBottom(ChatRoomScrollButtons.arrowExtent);
    if (nowShowButtons != _showScrollButtons || overlap != _arrowsOverlapEditor) {
      setState(() {
        _showScrollButtons = nowShowButtons;
        _arrowsOverlapEditor = overlap;
      });
      if (shouldReveal) _revealReplies();
    }
  }

  void _revealReplies() {
    final first = _visibleMessageCount;
    if (first >= _messages.length) return;
    setState(() => _hiddenNewMessageCount = 0);
    _searchController.refresh();
    _readFrom(first);
  }

  void _readFrom(int first) {
    final id = _messages[first].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_itemScrollController.isAttached ||
          first >= _visibleMessageCount ||
          _messages[first].id != id) {
        return;
      }
      // The list runs upwards. The bottom of the previous bubble (or header)
      // is the start of the first reply, regardless of its rendered height.
      _itemScrollController.jumpTo(
        index: _visibleMessageCount - first,
        alignment: 1,
      );
      GenerationTasks.instance.markRepliesRead(widget.chatRoomId);
    });
  }

  void _onInputFocusChanged() {
    if (!_ignoreClosingKeyboard && !_showMorePanel) return;
    if (_inputFocusNodes.any((node) => node.hasFocus)) {
      setState(() {
        _showMorePanel = false;
        _ignoreClosingKeyboard = false;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ignoreClosingKeyboard && MediaQuery.viewInsetsOf(context).bottom == 0) {
      _ignoreClosingKeyboard = false;
    }
  }

  @override
  void dispose() {
    for (final node in _inputFocusNodes) {
      node.removeListener(_onInputFocusChanged);
    }
    _messageFocusNode.dispose();
    _messageController.dispose();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _itemPositionsListener.itemPositions.removeListener(_onScrollChanged);
    _editController.dispose();
    super.dispose();
  }

  Future<void> _loadChatData({bool showLoading = true}) async {
    final version = ++_loadVersion;
    if (showLoading && mounted) setState(() => _isLoading = true);

    try {
      await _messageController.restore();
      final chatRoom = await _db.readChatRoom(widget.chatRoomId);
      if (chatRoom == null) {
        throw Exception('Chat room not found');
      }

      final character = await _db.readCharacter(chatRoom.characterId);
      final messages = await _db.readChatMessagesByChatRoom(widget.chatRoomId);
      final coverImages = await _db.readCoverImages(chatRoom.characterId);
      final additionalImages = await _db.readAdditionalImages(
        chatRoom.characterId, includeBytes: false,
      );
      final backgroundImages = await _db.readBackgroundImages(chatRoom.characterId);
      // Build name→path map for <img="name"> tag resolution.
      // Additional images without a local path are fetched only on display.
      final imagePathMap = <String, String>{};
      final additionalImagePathMap = <String, String>{};
      final imageExtPattern = RegExp(
        r'\.(png|jpe?g|gif|webp|bmp|heic|avif)$',
        caseSensitive: false,
      );
      final deferred = <String, Future<Uint8List?> Function()>{};
      for (final img in [...coverImages, ...additionalImages]) {
        if (img.name.isEmpty) continue;
        final isAsset = img.imageType == 'additional';
        var source = _imageSource(img);
        if (source == null && isAsset && img.id != null) {
          final key = '${RisuAssets.databasePrefix}${img.id}';
          deferred[key] = () => _db.readAssetBytes(chatRoom.characterId, img.id!);
          source = key;
        }
        if (source == null) continue;
        final path = source;
        imagePathMap.putIfAbsent(img.name, () => path);
        if (isAsset) {
          final stripped = img.name.replaceFirst(imageExtPattern, '');
          additionalImagePathMap.putIfAbsent(img.name, () => path);
          additionalImagePathMap.putIfAbsent(stripped, () => path);
        }
      }

      // Emotion images answer to RisuAI's emotion tags and, when no other
      // image has the name, to <img="name"> as well.
      final emotionImageMap = <String, String>{};
      for (final img in await _db.readEmotionImages(chatRoom.characterId)) {
        final source = _imageSource(img);
        if (source == null || img.name.isEmpty) continue;
        emotionImageMap.putIfAbsent(img.name.toLowerCase(), () => source);
        imagePathMap.putIfAbsent(img.name, () => source);
      }

      // 설정집 등장인물 이미지 등록. `<img="{bookName}_{imgName}">` 혹은
      // `<img="{subName}_{imgName}">` 태그를 해결하기 위해, 각 등장인물
      // character_book 항목의 name + subNameList를 모든 alias로 삼아 각각
      // `{alias}_{imgName}` 키로 경로를 등록한다.
      final folders =
          await _db.readCharacterBookFolders(chatRoom.characterId);
      final folderBooks = <CharacterBook>[];
      for (final folder in folders) {
        folderBooks.addAll(await _db.readCharacterBooksByFolder(folder.id!));
      }
      final standaloneBooks =
          await _db.readStandaloneCharacterBooks(chatRoom.characterId);
      final characterBooks = [
        ...folderBooks,
        ...standaloneBooks,
      ].where((b) => b.category == CharacterBookCategory.character);
      for (final book in characterBooks) {
        if (book.id == null) continue;
        final bookImages = await _db.readCharacterBookImages(book.id!);
        if (bookImages.isEmpty) continue;
        final aliases = <String>{
          if (book.name.isNotEmpty) book.name,
          ...book.subNameList,
        };
        for (final img in bookImages) {
          final source = _imageSource(img);
        if (source == null || img.name.isEmpty) continue;
          for (final alias in aliases) {
            final key = '${alias}_${img.name}';
            imagePathMap.putIfAbsent(key, () => source);
            final strippedImg = img.name.replaceFirst(imageExtPattern, '');
            if (strippedImg != img.name) {
              imagePathMap.putIfAbsent(
                '${alias}_$strippedImg',
                () => source,
              );
            }
          }
        }
      }
      final metadataList = await _db.readChatMessageMetadataByChatRoom(widget.chatRoomId);
      final metadataMap = <int, ChatMessageMetadata>{};
      for (final m in metadataList) {
        metadataMap[m.chatMessageId] = m;
      }

      StartScenario? startScenario;
      if (chatRoom.selectedStartScenarioId != null) {
        startScenario = await _db.readStartScenario(chatRoom.selectedStartScenarioId!);
      }

      final chatPrompts = await _db.readAllChatPrompts();
      final personas = character != null
          ? await _db.readPersonas(character.id!)
          : <Persona>[];

      final modules = await ModuleLibrary(await _db.database).active(widget.chatRoomId);
      final display = character == null ? null : modules.display(character);
      final cardVars = display == null ? <String, String>{}
          : await RisuState.read(await _db.database, widget.chatRoomId, display.script);
      final media = await _db.readCardMedia(chatRoom.characterId, includeBytes: false);
      final assets = RisuAssets(
        imagePathMap,
        emotions: emotionImageMap,
        onAction: display == null ? null : _onCardAction,
        media: [
          for (final item in media)
            RisuMedia(
              item.name,
              video: item.imageType == 'video',
              path: item.path,
              read: () => _db.readAssetBytes(chatRoom.characterId, item.id!),
            ),
        ],
        deferred: deferred,
        localOnly: display != null || additionalImages.isNotEmpty || media.isNotEmpty,
      );
      final regexRules = chatRoom.selectedChatPromptId != null
          ? await _db.readPromptRegexRules(chatRoom.selectedChatPromptId!)
          : <PromptRegexRule>[];

      // Load summarized message IDs and calculate threshold index
      final summarizedIds = await _autoSummaryService.getSummarizedMessageIds(widget.chatRoomId);
      int? summaryThresholdIndex;
      final summarySettings = await _db.getAutoSummarySettings(0);
      if (summarySettings != null && summarySettings.isEnabled && messages.isNotEmpty) {
        int cumulative = 0;
        for (int i = messages.length - 1; i >= 0; i--) {
          cumulative += messages[i].tokenCount;
          if (cumulative >= summarySettings.tokenThreshold) {
            summaryThresholdIndex = i;
            break;
          }
        }
      }

      if (!mounted || version != _loadVersion) return;

      final tasks = GenerationTasks.instance;
      final unread = tasks.firstUnreadReply(widget.chatRoomId);
      final first = unread == null
          ? -1
          : messages.indexWhere((m) => m.id == unread);
      final openResult = !_openedResult && widget.initialMessageId != null;
      if (unread != null && (first < 0 || openResult)) {
        // A deleted reply must not block the next one. A specific search
        // target takes precedence over positioning at the newest replies.
        tasks.markRepliesRead(widget.chatRoomId);
      }
      final buffer = first >= 0 && _showScrollButtons && !openResult;
      setState(() {
        _chatRoom = chatRoom;
        _character = character;
        _startScenario = startScenario;
        _messages = messages;
        _hiddenNewMessageCount = buffer ? messages.length - first : 0;
        _coverImages = coverImages;
        _backgroundImages = backgroundImages;
        _assets = assets;
        _display = display;
        _cardRules = character == null ? null : modules.rules(character);
        _cardVars = cardVars;
        _additionalImagePathMap = additionalImagePathMap;
        _metadataMap = metadataMap;
        _summaryThresholdIndex = summaryThresholdIndex;
        _summarizedMessageIds = summarizedIds;
        _chatPrompts = chatPrompts;
        _personas = personas;
        _refreshDisplayContext();
        _regexRules = regexRules;
        _isLoading = false;
      });
      _searchController.refresh();
      if (openResult) {
        _openedResult = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _searchController.openResult(widget.initialMessageId!, widget.initialQuery ?? '');
        });
      } else if (first >= 0 && !buffer) {
        _readFrom(first);
      }
      if (showLoading) showGenerationFailure();

    } catch (e) {
      debugPrint('Error loading chat data: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }


  Future<void> _sendMessage() async {
    if (!mounted || _isSending) return;
    final text = _messageController.text;
    // The keyboard can disappear before the platform releases its inset.
    FocusScope.of(context).unfocus();
    setState(() {
      _showMorePanel = false;
      _ignoreClosingKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    });
    await _generate(text: text);
  }

  Future<void> _generate({String? text, int? regenerate}) async {
    if (!mounted || _isSending || _chatRoom == null || _character == null) return;
    if (regenerate != null) {
      final index = _messages.indexWhere((m) => m.id == regenerate);
      if (index <= 0 || _messages[index - 1].role != MessageRole.user) return;
    }
    final run = ChatGeneration(context, _chatRoom!, _character!, _messages, _metadataMap);
    final flush = _messageController.flush();
    await runGeneration('ai', (task) async {
      await flush;
      task.check();
      await run.run(task, text: text);
    }, targetId: regenerate);
  }

  @override
  Future<void> messageSent(GenerationTask task) async {
    _showSentMessage(task.sentMessage!);
    _messageController.sent(task.unsentText);
  }

  @override
  Future<void> generationSaved(GenerationTask task) => _loadChatData(showLoading: false);

  @override
  Future<void> generationFailed(GenerationTask task) => _loadChatData(showLoading: false);

  @override
  Future<void> generationFinished(GenerationTask task) async {
    if (task.phase != GenerationPhase.summarizing) return;
    if (task.summaryError case final error?) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.chatRoomSummaryFailed(error.toString()))),
      );
    }
    await _loadChatData(showLoading: false);
  }

  @override
  void emotionPicked(GenerationTask task) {
    final index = _messages.indexWhere((m) => m.id == task.replyId);
    if (index != -1) {
      setState(() {
        _messages[index] = _messages[index].copyWith(emotion: task.emotion);
      });
    }
  }

  @override
  String generationError(GenerationTask task, Object error, AppLocalizations l) {
    if (error is ChatModelLoadException || error is ChatPromptLoadException) {
      return error.toString();
    }
    return task.targetId != null
        ? l.chatRoomMessageRegenerateFailed(error.toString())
        : l.chatRoomMessageSendFailed(error.toString());
  }

  @override
  Future<void> retryGeneration(GenerationTask task) async {
    if (task.targetId case final id?) return _regenerateMessage(id);
    if (task.sentMessageId != null) {
      if (_messages.lastOrNull?.id == task.sentMessageId) await _resendLastUserMessage();
    } else if (task.unsentText case final text?) {
      await _generate(text: text);
    } else {
      await _resendLastUserMessage();
    }
  }

  /// Puts the user's own message on screen as soon as it is saved, instead
  /// of with the reply, so it can be read and edited while the reply is
  /// pending. Sending is the user's own action at the bottom of the chat,
  /// so anything still held back by deferred rendering is revealed with it.
  void _showSentMessage(ChatMessage message) {
    if (!mounted) return;
    setState(() {
      final index = _messages.indexWhere((m) => m.id == message.id);
      _messages = index == -1
          ? [..._messages, message]
          : [
              for (var i = 0; i < _messages.length; i++)
                i == index ? message : _messages[i],
            ];
      _refreshDisplayContext();
      _hiddenNewMessageCount = 0;
      GenerationTasks.instance.markRepliesRead(widget.chatRoomId);
    });
    _searchController.refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_itemScrollController.isAttached) return;
      _itemScrollController.scrollTo(
        index: 0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _deleteMessage(int messageId) async {
    final moved = await moveToTrash(context, TrashKind.message, [messageId]);
    if (mounted && moved) await _loadChatData(showLoading: false);
  }

  Future<void> _onCardAction(String action, bool inline) async {
    final display = _display;
    if (display == null) return;
    try {
      final db = await _db.database;
      final updated = await db.transaction(
        (tx) => RisuState.apply(
          tx, widget.chatRoomId, display.script, action, inline: inline,
        ),
      );
      if (!mounted || _display != display) return;
      if (updated != null) {
        setState(() {
          _cardVars = updated;
          _refreshDisplayContext();
        });
        return;
      }
    } catch (_) {
      if (!mounted) return;
    }
    CommonDialog.showSnackBar(
      context: context,
      message: AppLocalizations.of(context).risuActionFailed,
    );
  }

  void _refreshDisplayContext() {
    final display = _display;
    _displayContext = display == null ? null : CbsContext(
      charName: _character?.name ?? '',
      userName: _personas.where((p) => p.id == _chatRoom?.selectedPersonaId)
          .firstOrNull?.name ?? '',
      messages: _messages.map(cbsMessageOf).toList(),
      defaultChatVars: display.variables,
      chatVars: _cardVars,
    );
    if (display != null) {
      _assets.updatePanel(_cardVars, display.stylesFor(
        _displayContext!, MediaQuery.sizeOf(context).width,
      ));
    }
  }

  String _buildDisplayContent(String content, {String? emotion, int index = -1}) {
    final user = index >= 0 && index < _messages.length &&
        _messages[index].role == MessageRole.user;
    return ChatContentFormatter.buildDisplayContent(
      content: _cardRules?.apply(content, CardStage.display,
          role: user ? 'user' : 'model',
          depth: index < 0 ? _messages.length : _messages.length - 1 - index) ?? content,
      chatRoom: _chatRoom,
      regexRules: _regexRules,
      assets: _assets,
      display: _display,
      context: _displayContext,
      index: index,
      emotion: emotion,
    );
  }

  /// A file path where images are stored as files; web keeps only bytes,
  /// so those are shown through a data URI.
  static String? _imageSource(CoverImage image) {
    if (image.path != null) return image.path;
    final bytes = image.imageData;
    if (bytes == null) return null;
    final mime = CharacterCardParser.detectMimeType(bytes);
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<void> _saveEditMessage(ChatMessage message) async {
    if (!_editController.isEditing(message) || _editController.saving) return;
    final content = _editController.input.text.trim();
    if (content.isEmpty) return;
    _editController.saving = true;
    try {
      final tokenizer = context.read<TokenizerProvider>().selectedTokenizer;
      final updated = message.copyWith(
        content: content,
        tokenCount: TokenCounter.estimateTokenCount(content, tokenizer: tokenizer),
        editedAt: DateTime.now(),
      );
      await _updateMetadataFromContent(message, content);
      if (await _db.updateChatMessage(updated) == 0) {
        throw StateError('Message no longer exists');
      }
      await _db.updateChatRoomTotalTokenCount(widget.chatRoomId);
    } catch (error) {
      debugPrint('Error editing message: ${error.runtimeType}');
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).chatRoomMessageEditFailed,
      );
      return;
    } finally {
      _editController.saving = false;
    }
    if (!mounted) return;
    _editController.cancel();
    await _loadChatData(showLoading: false);
    if (!mounted) return;
    CommonDialog.showSnackBar(
      context: context,
      message: AppLocalizations.of(context).chatRoomMessageEdited,
    );
  }

  /// Refreshes an AI message's date/time/location metadata from [content]
  /// after it changed in place. Existing metadata is kept when [content]
  /// carries no tags.
  Future<void> _updateMetadataFromContent(
    ChatMessage message,
    String content,
  ) async {
    if (message.role != MessageRole.assistant || message.id == null) return;
    final parsed = MetadataParser.parse(content);
    if (parsed.location == null && parsed.date == null && parsed.time == null) {
      return;
    }
    final existingMetadata = _metadataMap[message.id!];
    if (existingMetadata != null) {
      // Keep the pin: only the tags the content now carries change.
      await _db.updateChatMessageMetadata(existingMetadata.copyWith(
        location: parsed.location,
        date: parsed.date,
        time: parsed.time,
      ));
    } else {
      await _db.createChatMessageMetadata(ChatMessageMetadata(
        chatMessageId: message.id!,
        chatRoomId: widget.chatRoomId,
        location: parsed.location,
        date: parsed.date,
        time: parsed.time,
      ));
    }
  }

  /// Shows an earlier (or later) reply of a regenerated AI message.
  Future<void> _selectMessageVersion(ChatMessage message, int index) async {
    if (_isSending || message.id == null || index == message.versionIndex) {
      return;
    }
    try {
      final updated = message.withVersionSelected(index);
      await _db.updateChatMessage(updated);
      await _updateMetadataFromContent(updated, updated.content);
      await _db.updateChatRoomTotalTokenCount(widget.chatRoomId);
      await _loadChatData(showLoading: false);
    } catch (e) {
      debugPrint('Error switching message version: $e');
    }
  }

  /// Summarizes from the start or the previous pin up to [messageId], for
  /// a range the automatic summary missed. The range has to end at a pin
  /// so the next automatic range starts after it, so the message is pinned.
  Future<void> _summarizeUpTo(int messageId) async {
    if (_isSending) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.chatRoomSummarizeUpToTitle,
      content: l10n.chatRoomSummarizeUpToContent,
      confirmText: l10n.chatRoomSummarizeUpToConfirm,
    );
    if (confirmed != true || !mounted) return;
    final metadata = _metadataMap[messageId];
    if (metadata == null) return;

    setState(() => _sendingPhase = SendingPhase.summarizing);
    try {
      if (!metadata.isPinned) {
        await _db.updateChatMessageMetadata(metadata.copyWith(isPinned: true));
      }
      await _autoSummaryService.summarizeUpTo(
        chatRoomId: widget.chatRoomId,
        pinMessageId: messageId,
      );
      if (mounted) {
        CommonDialog.showSnackBar(
            context: context, message: l10n.chatRoomSummaryCreated);
      }
    } catch (e) {
      debugPrint('Manual summary failed: $e');
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatRoomSummaryFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        await _loadChatData(showLoading: false);
        if (mounted) setState(() => _sendingPhase = SendingPhase.none);
      }
    }
  }

  Future<void> _togglePin(int messageId) async {
    final metadata = _metadataMap[messageId];
    if (metadata == null || metadata.id == null) return;

    final updated = metadata.copyWith(isPinned: !metadata.isPinned);
    await _db.updateChatMessageMetadata(updated);
    setState(() {
      _metadataMap[messageId] = updated;
    });
  }

  void _showMoreMenu() {
    if (_showMorePanel) {
      setState(() => _showMorePanel = false);
    } else {
      FocusScope.of(context).unfocus();
      setState(() => _showMorePanel = true);
    }
  }

  Future<void> _saveRoomSettings(ChatRoom updated) async {
    final previous = _chatRoom!;
    setState(() => _chatRoom = updated);
    try {
      await _db.updateChatRoom(updated, previous: previous);
    } catch (_) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).customModelSaveFailed,
      );
      await _loadChatData(showLoading: false);
    }
  }

  Future<void> _onModelPresetChanged(String preset) async {
    if (_chatRoom == null) return;
    final provider = context.read<ChatModelSettingsProvider>();
    await provider.initialized;
    if (!mounted || _chatRoom == null) return;
    final updated = _chatRoom!.copyWith(
      selectedModelId: _chatRoom!.selectedModelId ??
          (preset == ModelPreset.custom.name && !provider.hasPrimaryLoadFailed
              ? provider.selectedModel.id
              : null),
      modelPreset: preset,
      updatedAt: DateTime.now(),
    );
    await _saveRoomSettings(updated);
  }

  Future<void> _onModelChanged(UnifiedModel model) async {
    if (_chatRoom == null) return;
    final updated = _chatRoom!.copyWith(selectedModelId: model.id);
    await _saveRoomSettings(updated);
  }

  Future<void> _onPromptChanged(int? promptId) async {
    if (_chatRoom == null || promptId == _chatRoom!.selectedChatPromptId) return;
    _regexRules = [];
    await _saveRoomSettings(_chatRoom!.copyWith(
      selectedChatPromptId: promptId,
      selectedConditionPresetId: null,
      updatedAt: DateTime.now(),
    ));
    if (promptId == null || !mounted) return;
    final rules = await _db.readPromptRegexRules(promptId);
    if (!mounted || _chatRoom?.selectedChatPromptId != promptId) return;
    setState(() => _regexRules = rules);
    _searchController.refresh();
  }

  Future<void> _onPresetChanged(int? presetId) async {
    if (_chatRoom == null) return;
    final updated = _chatRoom!.copyWith(
      selectedConditionPresetId: presetId,
      updatedAt: DateTime.now(),
    );
    await _saveRoomSettings(updated);
  }

  Future<void> _onShowImagesChanged(bool value) async {
    if (_chatRoom == null) return;
    final updated = _chatRoom!.copyWith(
      showImages: value,
      updatedAt: DateTime.now(),
    );
    await _saveRoomSettings(updated);
  }

  Future<void> _onPersonaChanged(int? personaId) async {
    if (_chatRoom == null) return;
    final updated = _chatRoom!.copyWith(
      selectedPersonaId: personaId,
      updatedAt: DateTime.now(),
    );
    await _saveRoomSettings(updated);
    final personas = await _db.readPersonas(updated.characterId);
    if (!mounted) return;
    setState(() {
      _personas = personas;
      _refreshDisplayContext();
    });
  }

  Future<void> _onAutoPinMessageCountChanged(int? count) async {
    if (_chatRoom == null) return;
    final updated = _chatRoom!.copyWith(
      autoPinByMessageCount: count,
      updatedAt: DateTime.now(),
    );
    await _saveRoomSettings(updated);
  }

  Future<void> _resendLastUserMessage() async {
    if (_messages.lastOrNull?.role == MessageRole.user) await _generate();
  }

  Future<void> _createBranch(int messageIndex) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.chatRoomBranchTitle,
      content: l10n.chatRoomBranchContent,
      confirmText: l10n.chatRoomBranchConfirm,
    );

    if (confirmed != true) return;
    if (_chatRoom == null || _character == null) return;

    try {
      final newChatRoomId = await ChatBranchService.instance.createBranch(
        source: _chatRoom!,
        messages: _messages,
        metadataMap: _metadataMap,
        branchAtIndex: messageIndex,
      );

      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.chatRoomBranchCreated,
      );
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => ChatRoomScreen(chatRoomId: newChatRoomId),
        ),
      );
    } catch (e) {
      debugPrint('Error creating branch: $e');
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.chatRoomBranchFailed,
      );
    }
  }

  Future<void> _showBranches() async {
    if (_isSending) return;
    FocusScope.of(context).unfocus();
    final room = await BranchTreeScreen.choose(context,
        currentId: widget.chatRoomId, characterId: _character!.id);
    if (!mounted || room == null || room == widget.chatRoomId || _isSending) return;
    await _messageController.flush();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(
      builder: (_) => ChatRoomScreen(chatRoomId: room),
    ));
  }

  Future<void> _regenerateMessage(int messageId) => _generate(regenerate: messageId);

  Widget _buildMessage(ChatMessage message, int index) {
    final isUser = message.role == MessageRole.user;
    final visibleCount = _visibleMessageCount;
    final isLastMessage = index == visibleCount - 1;
    final metadata = message.id != null ? _metadataMap[message.id!] : null;
    final isSummaryThreshold =
        _summaryThresholdIndex != null && index == _summaryThresholdIndex;
    final isSummarized =
        message.id != null && _summarizedMessageIds.contains(message.id!);
    final isSearchMatch =
        _searchController.isSearching && _searchController.isMatchedMessage(index);
    final isCurrentSearchMatch =
        isSearchMatch && _searchController.isCurrentMessage(index);
    final currentOccurrenceInMsg =
        isCurrentSearchMatch ? _searchController.currentOccurrenceIn(index) : -1;

    return ChatMessageBubble(
      message: message,
      index: index,
      isLastMessage: isLastMessage,
      assets: _assets,
      displayContent: _buildDisplayContent(
        message.content,
        index: index,
        emotion: _character?.emotionMode == EmotionMode.classifier
            ? message.emotion
            : null,
      ),
      metadata: metadata,
      character: _character,
      coverImages: _coverImages,
      additionalImagePathMap: _additionalImagePathMap,
      editController: _editController.isEditing(message) ? _editController : null,
      isSummaryThreshold: isSummaryThreshold,
      isSummarized: isSummarized,
      isSearchMatch: isSearchMatch,
      isCurrentSearchMatch: isCurrentSearchMatch,
      currentOccurrenceInMsg: currentOccurrenceInMsg,
      searchQuery: _searchController.inputController.text,
      searchHighlightKey: _searchController.highlightKey,
      onTogglePin: () => _togglePin(message.id!),
      onSummarizeUpTo: () => _summarizeUpTo(message.id!),
      onShowUsage: () => ChatUsageMetadataDialog.show(context, message),
      onCancelEdit: _editController.cancel,
      onSaveEdit: () => _saveEditMessage(message),
      onStartEdit: () {
        if (_showMorePanel) setState(() => _showMorePanel = false);
        _editController.start(message);
      },
      onCreateBranch: () => _createBranch(index),
      onDelete: () => _deleteMessage(message.id!),
      onResendOrRegenerate:
          isUser ? _resendLastUserMessage : () => _regenerateMessage(message.id!),
      onSelectVersion: (index) => _selectMessageVersion(message, index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_chatRoom == null || _character == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(l10n.chatRoomCannotLoad),
        ),
      );
    }

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _messageController.flush();
      },
      child: _roomView(l10n),
    );
  }

  Widget _roomView(AppLocalizations l10n) {
    return Scaffold(
      key: _scaffoldKey,
      resizeToAvoidBottomInset: !_ignoreClosingKeyboard,
      endDrawerEnableOpenDragGesture: false,
      onEndDrawerChanged: (isOpen) {
        if (isOpen && _ignoreClosingKeyboard) {
          setState(() => _ignoreClosingKeyboard = false);
        }
        if (!isOpen) {
          _drawerKey.currentState?.saveCurrentTabData();
        }
      },
      endDrawer: ChatRoomDrawer(
        key: _drawerKey,
        onModulesChanged: () => _loadChatData(showLoading: false),
        chatRoom: _chatRoom!,
        character: _character!,
        selectedPersonaId: _chatRoom!.selectedPersonaId,
        initialTab: _drawerTab,
        onTabChanged: (tab) => _drawerTab = tab,
        onMemoSaved: (memo) {
          if (mounted) setState(() => _chatRoom = _chatRoom?.copyWith(memo: memo));
        },
        onDescriptionSaved: (description) {
          if (mounted) setState(() => _character = _character?.copyWith(description: description));
        },
        chatPrompts: _chatPrompts,
        personas: _personas,
        onModelChanged: _onModelChanged,
        onModelPresetChanged: _onModelPresetChanged,
        onPromptChanged: _onPromptChanged,
        onPersonaChanged: _onPersonaChanged,
        onAutoPinByMessageCountChanged: _onAutoPinMessageCountChanged,
        onPresetChanged: _onPresetChanged,
        onShowImagesChanged: _onShowImagesChanged,
      ),
      appBar: _searchController.isSearching
          ? ChatRoomSearchAppBar(
              controller: _searchController.inputController,
              focusNode: _searchController.focusNode,
              currentIndex: _searchController.currentIndex,
              totalMatches: _searchController.matches.length,
              onClose: _searchController.toggle,
              onChanged: _searchController.search,
              onPrev: () => _searchController.navigate(-1),
              onNext: () => _searchController.navigate(1),
            )
          : CommonAppBar(
              title: _character!.name,
              titleWidget: GestureDetector(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => CharacterViewScreen(characterId: _character!.id!),
                    ),
                  );
                },
                child: Row(
                  children: [
                    ChatRoomCharacterAvatar(coverImages: _coverImages),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        _character!.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                CommonAppBarIconButton(
                  icon: Icons.account_tree_outlined,
                  onPressed: _isSending ? null : _showBranches,
                  tooltip: l10n.branchTree,
                  offsetX: 10.0,
                ),
                CommonAppBarIconButton(
                  icon: Icons.search,
                  onPressed: _searchController.toggle,
                  tooltip: l10n.chatRoomSearchTooltip,
                  offsetX: 20.0,
                ),
              ],
            ),
      body: Stack(
        children: [
          _buildBackgroundWatermark(),
          LayoutBuilder(builder: _buildConversation),
        ],
      ),
    );
  }

  Widget _buildConversation(BuildContext context, BoxConstraints constraints) {
    // A landscape keyboard can leave less than one editable line above the
    // composer. The draft stays in the controller while space is limited.
    final compactEdit = _editController.active && constraints.maxHeight < 160;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              GestureDetector(
                onTap: () {
                  if (_showMorePanel) setState(() => _showMorePanel = false);
                },
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _editController.setViewportHeight(constraints.maxHeight);
                    final visibleCount = _visibleMessageCount;
                    return ScrollablePositionedList.builder(
                      physics: _editController.active
                          ? const ChatEditScrollPhysics()
                          : null,
                      itemScrollController: _itemScrollController,
                      itemPositionsListener: _itemPositionsListener,
                      reverse: true,
                      itemCount: visibleCount + 1,
                      itemBuilder: (context, index) {
                        if (index == visibleCount) {
                          return ChatRoomHeader(
                            character: _character!,
                            selectedPersona: _personas
                                .where((p) =>
                                    p.id == _chatRoom?.selectedPersonaId)
                                .firstOrNull,
                            startScenario: _startScenario,
                            assets: _assets,
                            displayContentBuilder: _buildDisplayContent,
                          );
                        }
                        final messageIndex = visibleCount - 1 - index;
                        return _buildMessage(
                            _messages[messageIndex], messageIndex);
                      },
                    );
                  },
                ),
              ),
              ChatRoomScrollButtons(
                hasNewMessage: _hiddenNewMessageCount > 0,
                showScrollButtons: _showScrollButtons && !_arrowsOverlapEditor,
                onReadNewMessages: _revealReplies,
                onScrollToTop: () {
                  final visibleCount = _visibleMessageCount;
                  _itemScrollController.scrollTo(
                    index: visibleCount,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                },
                onScrollToBottom: () {
                  _itemScrollController.scrollTo(
                    index: 0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                },
              ),
            ],
          ),
        ),
        if (!compactEdit)
          ChatRoomInputBar(
            controller: _messageController,
            focusNode: _messageFocusNode,
            sendingPhase: _currentPhase,
            retryAttempt: generation?.retry ?? 0,
            isMorePanelOpen: _showMorePanel,
            onSend: _sendMessage,
            stopButton: _currentPhase == SendingPhase.summarizing
                ? RequestStop(summaryRoom: widget.chatRoomId)
                : GenerationStop(generation),
            onMoreToggle: _showMoreMenu,
          ),
        if (_showMorePanel)
          ChatRoomMoreMenu(
            characterId: _character!.id!,
            chatRoomId: widget.chatRoomId,
            onClose: () => setState(() => _showMorePanel = false),
          ),
      ],
    );
  }

  Widget _buildBackgroundWatermark() {
    final enabled = context.watch<ChatBackgroundProvider>().enabled;
    if (!enabled || _backgroundImages.isEmpty) {
      return const SizedBox.shrink();
    }
    final image = _backgroundImages.first;
    return Positioned.fill(
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.05,
          child: FutureBuilder<Uint8List?>(
            future: image.resolveImageData(),
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes == null) return const SizedBox.shrink();
              return Image.memory(
                bytes,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              );
            },
          ),
        ),
      ),
    );
  }
}
