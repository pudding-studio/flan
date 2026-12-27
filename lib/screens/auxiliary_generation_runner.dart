import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../database/community_store.dart';
import '../database/database_helper.dart';
import '../l10n/app_localizations.dart';
import '../models/character/character.dart';
import '../models/chat/agent_entry.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/unified_model.dart';
import '../models/community/community_comment.dart';
import '../models/community/community_post.dart';
import '../models/diary/diary_entry.dart';
import '../models/news/news_article.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../providers/chat_model_provider.dart';
import '../providers/community_model_provider.dart';
import '../providers/diary_model_provider.dart';
import '../providers/localization_provider.dart';
import '../services/auxiliary_prompt_service.dart';
import '../services/chat_model_resolver.dart';
import '../services/generation_tasks.dart';
import '../utils/community_parser.dart';
import '../utils/date_formatter.dart';
import '../utils/diary_parser.dart';
import '../utils/metadata_parser.dart';
import '../utils/news_parser.dart';

/// Capture the room and app providers synchronously. No async step needs a route.
class AuxiliaryGenerationRunner {
  AuxiliaryGenerationRunner(
    BuildContext context,
    this.characterId,
    this.worldview, {
    this.character,
    this.personaName,
    bool diary = false,
  }) : outputLanguage =
           context.read<LocalizationProvider>().effectiveAiLanguageName,
       l10n = AppLocalizations.of(context),
       _chat = context.read<ChatModelSettingsProvider>(),
       _community = diary ? null : context.read<CommunityModelProvider>(),
       _diary = diary ? context.read<DiaryModelProvider>() : null;

  final int characterId;
  final Character? character;
  final String? personaName;
  final String worldview, outputLanguage;
  final AppLocalizations l10n;
  final ChatModelSettingsProvider _chat;
  final CommunityModelProvider? _community;
  final DiaryModelProvider? _diary;
  final _db = DatabaseHelper.instance;

  Future<UnifiedModel> _getModel(AuxiliaryPromptRequest prompt) async {
    final override = prompt.generation.modelId;
    if (override != null) return ChatModelResolver.loadStored(override);
    await (_diary?.initialized ?? _community!.initialized);
    return ChatModelResolver.resolve(
      provider: _chat,
      preset: _diary?.modelPreset ?? _community!.modelPreset,
      customModelId: _diary?.selectedModelId ?? _community!.selectedModelId,
      l10n: l10n,
    );
  }

  /// The post's newest activity: its last comment, or the post itself.
  static DateTime _latestCommentTime(CommunityPost post) {
    DateTime latest = post.time;
    for (final comment in post.comments) {
      if (comment.time.isAfter(latest)) latest = comment.time;
    }
    return latest;
  }

  Future<AuxiliaryPromptRequest> _communityPrompt(
    AuxiliaryPromptKey key,
    String outputLanguage,
  ) {
    final language = character?.communityLanguage;
    final mood = character?.communityMood;
    final user = personaName ?? '';
    return AuxiliaryPromptService.instance.prepare(
      key,
      characterId: characterId,
      variables: {
        'output_language':
            language?.isNotEmpty == true ? language! : outputLanguage,
        'user': user.isEmpty ? 'User' : user,
        'char': character?.name ?? '',
      },
      suffix: mood?.isNotEmpty == true ? '\n- Community mood: $mood' : '',
    );
  }

  Future<void> feed(
    GenerationTask task,
    DateTime storyNow,
    List<CommunityPost> posts,
  ) async {
    final nowStr = DateFormatter.formatPromptDateTime(storyNow);

    final prompt = await _communityPrompt(
      AuxiliaryPromptKey.snsGenerate,
      outputLanguage,
    );

    final latestPostInfo =
        '\nBase time (generate only after this time): $nowStr\n';

    String previousPosts = '';
    if (posts.isNotEmpty) {
      final recent = posts
          .take(10)
          .map((p) {
            final comments = p.comments
                .map((c) => '  - ${c.author}: ${c.content}')
                .join('\n');
            return '- [${p.author}] ${p.title}: ${p.content}${comments.isNotEmpty ? '\n$comments' : ''}';
          })
          .join('\n');
      previousPosts =
          '\n## Previously Published Posts (DO NOT repeat similar topics or content)\n$recent\n';
    }

    final userMessage =
        'Current time: $nowStr\n$latestPostInfo\n'
        '$previousPosts\n'
        'Based on the worldview and chat summary below, generate community posts.\n\n'
        '$worldview';

    final response = await task.send(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: characterId,
      logType: 'community',
    );

    final parsed = CommunityParser.parse(
      response.text,
      chatRoomId: task.room,
      fallbackStart: storyNow,
    )..sort((a, b) => a.time.compareTo(b.time));
    // Times are the AI's call. Within one batch, a later time counts as
    // posted later so the feed shows the batch newest first.
    final postedAt = DateTime.now();
    if (parsed.isEmpty || parsed.any((p) => p.content.trim().isEmpty)) {
      throw FormatException(l10n.nextInvalidGeneration);
    }
    task.saving();
    final saved = await CommunityStore(task.room).publish(
      posts: [
        for (final (index, post) in parsed.indexed)
          post.copyWith(createdAt: postedAt.add(Duration(milliseconds: index))),
      ],
    );
    task.postIds.addAll(saved.posts);
    task.commentIds.addAll(saved.comments);
  }

