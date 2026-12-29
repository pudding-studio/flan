import 'dart:convert';
import 'dart:typed_data';

import 'package:flan/database/database_helper.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/models/prompt/shared_prompt.dart';
import 'package:flan/services/auxiliary_preset_transfer.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/services/prompt_output_format.dart';
import 'package:flan/services/shared_prompt_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

import 'test_database.dart';

const feed = AuxiliaryPromptKey.snsGenerate;
const reply = AuxiliaryPromptKey.snsCommentReplies;
const news = AuxiliaryPromptKey.newsGenerate;
const _msg = AuxiliaryPromptMessage.new;

SharedPrompt _template({
  int? id,
  String name = 'Daily',
  String body = 'Rules',
}) => SharedPrompt(
  id: id,
  name: name,
  messages: [
    _msg(
      contentNative: '$body {{format}} end {{output_language}}',
      contentEnglish: 'EN $body {{format}}!',
    ),
    _msg(role: AuxiliaryPromptRole.user, contentNative: '{{user}}'),
    _msg(role: AuxiliaryPromptRole.assistant, contentNative: 'OK'),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final service = AuxiliaryPromptService.instance;
  final db = DatabaseHelper.instance;

  test('format occurs once in each effective language, including fallback', () {
    for (final text in ['no slot', '{{format}} {{format}}']) {
      expect(
        SharedPrompt(name: 'a', messages: [_msg(contentNative: text)]).valid,
        isFalse,
      );
    }
    expect(
      SharedPrompt(
        name: 'a',
        messages: [
          _msg(contentNative: '{{format}}'),
          _msg(contentEnglish: '{{format}}'),
        ],
      ).valid,
      isFalse,
    );
    expect(
      SharedPrompt(
        name: 'a',
        messages: [_msg(contentNative: 'before {{format}} after')],
      ).valid,
      isTrue,
    );
    expect(const SharedPromptLink(1, '{{format}}', '').valid, isFalse);
    expect(const SharedPromptLink(1, '   ', '').valid, isFalse);
  });

  test(
    'all six chat content formats are independent, other sections stay separate',
    () async {
      const markers = {
        feed: '[Post]',
        AuxiliaryPromptKey.snsPostReplies: '[Comment]',
        reply: '[Comment]',
        news: '[Article]',
        AuxiliaryPromptKey.newsEventGenerate: '[Article]',
        AuxiliaryPromptKey.diaryGenerate: '[Diary]',
      };
      final id = await SharedPromptService.save(_template());
      for (final key in AuxiliaryPromptKey.values) {
        final local = await service.get(key);
        expect(key.supportsShared, markers.containsKey(key));
        if (!key.supportsShared) {
          await expectLater(
            SharedPromptService.link(local, id),
            throwsArgumentError,
          );
          continue;
        }
        final link = await SharedPromptService.link(local, id);
        final marker = markers[key]!;
        expect(link.native, contains(marker));
        expect(link.english, contains(marker));
        final template = SharedPromptService.template(
          local.messages,
          await PromptOutputFormat.auxiliary(key),
        );
        expect(SharedPrompt(name: 'a', messages: template).valid, isTrue);
        expect(
          template.map((m) => m.contentNative).join(),
          isNot(contains(marker)),
        );
        await service.save(local.withShared(link));
        final result = await service.prepare(
          key,
          variables: const {'user': '{{format}}', 'output_language': 'FR'},
        );
        expect(result.systemPrompt, startsWith('Rules '));
        expect(marker.allMatches(result.systemPrompt), hasLength(1));
        expect(result.systemPrompt, endsWith(' end FR'));
        expect(result.withUser('typed').map((m) => m['parts'][0]['text']), [
          '{{format}}',
          'OK',
          'typed',
        ]);
        expect(
          (await service.catalog(key)).base.contentNative,
          local.contentNative,
        );
      }
    },
  );

  test(
    'shared edits propagate only to linked presets, parameters and roles remain local',
    () async {
      final a = await SharedPromptService.save(_template());
      final b = await SharedPromptService.save(
        _template(name: 'Other', body: 'Old'),
      );
      final original = await service.get(feed);
      const params = AuxiliaryGeneration(
        modelId: 'custom:abc',
        temperature: .5,
        topP: .8,
        topK: 44,
        presencePenalty: -.4,
        frequencyPenalty: 1.3,
        maxOutputTokens: 544,
      );
      await service.save(
        original
            .copyWith(generation: params)
            .withShared(SharedPromptLink(a, 'POST', 'Post')),
      );
      await service.save(
        (await service.get(news))
            .copyWith(
              useEnglish: true,
              generation: const AuxiliaryGeneration(topK: 22),
            )
            .withShared(SharedPromptLink(a, '기사', 'Article')),
      );
      await service.save(
        (await service.get(
          reply,
        )).withShared(SharedPromptLink(b, 'COMMENT', 'Comment')),
      );
      await SharedPromptService.save(
        _template(id: a, name: 'Renamed', body: 'Updated'),
      );
      await db.closeDatabase();
      final post = await service.get(feed);
      expect(post.contentNative, 'Updated POST end {{output_language}}');
      expect((await service.prepare(news)).systemPrompt, 'EN Updated Article!');
      expect(
        (await service.prepare(reply)).systemPrompt,
        startsWith('Old COMMENT'),
      );
      expect((await service.prepare(news)).generation.parameters()!.toJson(), {
        'topK': 22,
      });
      expect(post.generation.toJson(), params.toJson());
      expect(post.generation.parameters()!.topK, 44);
      expect(post.generation.parameters()!.frequencyPenalty, 1.3);
      expect(post.generation.parameters()!.presencePenalty, -.4);
      expect(post.generation.parameters()!.topP, .8);
      final exported = AuxiliaryPresetTransfer.encode('portable', post);
      expect(utf8.decode(exported), isNot(contains('shared_prompt')));
      final imported = AuxiliaryPresetTransfer.decode(exported, feed).prompt;
      expect(imported.contentNative, post.contentNative);
      expect(imported.shared, isNull);
      expect(await SharedPromptService.remove(a), isFalse);
      await service.save((await service.catalog(feed)).base.withShared(null));
      expect((await service.get(feed)).contentNative, original.contentNative);
      expect((await db.readPromptHistory(feed, 0)).first.shared?.id, a);
      await service.resetAllToDefaults();
      expect(await SharedPromptService.remove(a), isTrue);
      expect(
        (await service.get(news)).contentNative,
        isNot(contains('Updated')),
      );
    },
  );

  test(
    'character selection creates one local variant and restores inheritance',
    () async {
      final id = await SharedPromptService.save(_template());
      final first = await service.get(feed);
      await service.assignShared(feed, 1, id);
      await service.assignShared(feed, 2, id);
      final c = await service.catalog(feed);
      expect(c.named.length, 1);
      expect(c.assignments[1], c.assignments[2]);
      expect(
        (await service.get(feed, characterId: 1)).contentNative,
        startsWith('Rules '),
      );
      expect(
        (await service.get(feed, characterId: 3)).contentNative,
        first.contentNative,
      );
      expect(await SharedPromptService.remove(id), isFalse);
      await service.edit(feed, (c) => c.assign(null, characterId: 1));
      expect(
        (await service.get(feed, characterId: 1)).contentNative,
        first.contentNative,
      );
      expect(
        (await service.get(feed, characterId: 2)).contentNative,
        startsWith('Rules '),
      );
    },
  );

  test(
    'schema 73 upgrades and a web restore keeps links and validates slots',
    () async {
      final local = await service.get(feed);
      final storage = await db.database;
      await storage.execute(
        'ALTER TABLE auxiliary_prompts DROP COLUMN shared_prompt',
      );
      await storage.execute('DROP TABLE shared_prompts');
      await storage.setVersion(73);
      await db.closeDatabase();
      expect((await service.get(feed)).contentNative, local.contentNative);
      final backups = WebBackupService();
      final old = jsonDecode(utf8.decode(await backups.exportToBytes()));
      old['schema_version'] = 73;
      old['tables'].remove('shared_prompts');
      old['tables']['auxiliary_prompts'].single.remove('shared_prompt');
      final id = await SharedPromptService.save(_template());
      await service.save(
        local.withShared(SharedPromptLink(id, 'POST', 'post')),
      );
      final snapshot = await backups.exportToBytes();
      await backups.restoreFromBytes(
        Uint8List.fromList(utf8.encode(jsonEncode(old))),
      );
      expect(await SharedPromptService.all(), isEmpty);
      expect((await service.get(feed)).contentNative, local.contentNative);
      await backups.restoreFromBytes(snapshot);
      expect((await service.get(feed)).contentNative, startsWith('Rules POST'));
      final broken = jsonDecode(utf8.decode(snapshot));
      broken['tables']['shared_prompts'].single['messages'] = '[]';
      await expectLater(
        backups.restoreFromBytes(
          Uint8List.fromList(utf8.encode(jsonEncode(broken))),
        ),
        throwsFormatException,
      );
      expect((await service.get(feed)).contentNative, startsWith('Rules POST'));
    },
  );
}
