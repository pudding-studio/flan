import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../widgets/common/request_controls.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/common/edit_text_entry_sheet.dart';
import '../../database/database_helper.dart';
import '../../database/community_store.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../services/auxiliary_prompt_service.dart';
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
import '../../services/chat_model_resolver.dart';
import '../../models/chat/model_preset.dart';
import '../../widgets/chat/feature_model_selector.dart';
import '../../models/chat/unified_model.dart';
import '../../providers/chat_model_provider.dart';
import '../../providers/community_model_provider.dart';
import '../../providers/localization_provider.dart';
import '../../services/ai_service.dart';
import '../../utils/community_parser.dart';
import '../../utils/date_formatter.dart';
import '../../widgets/common/common_dropdown_button.dart';
import '../../widgets/common/common_setting_row.dart';
import 'widgets/community_post_card.dart';
import 'widgets/write_comment_sheet.dart';
import 'widgets/write_post_sheet.dart';

class CommunityScreen extends StatefulWidget {
  final int characterId;
  final int chatRoomId;

  const CommunityScreen({
    super.key,
    required this.characterId,
    required this.chatRoomId,
  });

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final DatabaseHelper _db = DatabaseHelper.instance;
  final AiService _aiService = AiService();
  int _requestNumber = 0;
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
  bool _isGenerating = false;
  bool _isSubmitting = false;

  // Track newly created items for highlighting
  final Set<int> _newPostIds = {};
  final Set<int> _newCommentIds = {};

  late final _store = CommunityStore(widget.chatRoomId);
  bool get _busy => _isGenerating || _isSubmitting;
  final _drafts = <int,CommunityDraft>{};
  Future<void> _writing = Future.value();

