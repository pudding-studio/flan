import 'dart:convert';
import 'database_helper.dart';

enum SearchArea { chat, sns, news, diary, lore }

enum SearchSource {
  room(SearchArea.chat, 'chat_rooms'),
  message(SearchArea.chat, 'chat_messages'),
  post(SearchArea.sns, 'community_posts'),
  comment(SearchArea.sns, 'community_comments'),
  article(SearchArea.news, 'news_articles'),
  diary(SearchArea.diary, 'diary_entries'),
  book(SearchArea.lore, 'character_books'),
  entry(SearchArea.lore, 'agent_entries');

  const SearchSource(this.area, this.table);
  final SearchArea area;
  final String table;
}

class SearchHit {
  SearchHit(Map<String, Object?> row)
    : source = SearchSource.values.byName(row['source'] as String),
      id = row['id'] as int,
      character = row['character'] as int,
      room = row['room'] as int?,
      post = row['post'] as int?,
      characterName = row['characterName'] as String,
      roomName = row['roomName'] as String?,
      excerpt =
          (row['excerpt'] as String).replaceAll(RegExp(r'\s+'), ' ').trim();

  final SearchSource source;
  final int id, character;
  final int? room, post;
  final String characterName, excerpt;
  final String? roomName;

  String get location => [
    characterName,
    if (roomName != null && roomName != characterName) roomName!,
  ].join(' · ');

  // Check the parent too, in case an old result outlived a navigation.
  Future<Map<String, Object?>?> original() async {
    final db = await DatabaseHelper.instance.database;
    final (parent, value) = switch (source) {
      SearchSource.book || SearchSource.room => ('character_id', character),
      SearchSource.comment => ('post_id', post),
      _ => ('chat_room_id', room),
    };
    return (await db.query(
      source.table,
      where: 'id=? AND $parent=?',
      whereArgs: [id, value],
    )).firstOrNull;
  }
}

class GlobalSearch {
  static const pageSize = 30;

  // Each projection exposes the same fields. Search live records only, never
  // drafts, old reply versions, API request logs, or deleted content.
  static String _projection(SearchSource source) {
    final (body, date) = switch (source) {
      SearchSource.room => ("c.name || ' · ' || r.name", 'r.updated_at'),
      SearchSource.message => ('s.content', 's.created_at'),
      SearchSource.post || SearchSource.article => (
        "s.author || ' · ' || s.title || ' ' || s.content",
        's.created_at',
      ),
      SearchSource.comment => (
        "s.author || ' · ' || s.content",
        'coalesce(s.created_at, p.created_at)',
      ),
      SearchSource.diary => (
        "s.date || ' · ' || s.author || ' · ' || s.title || ' ' || s.content",
        's.created_at',
      ),
      SearchSource.book => (
        "s.name || ' ' || coalesce(s.one_line_description,'') || ' ' || "
            "coalesce(s.content,'') || ' ' || coalesce(s.keys,'') || ' ' || coalesce(s.secondary_keys,'')",
        'c.updated_at',
      ),
      SearchSource.entry => ("s.name || ' ' || s.data", 's.updated_at'),
    };
    final book = source == SearchSource.book;
    final room = source == SearchSource.room;
    final comment = source == SearchSource.comment;
    final joins = switch (source) {
      SearchSource.room => 'chat_rooms r',
      SearchSource.book => 'character_books s',
      SearchSource.comment =>
        'community_comments s JOIN community_posts p ON p.id=s.post_id '
            'JOIN chat_rooms r ON r.id=p.chat_room_id',
      _ => '${source.table} s JOIN chat_rooms r ON r.id=s.chat_room_id',
    };
    return """
      SELECT '${source.name}' AS source, ${room ? 'r' : 's'}.id AS id,
        c.id AS character, c.name AS characterName,
        ${book ? 'NULL' : 'r.id'} AS room, ${book ? 'NULL' : 'r.name'} AS roomName,
        ${comment ? 's.post_id' : 'NULL'} AS post,
        $date AS stamp, $body AS body
      FROM $joins JOIN characters c ON c.id=${book ? 's' : 'r'}.character_id
    """;
  }

  /// instr performs a literal substring search, including percent and
  /// underscore. Bound the text returned from SQLite even on very long chats.
  static Future<({List<SearchHit> hits, bool hasMore})> find(
    String text, {
    SearchArea? area,
    int offset = 0,
    int limit = pageSize,
  }) async {
    final query = text.trim();
    if (query.isEmpty) return (hits: <SearchHit>[], hasMore: false);
    final sources = SearchSource.values.where(
      (s) => area == null || s.area == area,
    );
    final union = sources.map(_projection).join(' UNION ALL ');
    final rows = await (await DatabaseHelper.instance.database).rawQuery(
      '''
      SELECT source, id, character, characterName, room, roomName, post,
        substr(body, max(1, instr(lower(body), lower(?)) - 32), 148) AS excerpt
      FROM ($union)
      WHERE instr(lower(body), lower(?)) > 0
      ORDER BY stamp DESC, source, id DESC LIMIT ? OFFSET ?
    ''',
      [query, query, limit + 1, offset],
    );
    return (
      hits: rows.take(limit).map(SearchHit.new).toList(),
      hasMore: rows.length > limit,
    );
  }

  static String loreText(Map<String, Object?> row) {
    String unpack(Object? value) {
      if (value == null || value == '') return '';
      if (value is Map) {
        return value.values.map(unpack).where((s) => s.isNotEmpty).join('\n\n');
      }
      if (value is List) return value.map(unpack).join(', ');
      return value.toString();
    }

    String field(String key) {
      final value = row[key] as String? ?? '';
      if (value.startsWith('{') || value.startsWith('[')) {
        try {
          return unpack(jsonDecode(value));
        } on FormatException {
          return value;
        }
      }
      return value;
    }

    return [
      'one_line_description',
      'content',
      'data',
      'keys',
      'secondary_keys',
    ].map(field).where((s) => s.isNotEmpty).join('\n\n');
  }
}
