import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../mixins/generation_screen.dart';
import '../../services/generation_tasks.dart';
import '../auxiliary_generation_runner.dart';
import '../../l10n/app_localizations.dart';
import '../../database/database_helper.dart';
import '../../models/character/character.dart';
import '../../models/character/start_scenario.dart';
import '../../models/chat/chat_room.dart';
import '../../models/chat/chat_message_metadata.dart';
import '../../models/chat/chat_summary.dart';
import '../../models/news/news_article.dart';
import '../../utils/date_formatter.dart';
import '../../widgets/common/edit_text_entry_sheet.dart';

class NewsScreen extends StatefulWidget {
  final int characterId;
  final int chatRoomId;

  const NewsScreen({
    super.key,
    required this.characterId,
    required this.chatRoomId,
  });

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> with GenerationScreen<NewsScreen> {
  final DatabaseHelper _db = DatabaseHelper.instance;
  @override
  GenerationKey get generationKey => (widget.chatRoomId, GenerationArea.news);

  Character? _character;
  ChatRoom? _chatRoom;
  StartScenario? _selectedScenario;
  List<ChatSummary> _chatSummaries = [];
  List<NewsArticle> _articles = [];
  ChatMessageMetadata? _latestMetadata;
  bool _isLoading = true;
  bool get _isGenerating => generation != null;
  int _loadVersion = 0;
  final Set<int> _newArticleIds = {};

  static const _topicColors = {
    'politics': Colors.red,
    'society': Colors.blue,
    'entertainment': Colors.pink,
    'economy': Colors.green,
    'culture': Colors.purple,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    final version = ++_loadVersion;
    if (showLoading) setState(() => _isLoading = true);
    final results = await Future.wait([
      _db.readCharacter(widget.characterId),
      _db.readChatRoom(widget.chatRoomId),
      _db.getChatSummaries(widget.chatRoomId),
      _db.readNewsArticles(widget.chatRoomId),
      _db.readLatestChatMessageMetadata(widget.chatRoomId),
    ]);
    if (!mounted) return;
    final chatRoom = results[1] as ChatRoom?;
    StartScenario? scenario;
    if (chatRoom?.selectedStartScenarioId != null) {
      scenario = await _db.readStartScenario(chatRoom!.selectedStartScenarioId!);
    }
    if (!mounted || _loadVersion != version) return;
    setState(() {
      _character = results[0] as Character?;
      _chatRoom = chatRoom;
      _selectedScenario = scenario;
      final allSummaries = results[2] as List<ChatSummary>;
      _chatSummaries = allSummaries.length > 5 ? allSummaries.sublist(allSummaries.length - 5) : allSummaries;
      _articles = results[3] as List<NewsArticle>;
      _latestMetadata = results[4] as ChatMessageMetadata?;
      _isLoading = false;
    });
    if (showLoading) showGenerationFailure();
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

    return parts.join('\n\n');
  }

  Future<void> _regenerate() async {
    if (!mounted || _isGenerating || _isLoading) return;
    final worldview = _buildWorldviewText();
    if (worldview.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).communityNeedDescription)),
      );
      return;
    }

    final now = DateFormatter.parseMetadataDateTime(
      _latestMetadata?.date, _latestMetadata?.time,
    ) ?? _character?.worldStartDate ?? DateTime.now();
    final articles = List<NewsArticle>.of(_articles);
    final run = AuxiliaryGenerationRunner(context, widget.characterId, worldview);
    await runGeneration('news', (task) => run.news(task, now, articles));
  }

  @override
  Future<void> generationSaved(GenerationTask task) async {
    _newArticleIds..clear()..addAll(task.articleIds);
    await _load(showLoading: false);
  }

  @override
  String generationError(GenerationTask task, Object error, AppLocalizations l) =>
      l.communityGenerateFailed(error.toString());

  @override
  Future<void> retryGeneration(GenerationTask task) => _regenerate();

  Future<void> _deleteArticle(NewsArticle article) async {
    if (article.id == null) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.newsArticleDeleteTitle),
        content: Text(l10n.newsArticleDeleteContent),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (confirmed == true) {
      await _db.deleteNewsArticle(article.id!);
      await _load(showLoading: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.secondary;
    final onSecondary = Theme.of(context).colorScheme.onSecondary;

    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: secondary,
        foregroundColor: onSecondary,
        iconTheme: IconThemeData(color: onSecondary),
        title: Text(
          'News',
          style: TextStyle(color: onSecondary),
        ),
        actions: [
          GenerationStop(generation),
          if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows)
            IconButton(
              icon: Icon(Icons.refresh, color: onSecondary),
              tooltip: l10n.newsRefreshTooltip,
              onPressed: _isGenerating ? null : _regenerate,
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (failedGeneration?.articles.isNotEmpty == true)
                  ListTile(
                    title:Text(l10n.newsPending),
                    trailing:Row(mainAxisSize:MainAxisSize.min,children:[
                      IconButton(onPressed:_regenerate,tooltip:l10n.commonRetry,icon:const Icon(Icons.refresh)),
                      IconButton(onPressed:()=>setState(discardGeneration),tooltip:l10n.auxDiscardChanges,icon:const Icon(Icons.close)),
                    ]),
                  ),
                if (_isGenerating)
                  const LinearProgressIndicator(),
                Expanded(
                  child: _webScrollWrapper(
                    RefreshIndicator(
                      onRefresh: _regenerate,
                      child: _articles.isEmpty
                          ? _buildEmptyState()
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: _articles.length,
                              itemBuilder: (context, i) => _buildArticleCard(_articles[i]),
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
              Icon(Icons.newspaper_outlined,
                  size: 64, color: Theme.of(context).colorScheme.outlineVariant),
              const SizedBox(height: 16),
              Text(l10n.newsEmptyTitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      )),
              const SizedBox(height: 8),
              Text(l10n.newsEmptySubtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      )),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editArticle(NewsArticle article) async {
    final edited = await EditTextEntrySheet.show(
      context,
      heading: AppLocalizations.of(context).newsEditArticle,
      title: article.title,
      content: article.content,
    );
    if (edited == null) return;
    await _db.updateNewsArticleText(
      article.id!,
      title: edited.title!,
      content: edited.content,
    );
    if (!mounted) return;
    setState(() {
      _articles = [
        for (final a in _articles)
          a.id == article.id
              ? a.copyWith(title: edited.title, content: edited.content)
              : a,
      ];
    });
  }

  Widget _buildArticleCard(NewsArticle article) {
    final l10n = AppLocalizations.of(context);
    final isNew = article.id != null && _newArticleIds.contains(article.id);
    final topicColor = _topicColors[article.topic] ?? Colors.grey;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        color: isNew
            ? Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.1)
            : Theme.of(context).colorScheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isNew
                ? Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.5)
                : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: topicColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _topicDisplayName(article.topic, l10n),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: topicColor,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    DateFormatter.formatDateTime(article.time),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _editArticle(article),
                    borderRadius: BorderRadius.circular(4),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _deleteArticle(article),
                    borderRadius: BorderRadius.circular(4),
                    child: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                article.title,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                article.content,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  article.author,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                        fontStyle: FontStyle.italic,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _topicDisplayName(String topic, AppLocalizations l10n) {
    switch (topic) {
      case 'politics': return l10n.newsTopicPolitics;
      case 'society': return l10n.newsTopicSociety;
      case 'entertainment': return l10n.newsTopicEntertainment;
      case 'economy': return l10n.newsTopicEconomy;
      case 'culture': return l10n.newsTopicCulture;
      default: return topic;
    }
  }

}