  void _remember(int target, CommunityDraft draft) {
    _requestNumber++;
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
    if (!mounted) return;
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

  /// The post's newest activity: its last comment, or the post itself.
  static DateTime _latestCommentTime(CommunityPost post) {
    DateTime latest = post.time;
    for (final comment in post.comments) {
      if (comment.time.isAfter(latest)) latest = comment.time;
    }
    return latest;
  }

  Future<UnifiedModel> _getModel(AuxiliaryPromptRequest prompt) async {
    final override = prompt.generation.modelId;
    if (override != null) return ChatModelResolver.loadStored(override);
    final communityProvider = context.read<CommunityModelProvider>();
    final chatProvider = context.read<ChatModelSettingsProvider>();
    final l10n = AppLocalizations.of(context);
    await communityProvider.initialized;
    return ChatModelResolver.resolve(
      provider: chatProvider,
      preset: communityProvider.modelPreset,
      customModelId: communityProvider.selectedModelId,
      l10n: l10n,
    );
  }

  Future<AuxiliaryPromptRequest> _communityPrompt(
    AuxiliaryPromptKey key,
    String outputLanguage,
  ) {
    final character = _character;
    final language = character?.communityLanguage;
    final mood = character?.communityMood;
    final user = _persona?.name ?? '';
    return AuxiliaryPromptService.instance.prepare(
      key,
      characterId: widget.characterId,
      variables: {
        'output_language': language?.isNotEmpty == true ? language! : outputLanguage,
        'user': user.isEmpty ? 'User' : user,
        'char': character?.name ?? '',
      },
      suffix: mood?.isNotEmpty == true ? '\n- Community mood: $mood' : '',
    );
  }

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

  Future<void> _regenerate() async {
    if (!mounted || _busy) return;
    final worldview = _buildWorldviewText();
    if (worldview.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).communityNeedDescription)),
      );
      return;
    }

    final outputLanguage = context.read<LocalizationProvider>().effectiveAiLanguageName;
    _newPostIds.clear();
    _newCommentIds.clear();
    setState(() => _isGenerating = true);

    final requestNumber = ++_requestNumber;
    var savedResult = false;
    try {
      // New posts follow the story's clock; the feed lists them first by
      // posting order, whatever times earlier posts carry.
      final storyNow = _worldNow();
      final nowStr = DateFormatter.formatPromptDateTime(storyNow);

      final prompt = await _communityPrompt(AuxiliaryPromptKey.snsGenerate, outputLanguage);

      final latestPostInfo =
          '\nBase time (generate only after this time): $nowStr\n';

      String previousPosts = '';
      if (_posts.isNotEmpty) {
        final recent = _posts.take(10).map((p) {
          final comments = p.comments.map((c) => '  - ${c.author}: ${c.content}').join('\n');
          return '- [${p.author}] ${p.title}: ${p.content}${comments.isNotEmpty ? '\n$comments' : ''}';
        }).join('\n');
        previousPosts = '\n## Previously Published Posts (DO NOT repeat similar topics or content)\n$recent\n';
      }

      final userMessage =
          'Current time: $nowStr\n$latestPostInfo\n'
          '$previousPosts\n'
          'Based on the worldview and chat summary below, generate community posts.\n\n'
          '$worldview';

      final response = await _aiService.sendMessage(
        systemPrompt: prompt.systemPrompt,
        contents: prompt.withUser(userMessage),
        model: await _getModel(prompt),
        promptParameters: prompt.generation.parameters(),
        characterId: widget.characterId,
        chatRoomId: widget.chatRoomId,
        logType: 'community',
      );

      final parsed = CommunityParser.parse(
        response.text,
        chatRoomId: widget.chatRoomId,
        fallbackStart: storyNow,
      )..sort((a, b) => a.time.compareTo(b.time));
      // Times are the AI's call. Within one batch, a later time counts as
      // posted later so the feed shows the batch newest first.
      final postedAt = DateTime.now();
      if (!mounted) return;
      if (parsed.isEmpty || parsed.any((p)=>p.content.trim().isEmpty)) {
        throw FormatException(AppLocalizations.of(context).nextInvalidGeneration);
      }
      final saved = await _store.publish(posts:[
        for (final (index, post) in parsed.indexed)
          post.copyWith(createdAt:postedAt.add(Duration(milliseconds:index))),
      ]);
      savedResult = true;
      _newPostIds.addAll(saved.posts);
      _newCommentIds.addAll(saved.comments);

      await _load(showLoading: false);
    } catch (e) {
      if (!mounted) return;
      showRequestError(context, e,
          AppLocalizations.of(context).communityGenerateFailed(e.toString()),
          retry: savedResult ? null : () {
            if (requestNumber == _requestNumber) _regenerate();
          });
    } finally {
      if (mounted) setState(() => _isGenerating = false);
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
    _newPostIds.clear();
    _newCommentIds.clear();
    setState(() => _isSubmitting = true);
    final anonymous = AppLocalizations.of(context).communityAnonymous;
    final requestNumber = ++_requestNumber;
    var savedResult = false;
    try {
      // Story time, like the AI posts; the feed shows it first because it
      // is the latest one posted.
      final postTime = _worldNow();
      final result = await _generatePostReplies(
        author: author,
        title: title,
        content: content,
        postTime: postTime,
      );
      final replies = result.replies;

      final post = CommunityPost(
        chatRoomId: widget.chatRoomId,
        author: author.isNotEmpty ? author : result.chosenAuthor ?? anonymous,
        title: title,
        time: postTime,
        content: content,
      );
      await _writing;
      if (!mounted) return;
      final saved = await _store.publish(
        posts:[post.copyWith(comments:replies)],submitted:true);
      savedResult = true;
      _newPostIds.addAll(saved.posts);
      _newCommentIds.addAll(saved.comments);
      _drafts.remove(0);
      await _load(showLoading: false);
    } catch (e) {
      if (!mounted) return;
      showRequestError(context, e,
          AppLocalizations.of(context).communityRegisterFailed(e.toString()),
          retry: savedResult ? null : () {
            if (requestNumber == _requestNumber) _submitPost(author: author, title: title, content: content);
          });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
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
    _newPostIds.clear();
    _newCommentIds.clear();
    setState(() => _isSubmitting = true);
    final anonymous = AppLocalizations.of(context).communityAnonymous;
    final requestNumber = ++_requestNumber;
    var savedResult = false;
    try {
      // Add user comment to post context for AI without saving to DB yet
      final now =
          CommunityParser.nextTime(_worldNow(), _latestCommentTime(post));
      final postWithUserComment = CommunityPost(
        id: post.id,
        chatRoomId: post.chatRoomId,
        author: post.author,
        title: post.title,
        time: post.time,
        content: post.content,
        createdAt: post.createdAt,
        comments: [
          ...post.comments,
          CommunityComment(postId: post.id!, author: author, time: now, content: content),
        ],
      );

      final result = await _generateCommentReplies(
        post: postWithUserComment,
        nameLastCommenter: author.isEmpty,
      );
      final aiReplies = result.replies;

      // AI succeeded — now save user comment + AI replies to DB
      final userComment = CommunityComment(
        postId: post.id!,
        author: author.isNotEmpty ? author : result.chosenAuthor ?? anonymous,
        time: now,
        content: content,
      );
      await _writing;
      if (!mounted) return;
      final saved = await _store.publish(
        replyTo:post.id!, comments:[userComment,...aiReplies],submitted:true);
      savedResult = true;
      _newCommentIds.addAll(saved.comments);
      _drafts.remove(post.id!);
      await _load(showLoading: false);
    } catch (e) {
      if (!mounted) return;
      showRequestError(context, e,
          AppLocalizations.of(context).communityRegisterFailed(e.toString()),
          retry: savedResult ? null : () {
            if (requestNumber == _requestNumber) _submitComment(post: post, author: author, content: content);
          });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Asks the AI to name the user, in the reply it is already writing, when
  /// they left the nickname blank.
  static const String _chooseNicknameInstruction =
      "Before the comments, output one line [Author]Name:'nickname' with a "
      'nickname for that writer that fits this community.';

  /// AI replies to the user's post, plus the nickname the AI picked when
  /// [author] is empty.
  Future<({List<CommunityComment> replies, String? chosenAuthor})>
      _generatePostReplies({
    required String author,
    required String title,
    required String content,
    required DateTime postTime,
  }) async {
    final outputLanguage = context.read<LocalizationProvider>().effectiveAiLanguageName;
    final prompt = await _communityPrompt(AuxiliaryPromptKey.snsPostReplies, outputLanguage);
    final nowStr = DateFormatter.formatPromptDateTime(postTime);
    final worldview = _buildWorldviewText();

    final userMessage =
        'Current time: $nowStr\nBase time (generate only after this time): $nowStr\n\n'
        '${worldview.isNotEmpty ? '## Worldview\n$worldview\n\n' : ''}'
        '## Post\n'
        '${author.isNotEmpty ? 'Author: $author' : 'Author: (not set) $_chooseNicknameInstruction'}\n'
        'Title: $title\nContent: $content';

    final response = await _aiService.sendMessage(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: widget.characterId,
      chatRoomId: widget.chatRoomId,
      logType: 'sns_post_replies',
    );

    return (
      replies: CommunityParser.parseComments(
        response.text,
        postId: 0,
        fallbackStart: postTime,
      ),
      chosenAuthor:
          author.isEmpty ? CommunityParser.parseChosenAuthor(response.text) : null,
    );
  }

  /// AI replies to the user's comment (the last one on [post]), plus the
  /// nickname the AI picked for it when [nameLastCommenter] is set.
  Future<({List<CommunityComment> replies, String? chosenAuthor})>
      _generateCommentReplies({
    required CommunityPost post,
    required bool nameLastCommenter,
  }) async {
    final outputLanguage = context.read<LocalizationProvider>().effectiveAiLanguageName;
    final prompt = await _communityPrompt(AuxiliaryPromptKey.snsCommentReplies, outputLanguage);
    final latestComment = _latestCommentTime(post);
    final nowStr = DateFormatter.formatPromptDateTime(latestComment);
    final worldview = _buildWorldviewText();

    final existingComments = post.comments.map((c) {
      final author = c.author.isNotEmpty ? c.author : '(nickname not set)';
      return '  - $author (${DateFormatter.formatDateTime(c.time)}): ${c.content}';
    }).join('\n');
    final nicknameNote = nameLastCommenter
        ? '\n\nThe last comment has no nickname. $_chooseNicknameInstruction'
        : '';

    final userMessage =
        'Current time: $nowStr\nBase time (generate only after this time): $nowStr\n\n'
        '${worldview.isNotEmpty ? '## Worldview\n$worldview\n\n' : ''}'
        '## Post\nAuthor: ${post.author}\nTitle: ${post.title}\nContent: ${post.content}\n\n'
        '## Existing Comments\n$existingComments$nicknameNote';

    final response = await _aiService.sendMessage(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: widget.characterId,
      chatRoomId: widget.chatRoomId,
      logType: 'sns_comment_replies',
    );

    return (
      replies: CommunityParser.parseComments(
        response.text,
        postId: post.id!,
        fallbackStart: latestComment,
      ),
      chosenAuthor: nameLastCommenter
          ? CommunityParser.parseChosenAuthor(response.text)
          : null,
    );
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
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.communityCommentDeleteTitle),
        content: Text(l10n.communityCommentDeleteContent),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (confirmed != true) return;
    await _db.deleteCommunityComment(comment.id!);
    await _load(showLoading: false);
  }

  Future<void> _deletePost(CommunityPost post) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.communityPostDeleteTitle),
        content: Text(l10n.communityPostDeleteContent),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (confirmed != true) return;
    await _db.deleteCommunityPost(post.id!);
    await _load(showLoading: false);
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
          RequestStop(owner: _aiService),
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
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: _posts.length,
                              itemBuilder: (context, i) {
                                final post = _posts[i];
                                return CommunityPostCard(
                                  post: post,
                                  isNew: post.id != null && _newPostIds.contains(post.id),
                                  newCommentIds: _newCommentIds,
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
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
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
