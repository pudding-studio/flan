import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../widgets/common/trash_actions.dart';
import '../../widgets/common/target_list.dart';
import '../../mixins/generation_screen.dart';
import '../../services/generation_tasks.dart';
import '../auxiliary_generation_runner.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/common/edit_text_entry_sheet.dart';
import '../../database/database_helper.dart';
import '../../database/community_store.dart';
import '../../models/character/character.dart';
import '../../models/character/persona.dart';
import '../../models/character/start_scenario.dart';
import '../../models/chat/agent_entry.dart';
import '../../models/chat/chat_message.dart';
import '../../models/chat/chat_message_metadata.dart';
import '../../models/chat/chat_room.dart';
import '../../models/chat/chat_summary.dart';
import '../../models/community/community_post.dart';
import '../../models/news/news_article.dart';
import '../../models/community/community_comment.dart';
import '../../models/chat/model_preset.dart';
import '../../widgets/chat/feature_model_selector.dart';
import '../../providers/chat_model_provider.dart';
import '../../providers/community_model_provider.dart';
import '../../utils/date_formatter.dart';
import '../../widgets/common/common_dropdown_button.dart';
import '../../widgets/common/common_setting_row.dart';
import 'widgets/community_post_card.dart';
import 'widgets/community_prompt_picker.dart';
import 'widgets/write_comment_sheet.dart';
import 'widgets/write_post_sheet.dart';

class CommunityScreen extends StatefulWidget {
  final int? initialPostId;
  final int? initialCommentId;
  final int characterId;
  final int chatRoomId;

