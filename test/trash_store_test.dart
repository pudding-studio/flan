import 'dart:convert';
import 'dart:typed_data';
import 'package:flan/database/community_store.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/database/global_search.dart';
import 'package:flan/database/trash_schema.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/chat/agent_entry.dart';
import 'package:flan/models/chat/chat_log.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_summary.dart';
import 'package:flan/models/community/community_comment.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/services/generation_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  late Database db;
  late ChatFixture a, b;
  setUp(() async {
    db = await helper.database;
    a = await seedChat(db, '봄');
    b = await seedChat(db, '여름');
    await helper.saveChatDraft(a.room, 'draft');
  });

  Future<int> trash(TrashKind kind, int id) async {
    await TrashStore.move(kind, [id]);
    return (await TrashStore.list())
        .firstWhere((item) => item.kind == kind && item.source == id)
        .id;
  }

  test(
    'character recovers its entire relational graph, image bytes, drafts and branches',
    () async {
      await db.insert('cover_images', {
        'character_id': a.character,
        'name': 'image',
        'order': 0,
        'image_data': Uint8List.fromList([5, 6]),
      });
      final fork = await ChatBranchService.instance.createBranch(
        source: (await helper.readChatRoom(a.room))!,
        messages: await helper.readChatMessagesByChatRoom(a.room),
        metadataMap: {},
        branchAtIndex: 1,
      );
      final snapshot = {
        for (final t in TrashSchema.tables) t: await db.query(t, orderBy: 'id'),
      };
      final id = await trash(TrashKind.character, a.character);
      expect((await GlobalSearch.find('봄')).hits, isEmpty);
      expect(await helper.readChatRoom(fork), isNull);
      expect(await helper.readChatRoom(b.room), isNotNull);
      expect(await helper.readCharacter(a.character), isNull);
      await TrashStore.restore(id);
      for (final t in TrashSchema.tables) {
        expect(await db.query(t, orderBy: 'id'), snapshot[t], reason: t);
        expect(await db.query('trash_$t'), isEmpty, reason: t);
      }
      expect(await TrashStore.list(), isEmpty);
      expect((await GlobalSearch.find('봄')).hits, isNotEmpty);
      expect(await helper.readChatDraft(a.room), 'draft');
    },
  );

  test(
    'restore parents first, then messages and the summaries of both pins',
    () async {
      final first = await trash(TrashKind.message, a.messages[1]);
      expect((await helper.readChatRoom(a.room))!.totalTokenCount, 22);
      final second = await trash(TrashKind.message, a.messages[2]);
      final room = await trash(TrashKind.room, a.room);
      final char = await trash(TrashKind.character, a.character);
      await expectLater(
        TrashStore.restore(first),
        throwsA(isA<TrashParentMissing>()),
      );
      await expectLater(
        TrashStore.restore(room),
        throwsA(isA<TrashParentMissing>()),
      );
      await TrashStore.restore(char);
      await TrashStore.restore(room);
      await TrashStore.restore(first);
      expect(await helper.getChatSummaries(a.room), hasLength(2));
      await TrashStore.restore(second);
      expect(await helper.getChatSummaries(a.room), hasLength(3));
      expect(
        (await helper.readChatMessagesByChatRoom(a.room)).map((m) => m.id),
        a.messages,
      );
      expect((await helper.readChatRoom(a.room))!.totalTokenCount, 33);
      expect(
        await helper.readChatMessageMetadataByChatRoom(a.room),
        hasLength(3),
      );
    },
  );

  test(
    'post/comment, diary and news restores do not touch a different room',
    () async {
      final comment = await trash(TrashKind.comment, 1);
      final post = await trash(TrashKind.post, a.post);
      await expectLater(
        TrashStore.restore(comment),
        throwsA(isA<TrashParentMissing>()),
      );
      await TrashStore.restore(post);
      expect(
        (await helper.readCommunityPosts(a.room)).single.comments,
        isEmpty,
      );
      await TrashStore.restore(comment);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.content,
        'content',
      );
      for (final kind in [TrashKind.article, TrashKind.diary]) {
        final id = await trash(kind, 1);
        expect(await roomRows(db, kind.table, a.room), isEmpty);
        expect(await roomRows(db, kind.table, b.room), hasLength(1));
        await TrashStore.restore(id);
        expect(await roomRows(db, kind.table, a.room), hasLength(1));
      }
      final root = await trash(TrashKind.post, a.post);
      await TrashStore.restore(root);
      expect(
        (await helper.readCommunityPosts(a.room)).single.comments.single.id,
        1,
      );
    },
  );

  test(
    'failed archive or restore rolls back every row including the trash item',
    () async {
      await db.execute(
        "CREATE TRIGGER reject_delete BEFORE DELETE ON characters WHEN OLD.id=${b.character} BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        TrashStore.move(TrashKind.character, [a.character, b.character]),
        throwsA(isA<DatabaseException>()),
      );
      expect(await TrashStore.list(), isEmpty);
      expect(await helper.readChatRoom(a.room), isNotNull);
      final id = await trash(TrashKind.character, a.character);
      await db.execute(
        "CREATE TRIGGER reject_comment BEFORE INSERT ON community_comments BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        TrashStore.restore(id),
        throwsA(isA<DatabaseException>()),
      );
      expect(await helper.readCharacter(a.character), isNull);
      expect((await TrashStore.list()).single.id, id);
      await db.execute('DROP TRIGGER reject_comment');
      await TrashStore.restore(id);
      expect(await helper.readCharacter(a.character), isNotNull);
    },
  );

  test(
    'expiry, single permanent removal, and emptying also remove nested children',
    () async {
      final old = await trash(TrashKind.post, a.post);
      await trash(TrashKind.message, a.messages[0]);
      final room = await trash(TrashKind.room, a.room);
      final other = await trash(TrashKind.room, b.room);
      await db.update(
        'trash_items',
        {
          'deleted_at':
              DateTime.now()
                  .subtract(const Duration(days: 31))
                  .millisecondsSinceEpoch,
        },
        where: 'id=?',
        whereArgs: [old],
      );
      expect(await TrashStore.list(), hasLength(3));
      expect(
        await db.query(
          'trash_community_posts',
          where: 'id=?',
          whereArgs: [a.post],
        ),
        isEmpty,
      );
      await TrashStore.remove(room);
      expect((await TrashStore.list()).single.id, other);
      await TrashStore.empty();
      for (final t in TrashSchema.names) {
        expect(await db.query(t), isEmpty, reason: t);
      }
      expect(await helper.readAllCharacters(), hasLength(2));
    },
  );

  test('web restore on a new device reserves IDs for archived data', () async {
    final id = await trash(TrashKind.character, b.character);
    final backup = WebBackupService();
    final bytes = await backup.exportToBytes();
    await TrashStore.empty();
    await db.delete('sqlite_sequence');
    await backup.restoreFromBytes(bytes);
    final fresh = await helper.createCharacter(Character(name: '새 캐릭터'));
    expect(fresh, greaterThan(b.character));
    await TrashStore.restore(id);
    expect((await helper.readCharacter(fresh))!.name, '새 캐릭터');
    expect(await helper.readChatRoom(b.room), isNotNull);
  });

  test(
    'legacy web snapshots clear existing trash and load without new fields',
    () async {
      final backup = WebBackupService();
      final old = jsonDecode(utf8.decode(await backup.exportToBytes())) as Map;
      old['schema_version'] = 69;
      final tables = old['tables'] as Map;
      for (final t in TrashSchema.names) {
        tables.remove(t);
      }
      for (final row in tables['chat_rooms']) {
        row.remove('chat_draft');
      }
      await trash(TrashKind.room, a.room);
      await backup.restoreFromBytes(utf8.encode(jsonEncode(old)));
      expect(await TrashStore.list(), isEmpty);
      expect(await helper.readChatDraft(a.room), isEmpty);
      expect(await helper.readChatRoom(a.room), isNotNull);
    },
  );

  test(
    'v69 upgrade recreates the archive and adds nullable draft and time fields',
    () async {
      for (final t in TrashSchema.names) {
        await db.execute('DROP TABLE "$t"');
      }
      await db.execute('ALTER TABLE chat_rooms DROP COLUMN chat_draft');
      await db.execute('ALTER TABLE community_comments DROP COLUMN created_at');
      await db.execute(
        'ALTER TABLE community_posts DROP COLUMN favorite_used_at',
      );
      await db.execute('ALTER TABLE community_posts DROP COLUMN favorited_at');
      await db.setVersion(69);
      await helper.reopenDatabase();
      db = await helper.database;
      expect(await helper.readChatDraft(a.room), isEmpty);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.createdAt,
        isNull,
      );
      final root = await trash(TrashKind.room, a.room);
      await TrashStore.restore(root);
      expect(
        (await helper.readCommunityPosts(
          a.room,
        )).single.comments.single.content,
        'content',
      );
    },
  );

  test(
    'room restore drops deleted references without losing the surviving selection',
    () async {
      final original = (await helper.readChatRoom(a.room))!;
      final id = await trash(TrashKind.room, a.room);
      await helper.deletePersona(original.selectedPersonaId!);
      await TrashStore.restore(id);
      final room = (await helper.readChatRoom(a.room))!;
      expect(room.selectedPersonaId, isNull);
      expect(room.selectedStartScenarioId, original.selectedStartScenarioId);
      final article = await trash(TrashKind.article, 1);
      await helper.deleteAgentEntry(a.agent);
      await TrashStore.restore(article);
      expect(
        (await helper.readNewsArticles(a.room)).single.agentEntryId,
        isNull,
      );
    },
  );

  for (final area in GenerationArea.values) {
    test(
      'moving and restoring an earlier message does not interrupt $area',
      () async {
        final task = GenerationTask((a.room, area), 'request');
        final tasks = GenerationTasks.instance;
        var completed = false;
        await tasks.run(task, (task) async {
          final id = await trash(TrashKind.message, a.messages.first);
          expect(await helper.readChatMessage(a.messages.first), isNull);
          await TrashStore.restore(id);
          expect(await helper.readChatMessage(a.messages.first), isNotNull);
          expect(tasks.current(task.key), same(task));
          task.check();
          completed = true;
        });
        expect(completed, isTrue);
        expect(tasks.failed(task.key), isNull);
      },
    );
  }

  for (final kind in [TrashKind.room, TrashKind.character]) {
    test(
      'a late reply follows its trashed $kind without ID collisions',
      () async {
        final task = GenerationTask((a.room, GenerationArea.chat), 'ai');
        final tasks = GenerationTasks.instance;
        // A separately trashed message must not affect the room's totals.
        final prior = await trash(TrashKind.message, a.messages.first);
        final total = (await helper.readChatRoom(a.room))!.totalTokenCount;
        final parent = kind == TrashKind.room ? a.room : a.character;
        late int item;
        await tasks.run(task, (task) async {
          item = await trash(kind, parent);
          task.saving();
          final result = await helper.saveGeneratedReply(
            ChatMessage(
              chatRoomId: a.room,
              role: MessageRole.assistant,
              content: 'late reply',
              tokenCount: 41,
            ),
            userId: a.messages.last,
            pinInterval: 2,
          );
          task.replyId = result.id;
        });
        expect(tasks.failed(task.key), isNull);
        expect(task.replyId, isNotNull);
        expect(await helper.readChatRoom(a.room), isNull);
        expect(await helper.readChatMessagesByChatRoom(a.room), isEmpty);
        expect(await helper.readChatMessageMetadataByChatRoom(a.room), isEmpty);
        final other = await helper.saveGeneratedReply(
          ChatMessage(
            chatRoomId: b.room,
            role: MessageRole.assistant,
            content: 'different',
          ),
          userId: b.messages.last,
          pinInterval: null,
        );
        expect(other.id, isNot(task.replyId));
        await TrashStore.restore(item);
        expect(
          (await helper.readChatMessage(task.replyId!))!.content,
          'late reply',
        );
        expect(
          (await helper.readChatRoom(a.room))!.totalTokenCount,
          total + 41,
        );
        expect(
          await helper.readChatMessageMetadataByMessage(task.replyId!),
          isNotNull,
        );
        expect(await helper.readChatMessage(a.messages.first), isNull);
        await TrashStore.restore(prior);
        expect((await helper.readChatMessage(other.id))!.content, 'different');
      },
    );
  }

  test(
    'a late comment stays with its deleted post even inside a deleted room',
    () async {
      final store = CommunityStore(a.room);
      await store.saveDraft(
        a.post,
        const CommunityDraft('writer', '', 'draft'),
      );
      final post = await trash(TrashKind.post, a.post);
      final room = await trash(TrashKind.room, a.room);
      final saved = await store.publish(
        replyTo: a.post,
        comments: [
          for (final value in ['user comment', 'late comment'])
            CommunityComment(
              postId: a.post,
              author: 'writer',
              time: DateTime.now(),
              content: value,
            ),
        ],
        submitted: true,
      );
      expect(saved.comments, hasLength(2));
      expect(
        await db.query(
          'community_comments',
          where: 'post_id=?',
          whereArgs: [a.post],
        ),
        isEmpty,
      );
      await TrashStore.restore(room);
      expect(await helper.readCommunityPosts(a.room), isEmpty);
      await TrashStore.restore(post);
      final restored = (await helper.readCommunityPosts(a.room)).single;
      expect(restored.comments.map((c) => c.content), [
        'content',
        'user comment',
        'late comment',
      ]);
      expect(await store.drafts(), isEmpty);
    },
  );

  test(
    'a deleted diary can receive a new result without reviving the old text',
    () async {
      final original = (await helper.readDiaryEntries(a.room)).single;
      final old = await trash(TrashKind.diary, original.id!);
      expect(
        await helper.replaceDiaryDay(
          chatRoomId: a.room,
          date: original.date,
          expected: [original],
          entries: [original.copyWith(content: 'late entry')],
        ),
        isTrue,
      );
      expect(
        (await helper.readDiaryEntries(a.room)).single.content,
        'late entry',
      );
      await TrashStore.restore(old);
      expect(
        (await helper.readDiaryEntries(a.room)).map((d) => d.content),
        unorderedEquals(['content', 'late entry']),
      );
    },
  );

  test(
    'community, news and diary results are restored with their room',
    () async {
      final post = (await helper.readCommunityPosts(a.room)).single;
      final news = (await helper.readNewsArticles(a.room)).single;
      final diary = (await helper.readDiaryEntries(a.room)).single;
      final store = CommunityStore(a.room);
      final room = await trash(TrashKind.room, a.room);
      final posts = await store.publish(
        posts: [post.copyWith(content: 'late post')],
      );
      final articles = await store.publishNews([
        news.copyWith(content: 'late news'),
      ]);
      expect(
        await helper.replaceDiaryDay(
          chatRoomId: a.room,
          date: diary.date,
          expected: [diary],
          entries: [diary.copyWith(content: 'late diary')],
        ),
        isTrue,
      );
      expect(await helper.readCommunityPosts(a.room), isEmpty);
      expect(await helper.readNewsArticles(a.room), isEmpty);
      expect(await helper.readDiaryEntries(a.room), isEmpty);
      await TrashStore.restore(room);
      final restored = (await helper.readCommunityPosts(
        a.room,
      )).firstWhere((p) => p.id == posts.posts.single);
      expect(restored.content, 'late post');
      expect(restored.comments, hasLength(1));
      expect(
        (await helper.readNewsArticles(
          a.room,
        )).firstWhere((e) => e.id == articles.single).content,
        'late news',
      );
      expect(
        (await helper.readDiaryEntries(a.room)).single.content,
        'late diary',
      );
    },
  );

  test('late summary, pin and emotion follow the deleted range', () async {
    final first = a.messages.first;
    final last = a.messages.last;
    final metadata = (await helper.readChatMessageMetadataByMessage(last))!;
    final old = (await helper.getChatSummaries(a.room)).first;
    final left = await trash(TrashKind.message, first);
    final right = await trash(TrashKind.message, last);
    final id = await helper.createChatSummary(
      ChatSummary(
        chatRoomId: a.room,
        startPinMessageId: first,
        endPinMessageId: last,
        summaryContent: 'late range',
      ),
    );
    await helper.updateChatSummary(
      old.copyWith(summaryContent: 'late summary'),
    );
    await helper.markPinsAgentSummarized([metadata.id!]);
    await helper.updateChatMessageEmotion(last, 'late emotion');
    await TrashStore.restore(right);
    expect(await helper.getChatSummary(id), isNull);
    await TrashStore.restore(left);
    expect((await helper.getChatSummary(id))!.summaryContent, 'late range');
    expect(
      (await helper.getChatSummary(old.id!))!.summaryContent,
      'late summary',
    );
    expect((await helper.readChatMessage(last))!.emotion, 'late emotion');
    expect(
      (await db.query(
        'chat_message_metadata',
        where: 'id=?',
        whereArgs: [metadata.id],
      )).single['agent_summarized'],
      1,
    );
  });

  test(
    'regeneration saves a new summary if only the summary was deleted',
    () async {
      final old = (await helper.getChatSummaries(a.room)).first;
      await helper.deleteChatSummary(old.id!);
      final id = await helper.createChatSummary(
        old.copyWith(summaryContent: 'new summary'),
        replaceExisting: true,
      );
      expect(id, isNot(old.id));
      expect(await helper.getChatSummary(old.id!), isNull);
      expect((await helper.getChatSummary(id))!.summaryContent, 'new summary');
    },
  );

  test('summarizing a trashed pin updates its summary exactly once', () async {
    final old = (await helper.getChatSummaries(a.room)).last;
    final item = await trash(TrashKind.message, old.endPinMessageId);
    final id = await helper.createChatSummary(
      ChatSummary(
        chatRoomId: a.room,
        startPinMessageId: old.startPinMessageId,
        endPinMessageId: old.endPinMessageId,
        summaryContent: 'new summary',
      ),
      replaceExisting: true,
    );
    expect(id, old.id);
    expect(await helper.getChatSummary(id), isNull);
    await TrashStore.restore(item);
    final results = (await helper.getChatSummaries(
      a.room,
    )).where((s) => s.endPinMessageId == old.endPinMessageId);
    expect(results.single.summaryContent, 'new summary');
    expect(results.single.createdAt, old.createdAt);
  });

  test('a trashed room retains agent results but not request logs', () async {
    await db.update(
      'agent_entries',
      {'entry_type': AgentEntryType.character.name},
      where: 'id=?',
      whereArgs: [a.agent],
    );
    final room = await trash(TrashKind.room, a.room);
    final agent =
        (await helper.getAgentEntryByName(
          a.room,
          'agent',
          AgentEntryType.character,
          forMerge: true,
        ))!;
    await helper.updateAgentEntry(agent.copyWith(data: {'result': 'late'}));
    await helper.createAgentEntry(agent.copyWith(name: 'additional'));
    await helper.createChatLog(
      ChatLog(
        timestamp: DateTime.now(),
        type: 'ai',
        request: 'sample',
        response: 'result',
        chatRoomId: a.room,
        characterId: a.character,
      ),
    );
    expect(await helper.getAgentEntries(a.room), isEmpty);
    expect(
      await helper.getAgentEntryByName(
        a.room,
        'agent',
        AgentEntryType.character,
      ),
      isNull,
    );
    await TrashStore.restore(room);
    final entries = await helper.getAgentEntries(a.room);
    expect(entries, hasLength(2));
    expect(
      entries.firstWhere((entry) => entry.id == a.agent).data['result'],
      'late',
    );
    expect(await roomRows(db, 'chat_logs', a.room), isEmpty);
  });

  test(
    'a comment arriving after restore appears once on the live post',
    () async {
      final post = await trash(TrashKind.post, a.post);
      await TrashStore.restore(post);
      final result = await CommunityStore(a.room).publish(
        replyTo: a.post,
        comments: [
          CommunityComment(
            postId: a.post,
            author: 'writer',
            time: DateTime.now(),
            content: 'late comment',
          ),
        ],
      );
      final live = (await helper.readCommunityPosts(a.room)).single;
      expect(live.comments.map((c) => c.content), ['content', 'late comment']);
      expect(live.comments.last.id, result.comments.single);
      expect(await db.query('trash_community_comments'), isEmpty);
    },
  );

  test('purging a room prevents orphan replies and their logs', () async {
    final room = await trash(TrashKind.room, a.room);
    await TrashStore.remove(room);
    await helper.createChatLog(
      ChatLog(
        timestamp: DateTime.now(),
        type: 'ai',
        request: 'sample',
        response: 'result',
        chatRoomId: a.room,
      ),
    );
    await expectLater(
      helper.saveGeneratedReply(
        ChatMessage(
          chatRoomId: a.room,
          role: MessageRole.assistant,
          content: 'late reply',
        ),
        userId: a.messages.last,
        pinInterval: null,
      ),
      throwsStateError,
    );
    for (final table in ['chat_logs', 'chat_messages', 'trash_chat_messages']) {
      expect(await roomRows(db, table, a.room), isEmpty);
    }
  });

  test('permanent removal leaves no parent for a late comment', () async {
    final post = (await helper.readCommunityPosts(a.room)).single;
    final item = await trash(TrashKind.post, a.post);
    await TrashStore.remove(item);
    await expectLater(
      CommunityStore(a.room).publish(replyTo: a.post, comments: post.comments),
      throwsStateError,
    );
    expect(await helper.readCommunityPosts(a.room), isEmpty);
    expect(await db.query('trash_community_comments'), isEmpty);
  });
}
