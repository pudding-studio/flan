import 'package:flan/database/community_store.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/models/community/community_comment.dart';
import 'package:flan/models/community/community_post.dart';
import 'package:flan/models/news/news_article.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'test_database.dart';
import 'chat_fixture.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  test(
    'drafts survive reopen and only successful submission clears the matching draft',
    () async {
      final chat = await seedChat(await helper.database, 'C');
      final store = CommunityStore(chat.room);
      await store.saveDraft(0, const CommunityDraft('A', 'title', 'first'));
      await store.saveDraft(chat.post, const CommunityDraft('A', '', 'reply'));
      await helper.reopenDatabase();
      final db = await helper.database;
      expect((await store.drafts())[0]!.content, 'first');
      final comment = CommunityComment(
        postId: chat.post,
        author: 'A',
        time: DateTime.now(),
        content: 'bad',
      );
      final post = CommunityPost(
        chatRoomId: chat.room,
        author: 'B',
        time: DateTime.now(),
        title: 'title',
        content: 'first',
        comments: [comment],
      );
      await db.execute(
        "CREATE TRIGGER reject BEFORE INSERT ON community_comments BEGIN SELECT RAISE(ABORT,'test'); END",
      );
      await expectLater(
        store.publish(posts: [post], submitted: true),
        throwsA(isA<DatabaseException>()),
      );
      expect((await store.drafts())[chat.post]!.content, 'reply');
      expect(await store.drafts(), hasLength(2));
      expect(await helper.readCommunityPosts(chat.room), hasLength(1));
      await db.execute('DROP TRIGGER reject');
      await store.publish(posts: [post], submitted: true);
      expect((await store.drafts()).keys, [chat.post]);
      await store.publish(
        replyTo: chat.post,
        comments: [comment],
        submitted: true,
      );
      expect(await store.drafts(), isEmpty);
      await helper.deleteChatRoom(chat.room);
      await expectLater(store.publish(posts: [post]), throwsStateError);
    },
  );
  test('a rejected last article leaves the previous news unchanged', () async {
    final db = await helper.database;
    final chat = await seedChat(db, 'C');
    await db.execute(
      "CREATE TRIGGER reject BEFORE INSERT ON news_articles WHEN NEW.title='2' BEGIN SELECT RAISE(ABORT,'late failure'); END",
    );
    final articles = [
      for (final n in ['1', '2'])
        NewsArticle(
          chatRoomId: chat.room,
          topic: 'a',
          tone: 'b',
          author: 'c',
          title: n,
          time: DateTime.now(),
          content: 'd',
        ),
    ];
    await expectLater(
      CommunityStore(chat.room).publishNews(articles),
      throwsA(isA<DatabaseException>()),
    );
    expect(await helper.readNewsArticles(chat.room), hasLength(1));
  });
}