  const CommunityScreen({
    super.key,
    this.initialPostId,
    this.initialCommentId,
    required this.characterId,
    required this.chatRoomId,
  });

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> with GenerationScreen<CommunityScreen> {
  final DatabaseHelper _db = DatabaseHelper.instance;
  @override
  GenerationKey get generationKey => (widget.chatRoomId, GenerationArea.community);
  final _commentKey = GlobalKey();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Character? _character;
  ChatRoom? _chatRoom;
  StartScenario? _selectedScenario;
  Persona? _persona;
  List<ChatSummary> _chatSummaries = [];
  List<ChatMessage> _recentMessages = [];
  List<AgentEntry> _agentEntries = [];
  List<NewsArticle> _newsArticles = [];
  List<CommunityPost> _posts = [];
  ChatMessageMetadata? _latestMetadata;
  bool _isLoading = true;
  bool get _isGenerating => generation?.type == 'community';
  bool get _isSubmitting => generation != null && !_isGenerating;
  int _loadVersion = 0;

  // Track newly created items for highlighting
  final Set<int> _newPostIds = {};
  final Set<int> _newCommentIds = {};

  late final _store = CommunityStore(widget.chatRoomId);
  bool get _busy => _isGenerating || _isSubmitting;
  final _drafts = <int,CommunityDraft>{};
  Future<void> _writing = Future.value();

  void _remember(int target, CommunityDraft draft) {
    discardGeneration();
    _drafts[target] = draft;
    _writing = _writing.then((_) async {
      if (_drafts[target] != draft) return;
      try {
        await _store.saveDraft(target,draft);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context).snsDraftFailed)),
          );
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    final version = ++_loadVersion;
    if (showLoading) {
      setState(() => _isLoading = true);
      _drafts.addAll(await _store.drafts());
      if (!mounted) return;
    }
    final results = await Future.wait([
      _db.readCharacter(widget.characterId),
      _db.readChatRoom(widget.chatRoomId),
      _db.getChatSummaries(widget.chatRoomId),
      _db.readRecentAssistantMessages(widget.chatRoomId, 3),
      _db.readCommunityPosts(widget.chatRoomId),
      _db.getAgentEntries(widget.chatRoomId),
      _db.readNewsArticles(widget.chatRoomId),
      _db.readLatestChatMessageMetadata(widget.chatRoomId),
    ]);
    if (!mounted) return;
    final chatRoom = results[1] as ChatRoom?;
    StartScenario? scenario;
    if (chatRoom?.selectedStartScenarioId != null) {
      scenario = await _db.readStartScenario(chatRoom!.selectedStartScenarioId!);
    }
    Persona? persona;
    if (chatRoom?.selectedPersonaId != null) {
      persona = await _db.readPersona(chatRoom!.selectedPersonaId!);
    }
    if (!mounted || _loadVersion != version) return;
    setState(() {
      _character = results[0] as Character?;
      _chatRoom = chatRoom;
      _selectedScenario = scenario;
      _persona = persona;
      final allSummaries = results[2] as List<ChatSummary>;
      _chatSummaries = allSummaries.length > 5 ? allSummaries.sublist(allSummaries.length - 5) : allSummaries;
      _recentMessages = results[3] as List<ChatMessage>;
      _posts = results[4] as List<CommunityPost>;
      _agentEntries = results[5] as List<AgentEntry>;
      _newsArticles = results[6] as List<NewsArticle>;
      _latestMetadata = results[7] as ChatMessageMetadata?;
      _isLoading = false;
    });
    if (showLoading && widget.initialCommentId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _commentKey.currentContext;
        if (mounted && target != null) Scrollable.ensureVisible(target, alignment: 0.4);
      });
    }
    if (showLoading) showGenerationFailure();
  }

  /// The story's current time: the latest chat date tag, else the world's
  /// start date, else the real clock.
  DateTime _worldNow() =>
      DateFormatter.parseMetadataDateTime(
        _latestMetadata?.date,
        _latestMetadata?.time,
      ) ??
      _character?.worldStartDate ??
      DateTime.now();

  String _buildWorldviewText() {
    final parts = <String>[];

    if (_character?.description?.isNotEmpty == true) {
      parts.add('## Worldview Description\n${_character!.description}');
    }

    if (_selectedScenario?.startSetting?.isNotEmpty == true) {
      parts.add('## Scenario: ${_selectedScenario!.name}\n${_selectedScenario!.startSetting}');
    }

    if (_chatRoom?.summary.isNotEmpty == true) {
      parts.add('## Chat Summary\n${_chatRoom!.summary}');
    }

    if (_chatSummaries.isNotEmpty) {
      final summaryText = _chatSummaries.map((s) => s.summaryContent).join('\n\n');
      parts.add('## Detailed Summaries\n$summaryText');
    }

    if (_agentEntries.isNotEmpty) {
      final entryText = _agentEntries.map((e) => '### ${e.entryType.displayName}: ${e.name}\n${e.toReadableText()}').join('\n\n');
      parts.add('## Agent Entries\n$entryText');
    }

    if (_recentMessages.isNotEmpty) {
      final recentText = _recentMessages.map((m) => m.content).join('\n\n---\n\n');
      parts.add('## Recent Chat Messages (ONLY reference events that occurred in PUBLIC spaces — streets, parks, shops, public buildings, etc. Do NOT reference private or intimate moments.)\n$recentText');
    }

    if (_newsArticles.isNotEmpty) {
      final newsText = _newsArticles.take(10).map((a) => '### [${a.topic}] ${a.title}\n${a.content}').join('\n\n');
      parts.add('## Recent News\n$newsText');
    }

    return parts.join('\n\n');
  }

  AuxiliaryGenerationRunner _capture() => AuxiliaryGenerationRunner(
    context, widget.characterId, _buildWorldviewText(),
    character: _character, personaName: _persona?.name,
  );

  Future<void> _regenerate() async {
    if (!mounted || _busy || _isLoading) return;
    final run = _capture();
    if (run.worldview.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).communityNeedDescription)),
      );
      return;
    }
    final posts = List<CommunityPost>.of(_posts);
    final now = _worldNow();
    await runGeneration('community', (task) => run.feed(task, now, posts));
  }

  @override
  Future<void> generationSaved(GenerationTask task) async {
    _newPostIds..clear()..addAll(task.postIds);
    _newCommentIds..clear()..addAll(task.commentIds);
    if (task.targetId != null) _drafts.remove(task.targetId);
    await _load(showLoading: false);
  }

  @override
  String generationError(GenerationTask task, Object error, AppLocalizations l) =>
      task.targetId == null ? l.communityGenerateFailed(error.toString())
          : l.communityRegisterFailed(error.toString());

  @override
  Future<void> retryGeneration(GenerationTask task) async {
    final id = task.targetId;
    if (id == null) return _regenerate();
    final draft = _drafts[id];
    if (draft == null) return;
    if (id == 0) {
      await _submitPost(author: draft.author, title: draft.title, content: draft.content);
    } else {
      final post = _posts.where((p) => p.id == id).firstOrNull;
      if (post != null) {
        await _submitComment(post: post, author: draft.author, content: draft.content);
      }
    }
  }

  void _showWritePost() {
    if (!mounted || _busy) return;
    showModalBottomSheet<({String author, String title, String content})>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => WritePostSheet(
        initialAuthor: _drafts[0]?.author ?? '',
        initialTitle: _drafts[0]?.title ?? '',
        initialContent: _drafts[0]?.content ?? '',
        onDraft:(a,t,c)=>_remember(0,CommunityDraft(a,t,c)),
      ),
    ).then((result) {
      if (mounted && result != null) {
        _submitPost(author: result.author, title: result.title, content: result.content);
      }
    });
  }

  Future<void> _submitPost({required String author, required String title, required String content}) async {
    if (!mounted || _busy) return;
    final run = _capture();
    final now = _worldNow();
    final writing = _writing;
    await runGeneration('sns_post_replies', (task) => run.submitPost(
      task, writing, now, author: author, title: title, content: content,
    ), targetId: 0);
  }

  void _showWriteComment(CommunityPost post) {
    if (!mounted || _busy) return;
    final postId = post.id!;
    showModalBottomSheet<({String author, String content})>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => WriteCommentSheet(
        postTitle: post.title,
        initialAuthor: _drafts[postId]?.author ?? '',
        initialContent: _drafts[postId]?.content ?? '',
        onDraft:(a,c)=>_remember(postId,CommunityDraft(a,'',c)),
      ),
    ).then((result) {
      if (mounted && result != null) {
        _submitComment(post: post, author: result.author, content: result.content);
      }
    });
  }

  Future<void> _submitComment({required CommunityPost post, required String author, required String content}) async {
    if (!mounted || _busy) return;
    final run = _capture();
    final now = _worldNow();
    final writing = _writing;
    await runGeneration('sns_comment_replies', (task) => run.submitComment(
      task, writing, now, post: post, author: author, content: content,
    ), targetId: post.id);
  }

  Future<void> _editPost(CommunityPost post) async {
    final edited = await EditTextEntrySheet.show(
      context,
      heading: AppLocalizations.of(context).communityEditPost,
      author: post.author,
      title: post.title,
      content: post.content,
    );
    if (edited == null) return;
    await _db.updateCommunityPostText(
      post.id!,
      author: edited.author!,
      title: edited.title!,
      content: edited.content,
    );
    await _load(showLoading: false);
  }

  Future<void> _editComment(CommunityComment comment) async {
    final edited = await EditTextEntrySheet.show(
      context,
      heading: AppLocalizations.of(context).communityEditComment,
      author: comment.author,
      content: comment.content,
    );
    if (edited == null) return;
    await _db.updateCommunityCommentText(
      comment.id!,
      author: edited.author!,
      content: edited.content,
    );
    await _load(showLoading: false);
  }

  Future<void> _deleteComment(CommunityComment comment) async {
    final moved = await moveToTrash(context, TrashKind.comment, [comment.id!], name: comment.author);
    if (mounted && moved) await _load(showLoading: false);
  }

  Future<void> _deletePost(CommunityPost post) async {
    final moved = await moveToTrash(context, TrashKind.post, [post.id!], name: post.title);
    if (mounted && moved) await _load(showLoading: false);
  }

  Future<void> _toggleFavorite(CommunityPost post) async {
    final newValue = !post.isFavorited;
    await _db.togglePostFavorite(post.id!, newValue);
    await _load(showLoading: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final secondary = Theme.of(context).colorScheme.secondary;
    final onSecondary = Theme.of(context).colorScheme.onSecondary;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: secondary,
        foregroundColor: onSecondary,
        iconTheme: IconThemeData(color: onSecondary),
        title: Text(
          _character?.communityName?.isNotEmpty == true
              ? _character!.communityName!
              : l10n.communityDefaultName,
          style: TextStyle(color: onSecondary),
        ),
        actions: [
          GenerationStop(generation),
          Transform.translate(
              offset: const Offset(6, 0),
              child: _isSubmitting
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onSecondary,
                        ),
                      ),
                    )
                  : OutlinedButton(
                onPressed: _busy || _isLoading ? null : _showWritePost,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: _isGenerating ? onSecondary.withValues(alpha: 0.4) : onSecondary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  l10n.communityWritePost,
                  style: TextStyle(
                    color: _isGenerating ? onSecondary.withValues(alpha: 0.4) : onSecondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows)
            IconButton(
              icon: Icon(Icons.refresh, color: onSecondary),
              tooltip: l10n.communityRefreshTooltip,
              onPressed: _busy || _isLoading ? null : _regenerate,
            ),
          IconButton(
            icon: Icon(Icons.menu, color: onSecondary),
            tooltip: l10n.communitySettingsTooltip,
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
          ),
        ],
      ),
      endDrawer: _buildModelDrawer(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_isGenerating)
                  const LinearProgressIndicator(),
                Expanded(
                  child: _webScrollWrapper(
                    RefreshIndicator(
                      onRefresh: _regenerate,
                      child: _posts.isEmpty
                          ? _buildEmptyState()
                          : TargetList(
                              initialIndex: widget.initialPostId == null ? -1 :
                                  _posts.indexWhere((item) => item.id == widget.initialPostId),
                              itemCount: _posts.length,
                              itemBuilder: (context, i) {
                                final post = _posts[i];
                                return CommunityPostCard(
                                  post: post,
                                  focusedCommentId: widget.initialCommentId,
                                  focusedCommentKey: _commentKey,
                                  isNew: post.id != null && (_newPostIds.contains(post.id) || post.id == widget.initialPostId),
                                  newCommentIds: widget.initialCommentId == null
                                      ? _newCommentIds
                                      : {..._newCommentIds, widget.initialCommentId!},
                                  onToggleFavorite: () => _toggleFavorite(post),
                                  onEdit: () => _editPost(post),
                                  onDelete: () => _deletePost(post),
                                  onWriteComment: () => _showWriteComment(post),
                                  onEditComment: _editComment,
                                  onDeleteComment: _deleteComment,
                                );
                              },
                            ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }


  /// On web, wraps the scrollable in a ScrollConfiguration that treats mouse
  /// pointers as drag devices, so desktop users can trigger the pull-to-refresh
  /// gesture by click-dragging. On native platforms this is a no-op passthrough
  /// to keep the existing touch UX untouched.
  Widget _webScrollWrapper(Widget child) {
    if (!kIsWeb) return child;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        },
      ),
      child: child,
    );
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.3),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined,
                  size: 64, color: Theme.of(context).colorScheme.outlineVariant),
              const SizedBox(height: 16),
              Text(l10n.communityNoPostsTitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      )),
              const SizedBox(height: 8),
              Text(l10n.communityNoPostsSubtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModelDrawer() {
    final l10n = AppLocalizations.of(context);
    return Drawer(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Consumer<CommunityModelProvider>(
            builder: (context, provider, _) {
              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  Text(
                    l10n.communityUsedModelSection,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: 16),
                  CommonSettingRow(
                    label: l10n.communityModelPreset,
                    child: CommonDropdownButton<ModelPreset>(
                      value: provider.modelPreset,
                      items: ModelPreset.values,
                      onChanged: (p) { if (p != null) provider.setModelPreset(p); },
                      labelBuilder: (p) => switch (p) {
                        ModelPreset.primary => l10n.modelPresetPrimary,
                        ModelPreset.secondary => l10n.modelPresetSecondary,
                        ModelPreset.custom => l10n.modelPresetCustom,
                      },
                      size: CommonDropdownButtonSize.xsmall,
                    ),
                  ),
                  if (provider.modelPreset != ModelPreset.custom) ...[
                    const SizedBox(height: 4),
                    Consumer<ChatModelSettingsProvider>(
                      builder: (context, chatProvider, _) => Text(
                        provider.modelPreset == ModelPreset.primary
                            ? chatProvider.primaryModelLabel
                            : chatProvider.subModelLabel,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 14,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
                            ),
                      ),
                    ),
                  ],
                  if (provider.modelPreset == ModelPreset.custom) ...[
                    const SizedBox(height: 8),
                    FeatureModelSelector(
                      modelId: provider.selectedModelId,
                      providerLabel: l10n.communityProvider,
                      modelLabel: l10n.communityChatModel,
                      onChanged: provider.setModel,
                    ),
                  ],
                const Divider(height: 32),
                CommunityPromptPicker(characterId: widget.characterId),
                if (_character != null) ...[
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 16),
                  Text(
                    l10n.communitySettingsSection,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: 16),
                  CommonSettingRow(
                    label: l10n.communityNameLabel,
                    child: Text(
                      _character!.communityName?.isNotEmpty == true
                          ? _character!.communityName!
                          : l10n.communityDefaultName,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  if (_character!.communityMood?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    CommonSettingRow(
                      label: l10n.communityToneLabel,
                      child: Text(
                        _character!.communityMood!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                  if (_character!.communityLanguage?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    CommonSettingRow(
                      label: l10n.communityLanguageLabel,
                      child: Text(
                        _character!.communityLanguage!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

}
