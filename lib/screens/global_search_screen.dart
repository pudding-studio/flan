import 'dart:async';
import 'package:flutter/material.dart';

import '../database/global_search.dart';
import '../l10n/app_localizations.dart';
import '../models/diary/diary_entry.dart';
import '../widgets/common/common_appbar.dart';
import 'chat/chat_room_screen.dart';
import 'community/community_screen.dart';
import 'diary/diary_detail_screen.dart';
import 'news/news_screen.dart';

class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  final _hits = <SearchHit>[];
  Timer? _delay;
  SearchArea? _filter;
  int _version = 0;
  bool _loading = false, _more = false, _failed = false, _opening = false;

  @override
  void dispose() {
    _delay?.cancel();
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search({bool debounce = false}) {
    _delay?.cancel();
    ++_version;
    setState(() {
      _loading = _input.text.trim().isNotEmpty;
      _hits.clear();
      _more = _failed = false;
    });
    if (!_loading) return;
    if (debounce) {
      _delay = Timer(const Duration(milliseconds: 280), _load);
    } else {
      _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    final version = ++_version;
    if (!_loading) setState(() => _loading = true);
    try {
      final rows = await GlobalSearch.find(
        _input.text,
        area: _filter,
        offset: refresh ? 0 : _hits.length,
        limit:
            refresh && _hits.length > GlobalSearch.pageSize
                ? _hits.length
                : GlobalSearch.pageSize,
      );
      if (!mounted || version != _version) return;
      setState(() {
        _failed = false;
        _more = rows.hasMore;
        if (refresh) _hits.clear();
        _hits.addAll(rows.hits);
      });
    } catch (_) {
      if (mounted && version == _version) setState(() => _failed = true);
    } finally {
      if (mounted && version == _version) setState(() => _loading = false);
    }
  }

  Future<void> _open(SearchHit hit) async {
    if (_opening || _loading) return;
    _focus.unfocus();
    _opening = true;
    final version = _version;
    final query = _input.text.trim();
    try {
      final row = await hit.original();
      if (!mounted || version != _version) return;
      if (row == null) throw StateError('Deleted record');
      final destination = switch (hit.source) {
        SearchSource.room => ChatRoomScreen(chatRoomId: hit.id),
        SearchSource.message => ChatRoomScreen(
          chatRoomId: hit.room!,
          initialMessageId: hit.id,
          initialQuery: query,
        ),
        SearchSource.post || SearchSource.comment => CommunityScreen(
          characterId: hit.character,
          chatRoomId: hit.room!,
          initialPostId: hit.post ?? hit.id,
          initialCommentId: hit.post == null ? null : hit.id,
        ),
        SearchSource.article => NewsScreen(
          characterId: hit.character,
          chatRoomId: hit.room!,
          initialArticleId: hit.id,
        ),
        SearchSource.diary => DiaryDetailScreen(entry: DiaryEntry.fromMap(row)),
        SearchSource.book || SearchSource.entry => _LoreDetail(
          name: row['name'] as String,
          location: hit.location,
          body: GlobalSearch.loreText(row),
          query: query,
        ),
      };
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => destination));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).searchMissing)),
        );
      }
    } finally {
      _opening = false;
      if (mounted && version == _version) await _load(refresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final labels = <SearchArea?, String>{
      null: l.statisticsPeriodAll,
      SearchArea.chat: l.navChat,
      SearchArea.sns: l.auxPromptSnsTitle,
      SearchArea.news: l.auxPromptNewsTitle,
      SearchArea.diary: l.auxPromptDiaryTitle,
      SearchArea.lore: l.drawerTabLorebook,
    };
    return Scaffold(
      appBar: CommonAppBar(title: l.globalSearch),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: TextField(
                controller: _input,
                focusNode: _focus,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (_) => _search(debounce: true),
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l.searchFieldHint,
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                  suffixIcon:
                      _input.text.isEmpty
                          ? null
                          : IconButton(
                            tooltip: l.searchClear,
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _input.clear();
                              _search();
                              _focus.requestFocus();
                            },
                          ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                spacing: 6,
                children: [
                  for (final entry in labels.entries)
                    ChoiceChip(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                      showCheckmark: false,
                      label: Text(entry.value),
                      selected: _filter == entry.key,
                      onSelected: (_) {
                        _filter = entry.key;
                        _search();
                      },
                    ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(child: _results(l, labels)),
          ],
        ),
      ),
    );
  }

  Widget _results(AppLocalizations l, Map<SearchArea?, String> labels) {
    if (!_failed && _hits.isEmpty) {
      if (_loading) return const SizedBox.shrink();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            _input.text.trim().isEmpty ? l.searchPrompt : l.searchNoMatch,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _hits.length + (_failed || _more ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _hits.length) {
          return Column(
            children: [
              if (_failed) Text(l.searchFailed),
              TextButton(
                onPressed: _loading ? null : _load,
                child: Text(_failed ? l.commonRetry : l.searchMore),
              ),
            ],
          );
        }
        final hit = _hits[index];
        final (icon, label) = switch (hit.source) {
          SearchSource.room => (Icons.forum_outlined, l.searchRoom),
          SearchSource.message => (
            Icons.chat_bubble_outline,
            l.statisticsMessages,
          ),
          SearchSource.post => (Icons.feed_outlined, l.searchPost),
          SearchSource.comment => (Icons.comment_outlined, l.searchComment),
          SearchSource.article => (Icons.newspaper, labels[SearchArea.news]!),
          SearchSource.diary => (
            Icons.today_outlined,
            labels[SearchArea.diary]!,
          ),
          SearchSource.book => (Icons.menu_book, labels[SearchArea.lore]!),
          SearchSource.entry => (
            Icons.auto_stories_outlined,
            l.searchKnowledge,
          ),
        };
        return ListTile(
          key: ValueKey('result-${hit.source.name}-${hit.id}'),
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: Text(
            hit.source == SearchSource.room
                ? label
                : '$label · ${hit.location}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          subtitle: Text.rich(
            _highlight(
              context,
              hit.source == SearchSource.room ? hit.location : hit.excerpt,
              _input.text.trim(),
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _open(hit),
        );
      },
    );
  }
}

TextSpan _highlight(BuildContext context, String text, String query) {
  final colors = Theme.of(context).colorScheme;
  final match = RegExp(
    RegExp.escape(query),
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null || query.isEmpty) return TextSpan(text: text);
  return TextSpan(
    children: [
      TextSpan(text: text.substring(0, match.start)),
      TextSpan(
        text: match.group(0),
        style: TextStyle(
          color: colors.onPrimaryContainer,
          backgroundColor: colors.primaryContainer,
          fontWeight: FontWeight.bold,
        ),
      ),
      TextSpan(text: text.substring(match.end)),
    ],
  );
}

class _LoreDetail extends StatelessWidget {
  const _LoreDetail({
    required this.name,
    required this.body,
    required this.location,
    required this.query,
  });
  final String name, body, location, query;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CommonAppBar(title: AppLocalizations.of(context).drawerTabLorebook),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(location, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Text.rich(
                _highlight(context, name, query),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Divider(height: 32),
              Text.rich(_highlight(context, body, query)),
            ],
          ),
        ),
      ),
    ),
  );
}