  Future<void> submitPost(
    GenerationTask task,
    Future<void> writing,
    DateTime storyNow, {
    required String author,
    required String title,
    required String content,
  }) async {
    final anonymous = l10n.communityAnonymous;
    // Story time, like the AI posts; the feed shows it first because it
    // is the latest one posted.
    final postTime = storyNow;
    final result = await _generatePostReplies(
      task,
      author: author,
      title: title,
      content: content,
      postTime: postTime,
    );
    final replies = result.replies;

    final post = CommunityPost(
      chatRoomId: task.room,
      author: author.isNotEmpty ? author : result.chosenAuthor ?? anonymous,
      title: title,
      time: postTime,
      content: content,
    );
    await writing;
    task.saving();
    final saved = await CommunityStore(
      task.room,
    ).publish(posts: [post.copyWith(comments: replies)], submitted: true);
    task.postIds.addAll(saved.posts);
    task.commentIds.addAll(saved.comments);
  }

  Future<void> submitComment(
    GenerationTask task,
    Future<void> writing,
    DateTime storyNow, {
    required CommunityPost post,
    required String author,
    required String content,
  }) async {
    final anonymous = l10n.communityAnonymous;
    // Add user comment to post context for AI without saving to DB yet
    final now = CommunityParser.nextTime(storyNow, _latestCommentTime(post));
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
        CommunityComment(
          postId: post.id!,
          author: author,
          time: now,
          content: content,
        ),
      ],
    );

    final result = await _generateCommentReplies(
      task,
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
    await writing;
    task.saving();
    final saved = await CommunityStore(task.room).publish(
      replyTo: post.id!,
      comments: [userComment, ...aiReplies],
      submitted: true,
    );
    task.postIds.addAll(saved.posts);
    task.commentIds.addAll(saved.comments);
  }

  /// Asks the AI to name the user, in the reply it is already writing, when
  /// they left the nickname blank.
  static const String _chooseNicknameInstruction =
      "Before the comments, output one line [Author]Name:'nickname' with a "
      'nickname for that writer that fits this community.';

  /// AI replies to the user's post, plus the nickname the AI picked when
  /// [author] is empty.
  Future<({List<CommunityComment> replies, String? chosenAuthor})>
  _generatePostReplies(
    GenerationTask task, {
    required String author,
    required String title,
    required String content,
    required DateTime postTime,
  }) async {
    final prompt = await _communityPrompt(
      AuxiliaryPromptKey.snsPostReplies,
      outputLanguage,
    );
    final nowStr = DateFormatter.formatPromptDateTime(postTime);

    final userMessage =
        'Current time: $nowStr\nBase time (generate only after this time): $nowStr\n\n'
        '${worldview.isNotEmpty ? '## Worldview\n$worldview\n\n' : ''}'
        '## Post\n'
        '${author.isNotEmpty ? 'Author: $author' : 'Author: (not set) $_chooseNicknameInstruction'}\n'
        'Title: $title\nContent: $content';

    final response = await task.send(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: characterId,
      logType: 'sns_post_replies',
    );

    return (
      replies: CommunityParser.parseComments(
        response.text,
        postId: 0,
        fallbackStart: postTime,
      ),
      chosenAuthor:
          author.isEmpty
              ? CommunityParser.parseChosenAuthor(response.text)
              : null,
    );
  }

  /// AI replies to the user's comment (the last one on [post]), plus the
  /// nickname the AI picked for it when [nameLastCommenter] is set.
  Future<({List<CommunityComment> replies, String? chosenAuthor})>
  _generateCommentReplies(
    GenerationTask task, {
    required CommunityPost post,
    required bool nameLastCommenter,
  }) async {
    final prompt = await _communityPrompt(
      AuxiliaryPromptKey.snsCommentReplies,
      outputLanguage,
    );
    final latestComment = _latestCommentTime(post);
    final nowStr = DateFormatter.formatPromptDateTime(latestComment);

    final existingComments = post.comments
        .map((c) {
          final author = c.author.isNotEmpty ? c.author : '(nickname not set)';
          return '  - $author (${DateFormatter.formatDateTime(c.time)}): ${c.content}';
        })
        .join('\n');
    final nicknameNote =
        nameLastCommenter
            ? '\n\nThe last comment has no nickname. $_chooseNicknameInstruction'
            : '';

    final userMessage =
        'Current time: $nowStr\nBase time (generate only after this time): $nowStr\n\n'
        '${worldview.isNotEmpty ? '## Worldview\n$worldview\n\n' : ''}'
        '## Post\nAuthor: ${post.author}\nTitle: ${post.title}\nContent: ${post.content}\n\n'
        '## Existing Comments\n$existingComments$nicknameNote';

    final response = await task.send(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: characterId,
      logType: 'sns_comment_replies',
    );

    return (
      replies: CommunityParser.parseComments(
        response.text,
        postId: post.id!,
        fallbackStart: latestComment,
      ),
      chosenAuthor:
          nameLastCommenter
              ? CommunityParser.parseChosenAuthor(response.text)
              : null,
    );
  }

  static const _allTopics = [
    'politics',
    'society',
    'entertainment',
    'economy',
    'culture',
  ];
  static const _allTones = ['positive', 'negative', 'neutral'];

  void _stage(GenerationTask task, String text, {int? eventId}) {
    final articles = NewsParser.parse(
      text,
      chatRoomId: task.room,
      agentEntryId: eventId,
    );
    if (articles.isEmpty || articles.any((e) => e.content.trim().isEmpty)) {
      throw FormatException(l10n.nextInvalidGeneration);
    }
    task.articles[eventId ?? 0] = articles;
  }

  Future<void> news(
    GenerationTask task,
    DateTime worldNow,
    List<NewsArticle> articles,
  ) async {
    final nowStr = DateFormatter.formatPromptDateTime(worldNow);

    // Step 1: Generate general articles for 2 random topics
    final topics = List<String>.from(_allTopics)..shuffle();
    final selectedTopics = topics.take(2).toList();

    String latestArticleInfo = '';
    if (articles.isNotEmpty) {
      final latestStr = DateFormatter.formatPromptDateTime(articles.first.time);
      latestArticleInfo =
          '\nBase time (generate only after this time): $latestStr\n';
    }

    String previousNews = '';
    if (articles.isNotEmpty) {
      final recent = articles
          .take(10)
          .map((a) => '- [${a.topic}] ${a.title}')
          .join('\n');
      previousNews =
          '\n## Previously Published Articles (DO NOT repeat these topics or similar angles)\n$recent\n';
    }

    final userMessage =
        'Current time: $nowStr\n$latestArticleInfo\n'
        'Topics: ${selectedTopics.join(', ')}\n\n'
        '$previousNews\n'
        'Based on the worldview and chat summary below, generate newspaper articles.\n\n'
        '$worldview';

    if (!task.articles.containsKey(0)) {
      final prompt = await AuxiliaryPromptService.instance.prepare(
        AuxiliaryPromptKey.newsGenerate,
        characterId: characterId,
        variables: {'output_language': outputLanguage},
      );
      task.check();
      final response = await task.send(
        systemPrompt: prompt.systemPrompt,
        contents: prompt.withUser(userMessage),
        model: await _getModel(prompt),
        promptParameters: prompt.generation.parameters(),
        characterId: characterId,
        logType: 'news',
      );
      task.check();
      _stage(task, response.text);
    }

    // Step 2: Generate event-based articles
    await _generateEventArticles(
      task,
      nowStr,
      latestArticleInfo,
      worldview,
      outputLanguage,
    );

    task.saving();
    final ids = await CommunityStore(
      task.room,
    ).publishNews(task.articles.values.expand((items) => items).toList());
    task.articleIds.addAll(ids);
    task.articles.clear();
  }

  Future<void> _generateEventArticles(
    GenerationTask task,
    String nowStr,
    String latestArticleInfo,
    String worldview,
    String outputLanguage,
  ) async {
    final events = await _db.getAgentEntries(
      task.room,
      type: AgentEntryType.event,
    );
    if (events.isEmpty) return;

    final coveredIds = await _db.getNewsArticleAgentEntryIds(task.room);
    final uncovered =
        events
            .where((e) => e.id != null && !coveredIds.contains(e.id))
            .toList();
    if (uncovered.isEmpty) return;

    // Limit to 3 most recent uncovered events
    final toProcess =
        uncovered.length > 3
            ? uncovered.sublist(uncovered.length - 3)
            : uncovered;

    final prompt = await AuxiliaryPromptService.instance.prepare(
      AuxiliaryPromptKey.newsEventGenerate,
      characterId: characterId,
      variables: {'output_language': outputLanguage},
    );
    for (final event in toProcess) {
      task.check();
      if (task.articles.containsKey(event.id)) continue;
      final tones = List<String>.from(_allTones)..shuffle();
      final selectedTones = tones.take(2).toList();

      final eventMessage =
          'Current time: $nowStr\n$latestArticleInfo\n'
          'Tones: ${selectedTones.join(', ')}\n\n'
          '## Event\n${event.toReadableText()}\n\n'
          '$worldview';

      final eventResponse = await task.send(
        systemPrompt: prompt.systemPrompt,
        contents: prompt.withUser(eventMessage),
        model: await _getModel(prompt),
        promptParameters: prompt.generation.parameters(),
        characterId: characterId,
        logType: 'news_event',
      );

      task.check();
      _stage(task, eventResponse.text, eventId: event.id);
    }
  }

  Future<void> diary(
    GenerationTask task,
    String date,
    List<DiaryEntry> previous,
  ) async {
    // Get chat messages for the target date
    final allMessages = await _db.readChatMessagesByChatRoom(task.room);
    final summaries = await _db.getChatSummaries(task.room);

    // Filter messages that belong to the target date
    final dateMessages = <ChatMessage>[];
    String? trackingDate;
    for (final msg in allMessages) {
      final parsed = MetadataParser.parse(msg.content);
      if (parsed.date != null) {
        trackingDate = parsed.date;
      } else if (trackingDate == null) {
        final dt = msg.createdAt;
        trackingDate =
            '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')}';
      }
      if (trackingDate == date) {
        dateMessages.add(msg);
      }
    }

    // Limit messages to avoid token overflow (keep latest ~30)
    final limitedMessages =
        dateMessages.length > 30
            ? dateMessages.sublist(dateMessages.length - 30)
            : dateMessages;

    // Build context
    final messageText = limitedMessages
        .map((m) {
          final role =
              m.role == MessageRole.user
                  ? '{{user}}'
                  : character?.name ?? 'Assistant';
          final clean = MetadataParser.removeMetadataTags(m.content);
          return '$role: $clean';
        })
        .join('\n');

    // Include relevant summaries (up to 3 most recent)
    final relevantSummaries =
        summaries.length > 3
            ? summaries.sublist(summaries.length - 3)
            : summaries;
    final summaryText = relevantSummaries
        .map((s) => s.summaryContent)
        .join('\n\n');

    final prompt = await AuxiliaryPromptService.instance.prepare(
      AuxiliaryPromptKey.diaryGenerate,
      characterId: characterId,
      variables: {'output_language': outputLanguage},
    );
    final userMessage =
        'Target date: $date\n\n'
        '${worldview.isNotEmpty ? '$worldview\n\n' : ''}'
        '${summaryText.isNotEmpty ? '## Episode Summaries\n$summaryText\n\n' : ''}'
        '## Chat Messages on $date\n$messageText';

    final response = await task.send(
      systemPrompt: prompt.systemPrompt,
      contents: prompt.withUser(userMessage),
      model: await _getModel(prompt),
      promptParameters: prompt.generation.parameters(),
      characterId: characterId,
      logType: 'diary',
    );

    final entries = DiaryParser.parse(
      response.text,
      chatRoomId: task.room,
      date: date,
    );

    if (entries.isEmpty || entries.any((e) => e.content.trim().isEmpty)) {
      throw FormatException(l10n.diaryIncompleteResponse);
    }
    task.saving();
    final saved = await _db.replaceDiaryDay(
      chatRoomId: task.room,
      date: date,
      expected: previous,
      entries: entries,
    );
    if (!saved) throw FormatException(l10n.diaryChangedWhileGenerating);
  }
}
