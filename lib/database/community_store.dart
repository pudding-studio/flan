import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/community/community_post.dart';
import '../models/community/community_comment.dart';
import '../models/news/news_article.dart';
import 'database_helper.dart';
import 'generation_destination.dart';

class CommunityDraft {
  final String author, title, content;
  const CommunityDraft(this.author, this.title, this.content);
  String? encode() =>
      [author, title, content].every((s) => s.isEmpty)
          ? null
          : jsonEncode([author, title, content]);
  static CommunityDraft? parse(Object? value) {
    if (value is! String) return null;
    try {
      final v = jsonDecode(value);
      if (v is List && v.length == 3 && v.every((s) => s is String)) {
        return CommunityDraft(v[0], v[1], v[2]);
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

class CommunityStore {
  final int room;
  final _helper = DatabaseHelper.instance;
  CommunityStore(this.room);
  Future<Map<int, CommunityDraft>> drafts() async {
    final db = await _helper.database;
    final rows = await db.rawQuery(
      '''
      SELECT 0 AS target, community_draft FROM chat_rooms WHERE id=?
      UNION ALL SELECT id, community_draft FROM community_posts
      WHERE chat_room_id=? AND community_draft IS NOT NULL
    ''',
      [room, room],
    );
    return {
      for (final row in rows)
        if (CommunityDraft.parse(row['community_draft']) case final d?)
          row['target'] as int: d,
    };
  }

  Future<void> _draft(
    DatabaseExecutor db,
    int target,
    String? data, [
    GenerationDestination destination = GenerationDestination.live,
  ]) async {
    await db.update(
      destination.table(target == 0 ? 'chat_rooms' : 'community_posts'),
      {'community_draft': data},
      where: target == 0 ? 'id=?' : 'id=? AND chat_room_id=?',
      whereArgs: [if (target != 0) target, room],
    );
  }

  Future<void> saveDraft(int target, CommunityDraft draft) async {
    await _draft(await _helper.database, target, draft.encode());
  }

  Future<GenerationDestination> _room(Transaction tx) async {
    final destination = await GenerationDestination.room(tx, room);
    if (destination == null) throw StateError('Missing chat room');
    return destination;
  }

  Future<({List<int> posts, List<int> comments})> publish({
    List<CommunityPost> posts = const [],
    int? replyTo,
    List<CommunityComment> comments = const [],
    bool submitted = false,
  }) async {
    return (await _helper.database).transaction((tx) async {
      final destination = await _room(tx);
      final ids = <int>[], replies = <int>[];
      Future<void> append(
        GenerationDestination parent,
        int id,
        List<CommunityComment> items,
      ) async {
        for (final item in items) {
          replies.add(
            await parent.insert(
              tx,
              'community_comments',
              item.toMap()
                ..remove('id')
                ..['post_id'] = id,
            ),
          );
        }
      }

      for (final post in posts) {
        if (post.chatRoomId != room) throw ArgumentError('Wrong room');
        final id = await destination.insert(
          tx,
          'community_posts',
          post.toMap()..remove('id'),
        );
        ids.add(id);
        await append(destination, id, post.comments);
      }
      if (replyTo != null) {
        final post = await GenerationDestination.post(tx, room, replyTo);
        if (post == null) throw StateError('Missing post');
        await append(post, replyTo, comments);
        if (submitted) await _draft(tx, replyTo, null, post);
      } else if (submitted) {
        await _draft(tx, 0, null, destination);
      }
      return (posts: ids, comments: replies);
    });
  }

  Future<List<int>> publishNews(List<NewsArticle> articles) async {
    return (await _helper.database).transaction((tx) async {
      final destination = await _room(tx);
      final ids = <int>[];
      for (final article in articles) {
        if (article.chatRoomId != room || article.content.trim().isEmpty) {
          throw ArgumentError('Invalid article');
        }
        ids.add(
          await destination.insert(
            tx,
            'news_articles',
            article.toMap()..remove('id'),
          ),
        );
      }
      return ids;
    });
  }
}
