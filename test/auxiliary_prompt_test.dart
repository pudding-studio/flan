import 'dart:convert';
import 'dart:io';

import 'package:flan/database/database_helper.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flan/services/backup/native_backup_service.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  final service = AuxiliaryPromptService.instance;
  const key = AuxiliaryPromptKey.snsPostReplies;

  Future<AuxiliaryPrompt> custom([AuxiliaryPromptKey target = key]) =>
      service.upsert(
        key: target,
        role: AuxiliaryPromptRole.user,
        contentNative: '게시글 🌏',
        contentEnglish: 'Post',
        useEnglish: true,
        additionalMessages: const [
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.assistant,
            contentNative: '댓글',
          ),
          AuxiliaryPromptMessage(contentNative: '規則', contentEnglish: 'rules'),
        ],
      );

  test(
    'new prompts and explicit resets follow the app language without changing existing rows',
    () async {
      final prefs = await SharedPreferences.getInstance();
      const path = 'assets/defaults/community_prompts/post_replies';
      await prefs.setString('app_locale', 'ko');
      await prefs.setString('ai_response_locale', 'ja');
      final korean = await service.get(key);
      expect(
        korean.contentNative,
        await rootBundle.loadString('${path}_ko.txt'),
      );
      expect(
        korean.contentEnglish,
        await rootBundle.loadString('${path}_en.txt'),
      );
      await prefs.setString('app_locale', 'ja');
      expect((await service.get(key)).toMap(), korean.toMap());
      final japanese = await service.resetToDefaults(key);
      expect(
        japanese.contentNative,
        await rootBundle.loadString('${path}_ja.txt'),
      );
      expect(japanese.contentEnglish, korean.contentEnglish);
      await prefs.setString('app_locale', 'en');
      await service.resetAllToDefaults();
      expect((await service.get(key)).contentNative, korean.contentEnglish);
    },
  );

  test(
    'all bundled prompts seed once, save independently and reset to System',
    () async {
      await helper.database;
      for (final target in AuxiliaryPromptKey.values) {
        final reads = await Future.wait([
          service.get(target),
          service.get(target),
        ]);
        final first = reads.first;
        expect(reads.last.id, first.id);
        expect(first.messages.single.role, AuxiliaryPromptRole.system);
        expect(first.contentNative, isNotEmpty, reason: target.name);
        expect(first.contentEnglish, isNotEmpty, reason: target.name);
        expect((await custom(target)).id, first.id);
      }
      await helper.reopenDatabase();
      for (final target in AuxiliaryPromptKey.values) {
        final request = await service.prepare(target);
        expect(request.systemPrompt, 'rules');
        expect(request.withUser('actual').map((m) => m['parts'][0]['text']), [
          'Post',
          '댓글',
          'actual',
        ]);
        final reset = await service.resetToDefaults(target);
        expect(reset.messages.single.role, AuxiliaryPromptRole.system);
        expect(reset.useEnglish, isFalse);
      }
      final rows = await (await helper.database).query('auxiliary_prompts');
      expect(rows.length, AuxiliaryPromptKey.values.length);
    },
  );

  test(
    'schema 63 upgrade keeps user text, language, timestamp and row id',
    () async {
      final saved = await custom();
      final db = await helper.database;
      await db.execute('ALTER TABLE auxiliary_prompts DROP COLUMN role');
      await db.execute(
        'ALTER TABLE auxiliary_prompts DROP COLUMN additional_messages',
      );
      for (final field in ['generation', 'catalog', 'revisions']) {
        await db.execute('ALTER TABLE auxiliary_prompts DROP COLUMN $field');
      }
      await db.setVersion(63);
      await helper.reopenDatabase();
      final read = await service.get(key);
      expect(
        read.toMap(),
        saved
            .copyWith(role: AuxiliaryPromptRole.system, additionalMessages: [])
            .toMap(),
      );
      expect((await service.prepare(key)).systemPrompt, 'Post');
      expect((await custom()).id, saved.id);
    },
  );

  test('a failed reset-all leaves every edited prompt intact', () async {
    final first = await custom(AuxiliaryPromptKey.flanAgentSystem);
    final saved = await custom();
    final db = await helper.database;
    await db.execute("""
      CREATE TRIGGER fail_reset BEFORE UPDATE ON auxiliary_prompts
      WHEN OLD.prompt_key = '${key.storageKey}'
      BEGIN SELECT RAISE(ABORT, 'failed reset'); END;
    """);
    await expectLater(
      service.resetAllToDefaults(),
      throwsA(isA<DatabaseException>()),
    );
    expect((await service.get(first.key)).toMap(), first.toMap());
    expect((await service.get(key)).toMap(), saved.toMap());
    await db.execute('DROP TRIGGER fail_reset');
    await service.resetAllToDefaults();
    for (final target in AuxiliaryPromptKey.values) {
      expect(
        (await service.get(target)).messages.single.role,
        AuxiliaryPromptRole.system,
      );
    }
  });

  test(
    'native ZIP restore immediately replaces the active message sequence',
    () async {
      final root = await Directory(await getDatabasesPath()).createTemp('aux-');
      final native = NativeBackupService(root);
      final zip = File('${root.path}/prompt.zip');
      final saved = await custom();
      await native.exportZip(await root.createTemp(), zip.path);
      await service.resetToDefaults(key);
      expect((await service.get(key)).messages, hasLength(1));
      expect(
        await native.restore(
          source: zip.path,
          zipped: true,
          confirm: (_) async => true,
        ),
        isTrue,
      );
      expect((await service.get(key)).toMap(), saved.toMap());
    },
  );

  test(
    'native restore rejects invalid message data before replacing edits',
    () async {
      final root = await Directory(await getDatabasesPath()).createTemp('aux-');
      final native = NativeBackupService(root);
      final zip = File('${root.path}/broken.zip');
      await custom();
      await (await helper.database).update('auxiliary_prompts', {
        'additional_messages': '[{}]',
      });
      await native.exportZip(await root.createTemp(), zip.path);
      final saved = await custom();
      await expectLater(
        native.restore(
          source: zip.path,
          zipped: true,
          confirm: (_) async => true,
        ),
        throwsFormatException,
      );
      expect((await service.get(key)).toMap(), saved.toMap());
    },
  );

  test(
    'web backup round trip, rollback on corrupt roles and legacy restore',
    () async {
      final web = WebBackupService();
      final saved = await custom();
      final snapshot = await web.exportToBytes();
      final edited = await service.resetToDefaults(key);

      Uint8List change(void Function(dynamic data, dynamic row) mutate) {
        final data = jsonDecode(utf8.decode(snapshot));
        mutate(data, data['tables']['auxiliary_prompts'].single);
        return Uint8List.fromList(utf8.encode(jsonEncode(data)));
      }

      for (final broken in <void Function(dynamic data, dynamic row)>[
        (_, row) => row['role'] = 'other',
        (_, row) => row['revisions'] = '{"3":[]}',
        (_, row) =>
            row['catalog'] =
                '{"next":2,"presets":[],"selected":1,"assignments":{}}',
        (_, row) => row['generation'] = '{"temperature":10}',
        (_, row) => row['additional_messages'] = '{"invalid":true}',
        (_, row) => row['additional_messages'] = '[{"role":"other"}]',
      ]) {
        await expectLater(
          web.restoreFromBytes(change(broken)),
          throwsFormatException,
        );
        expect((await service.get(key)).toMap(), edited.toMap());
      }
      await web.restoreFromBytes(snapshot);
      expect((await service.get(key)).toMap(), saved.toMap());
      final legacy = change((data, row) {
        data['schema_version'] = 63;
        row.remove('revisions');
        row.remove('catalog');
        row.remove('generation');
        row.remove('role');
        row.remove('additional_messages');
      });
      await web.restoreFromBytes(legacy);
      expect(
        (await service.get(key)).toMap(),
        saved
            .copyWith(role: AuxiliaryPromptRole.system, additionalMessages: [])
            .toMap(),
      );
    },
  );
}
