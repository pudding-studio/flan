import 'package:flan/database/database_helper.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/chat_room.dart';
import 'package:flan/models/chat/branch_tree.dart';
import 'package:flan/services/chat_branch_service.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  late Database db;
  late ChatFixture chat;
  late ChatRoom source;
  late List<ChatMessage> messages;

  setUp(() async {
    db = await helper.database;
    chat = await seedChat(db, '첫 [방].?');
    source = (await helper.readChatRoom(chat.room))!;
    messages = await helper.readChatMessagesByChatRoom(chat.room);
  });

  Future<int> branch(int index) => ChatBranchService.instance.createBranch(
    source: source,
    messages: messages,
    metadataMap: {},
    branchAtIndex: index,
  );

  test(
    'the chosen message is included, later summaries are excluded, and links are rewired',
    () async {
      final original = messages[1];
      messages[1] = original.copyWith(
        versions: [
          ChatMessageVersion(
            content: 'v1',
            tokenCount: 7,
            createdAt: original.createdAt,
          ),
          ChatMessageVersion(
            content: original.content,
            tokenCount: 11,
            createdAt: original.createdAt,
          ),
        ],
        versionIndex: 1,
      );
      await helper.updateChatMessage(messages[1]);
      final id = await branch(1);
      final copy = (await helper.readChatRoom(id))!;
      expect(copy.showImages, isFalse);
      expect(copy.totalTokenCount, 21);
      expect(copy.memo, source.memo);
      expect(copy.selectedModelId, 'test-model');
      final copies = await helper.readChatMessagesByChatRoom(id);
      expect(copies, hasLength(2));
      expect(copies.last.versions.first.content, 'v1');
      expect(copies.last.versionIndex, 1);
      expect(copies.last.usageMetadata!.totalTokenCount, 100);
      expect(copies.last.emotion, 'joy');
      final metadata = await roomRows(db, 'chat_message_metadata', id);
      expect(
        metadata.map((row) => row['chat_message_id']),
        copies.map((m) => m.id),
      );
      expect(metadata.map((row) => row['agent_summarized']), [1, 0]);
      final summaries = await roomRows(db, 'chat_summaries', id);
      expect(summaries.map((s) => s['start_pin_message_id']), [
        0,
        copies.first.id,
      ]);
      expect(
        summaries.map((s) => s['end_pin_message_id']),
        copies.map((m) => m.id),
      );
      final agent = (await roomRows(db, 'agent_entries', id)).single['id'];
      expect(agent, isNot(chat.agent));
      expect(
        (await roomRows(db, 'news_articles', id)).single['agent_entry_id'],
        agent,
      );
      final post = (await roomRows(db, 'community_posts', id)).single;
      expect(post['favorite_used'], 1);
      expect(
        (await db.query(
          'community_comments',
          where: 'post_id = ?',
          whereArgs: [post['id']],
        )).single['content'],
        'content',
      );
      expect(await roomRows(db, 'diary_entries', id), hasLength(1));
      expect(await roomRows(db, 'auto_summary_settings', id), hasLength(1));
      expect(await roomRows(db, 'chat_logs', id), isEmpty);
      expect(await helper.readChatMessagesByChatRoom(chat.room), hasLength(3));
    },
  );

  test('errors copying the very last comment leave no partial room', () async {
    await db.execute(
      "CREATE TRIGGER reject_comment BEFORE INSERT ON community_comments BEGIN SELECT RAISE(ABORT, 'test'); END",
    );
    await expectLater(branch(2), throwsA(isA<DatabaseException>()));
    expect(await db.query('chat_rooms'), hasLength(1));
    for (final table in roomChildren) {
      expect(
        await db.query(table),
        await roomRows(db, table, chat.room),
        reason: table,
      );
    }
  });

  test('invalid bounds and an outdated message list create no room', () async {
    await expectLater(branch(-1), throwsRangeError);
    await expectLater(branch(3), throwsRangeError);
    await helper.deleteChatMessage(chat.messages.first);
    await expectLater(branch(1), throwsStateError);
    expect(await db.query('chat_rooms'), hasLength(1));
  });

  test('simultaneous first and last branches get distinct names', () async {
    final ids = await Future.wait([branch(0), branch(2)]);
    final first = (await helper.readChatRoom(ids.first))!;
    final last = (await helper.readChatRoom(ids.last))!;
    expect({first.name, last.name}, {'첫 [방].?(1)', '첫 [방].?(2)'});
    expect(first.totalTokenCount, 10);
    expect(last.totalTokenCount, 33);
    expect(
      await ChatBranchService.instance.generateBranchName(first),
      '첫 [방].?(3)',
    );
  });
  test('record the parent and fork, excluding unsent SNS drafts', () async {
    await db.update('chat_rooms', {'community_draft': 'private text'});
    await db.update('community_posts', {'community_draft': 'private reply'});
    final first = await branch(1);
    final child = (await helper.readChatRoom(first))!;
    expect(child.branchParentId, chat.room);
    expect(child.branchMessageId, messages[1].id);
    expect(child.branchPosition, 2);
    expect(
      (await db.query(
        'chat_rooms',
        where: 'id = ?',
        whereArgs: [first],
      )).single['community_draft'],
      isNull,
    );
    expect(
      (await roomRows(db, 'community_posts', first)).first['community_draft'],
      isNull,
    );
    final second = await ChatBranchService.instance.createBranch(
      source: child,
      messages: await helper.readChatMessagesByChatRoom(first),
      metadataMap: {},
      branchAtIndex: 0,
    );
    await helper.updateChatRoom(source.copyWith(name: 'Renamed'));
    Future<List<BranchLine>> tree() async =>
        (await ChatBranchService.instance.tree(
          characterId: chat.character,
        )).visible();
    final nodes = await tree();
    expect(nodes[1].parent!.name, 'Renamed');
    expect(nodes[2].depth, 2);
    expect(nodes[2].room.id, second);
    expect(nodes[1].room.hasSource, isTrue);
    final snapshot = await WebBackupService().exportToBytes();
    await db.delete(
      'chat_messages',
      where: 'id = ?',
      whereArgs: [child.branchMessageId],
    );
    expect((await tree())[1].room.hasSource, isFalse);
    await helper.deleteChatRoom(chat.room);
    await helper.updateChatRoom(child.copyWith(name: 'Still here'));
    final detached = await tree();
    expect(detached[0].detached, isTrue);
    expect(detached[0].room.parent, isNull);
    expect(detached[1].parent!.id, first);
    expect(await helper.readChatMessagesByChatRoom(first), hasLength(2));
    await WebBackupService().restoreFromBytes(snapshot);
    expect((await tree())[2].depth, 2);
    expect((await tree())[1].room.hasSource, isTrue);
  });

  test(
    'old rooms migrate as roots without inferring parentage from names',
    () async {
      for (final column in [
        'branch_parent_id',
        'branch_message_id',
        'branch_position',
      ]) {
        await db.execute('ALTER TABLE chat_rooms DROP COLUMN $column');
      }
      await db.setVersion(68);
      await helper.reopenDatabase();
      final line = (await ChatBranchService.instance.tree()).visible().single;
      expect(line.parent, isNull);
      expect(line.detached, isFalse);
      final id = await branch(0);
      expect((await helper.readChatRoom(id))!.branchPosition, 1);
    },
  );
}
