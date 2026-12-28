import 'dart:convert';
import 'dart:typed_data';
import 'package:flan/services/auxiliary_preset_transfer.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/database/database_helper.dart';
import 'package:flan/database/trash_store.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/services/auxiliary_prompt_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final db = DatabaseHelper.instance;
  final service = AuxiliaryPromptService.instance;
  const key = AuxiliaryPromptKey.snsGenerate;
  test(
    'restore character assignments without reverting unrelated preset changes',
    () async {
      final a = await seedChat(await db.database, 'A');
      final b = await seedChat(await db.database, 'B');
      final base = await service.get(key);
      final catalog = await service.edit(key, (c) {
        final id = c.add('A', base);
        c.assign(id, characterId: a.character);
      });
      final preset = catalog.assignments[a.character];
      await TrashStore.move(TrashKind.character, [a.character]);
      expect((await service.catalog(key)).assignments, isEmpty);
      await service.edit(key, (c) => c.assign(0, characterId: b.character));
      await TrashStore.restore((await TrashStore.list()).single.id);
      expect((await service.catalog(key)).assignments, {
        a.character: preset,
        b.character: 0,
      });
    },
  );
  test(
    'assignments distinguish inherit, explicit base and named prompts',
    () async {
      final a = await seedChat(await db.database, 'A');
      final b = await seedChat(await db.database, 'B');
      final base = await service.get(key);
      final other = await service.get(AuxiliaryPromptKey.newsGenerate);
      late int id;
      final c = await service.edit(key, (c) {
        id = c.add(
          ' A ',
          base.copyWith(contentNative: 'global', useEnglish: false),
        );
        final alt = c.add(
          'B',
          base.copyWith(contentNative: 'alternative', useEnglish: false),
        );
        c.assign(id);
        c.assign(0, characterId: a.character);
        c.assign(alt, characterId: b.character);
        c.rename(alt, 'Other');
      });
      expect(c.named[id]!.name, 'A');
      expect((await service.get(key)).contentNative, 'global');
      expect(
        (await service.get(key, characterId: a.character)).contentNative,
        base.contentNative,
      );
      expect(
        (await service.prepare(key, characterId: b.character)).systemPrompt,
        'alternative',
      );
      await expectLater(
        service.edit(key, (c) => c.add('a', base)),
        throwsFormatException,
      );
      await expectLater(
        service.edit(key, (c) => c.add('C', other)),
        throwsFormatException,
      );
      await service.save(base.copyWith(contentNative: 'edited'), presetId: id);
      expect((await service.get(key)).contentNative, 'edited');
      expect(
        (await service.get(AuxiliaryPromptKey.newsGenerate)).contentNative,
        other.contentNative,
      );
      await service.edit(key, (c) => c.assign(null, characterId: b.character));
      expect(
        (await service.get(key, characterId: b.character)).contentNative,
        'edited',
      );
      await db.deleteCharacter(a.character);
      expect((await service.catalog(key)).assignments, isEmpty);
      await service.edit(key, (c) {
        c.assign(id, characterId: b.character);
        c.remove(id);
      });
      final remaining = await service.catalog(key);
      expect(remaining.named.values.single.name, 'Other');
      expect(remaining.selected, 0);
      expect(remaining.assignments, isEmpty);
      await expectLater(
        service.save(base, presetId: id),
        throwsFormatException,
      );
    },
  );

  test(
    'concurrent additions survive, reset all deactivates but keeps saved presets',
    () async {
      final base = await service.get(key);
      await Future.wait([
        for (final v in ['A', 'B', 'C'])
          service.edit(key, (c) => c.add(v, base)),
      ]);
      await service.edit(key, (c) {
        c.assign(2);
        c.assign(1, characterId: 1);
      });
      await service.resetAllToDefaults();
      final c = await service.catalog(key);
      expect(c.named.length, 3);
      expect(c.selected, 0);
      expect(c.assignments, isEmpty);
    },
  );
  test('JSON transfer is scoped, bilingual and excludes DB state', () async {
    final source = (await service.get(key)).copyWith(
      contentNative: '안녕',
      contentEnglish: 'hello',
      role: AuxiliaryPromptRole.user,
      generation: const AuxiliaryGeneration(
        modelId: 'custom:local',
        temperature: 0.27,
        maxOutputTokens: 45,
      ),
      additionalMessages: const [
        AuxiliaryPromptMessage(
          role: AuxiliaryPromptRole.assistant,
          contentNative: '답장',
        ),
      ],
    );
    final bytes = AuxiliaryPresetTransfer.encode('한글', source);
    final imported = AuxiliaryPresetTransfer.decode(bytes, key);
    expect(imported.name, '한글');
    expect(imported.prompt.id, isNull);
    expect(imported.prompt.messages.last.role, AuxiliaryPromptRole.assistant);
    expect(imported.prompt.generation.toJson(), source.generation.toJson());
    expect(utf8.decode(bytes), isNot(contains('updated_at')));
    expect(
      AuxiliaryPresetTransfer.encode(imported.name, imported.prompt),
      bytes,
    );
    expect(
      () => AuxiliaryPresetTransfer.decode(
        bytes,
        AuxiliaryPromptKey.snsPostReplies,
      ),
      throwsFormatException,
    );
    for (final patch in [
      {'version': 2},
      {'name': ' '},
      {'messages': []},
      {
        'messages': [
          {'role': 'bad', 'content_native': '', 'content_english': ''},
        ],
      },
      {
        'generation': {'temperature': -0.1},
      },
      {
        'generation': {'maxOutputTokens': 0},
      },
      {
        'generation': {'maxOutputTokens': 2.4},
      },
      {
        'generation': {'model': 3},
      },
    ]) {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      data.addAll(patch);
      expect(
        () => AuxiliaryPresetTransfer.decode(
          Uint8List.fromList(utf8.encode(jsonEncode(data))),
          key,
        ),
        throwsFormatException,
      );
    }
  });

  test('web backup keeps named settings and character assignments', () async {
    final chat = await seedChat(await db.database, 'A');
    final source = (await service.get(key)).copyWith(
      contentNative: 'restored',
      generation: const AuxiliaryGeneration(
        modelId: 'custom:local',
        temperature: 0.27,
        maxOutputTokens: 45,
      ),
    );
    await service.edit(
      key,
      (c) => c.assign(c.add('A', source), characterId: chat.character),
    );
    final backup = WebBackupService();
    final bytes = await backup.exportToBytes();
    await service.edit(key, (c) => c.remove(1));
    await backup.restoreFromBytes(bytes);
    final result = await service.get(key, characterId: chat.character);
    expect(result.generation.toJson(), source.generation.toJson());
    expect(result.contentNative, 'restored');
  });
  test(
    'versions keep roles and settings, ignore identical saves and permit undo after restore',
    () async {
      final base = await service.get(key);
      final v1 = base.copyWith(
        contentNative: 'version 1',
        generation: const AuxiliaryGeneration(temperature: 0.4),
        role: AuxiliaryPromptRole.assistant,
      );
      await service.save(v1);
      await service.save(v1.copyWith(updatedAt: DateTime.now()));
      expect(await db.readPromptHistory(key, 0), hasLength(1));
      await service.resetToDefaults(key);
      final list = await db.readPromptHistory(key, 0);
      expect(list, hasLength(2));
      expect(list.first.role, AuxiliaryPromptRole.assistant);
      expect(list.first.generation.temperature, 0.4);
      await service.save(list.first.copyWith(updatedAt: DateTime.now()));
      expect((await service.get(key)).contentNative, 'version 1');
      expect(
        (await db.readPromptHistory(key, 0)).first.contentNative,
        base.contentNative,
      );
      await service.resetAllToDefaults();
      expect(
        (await db.readPromptHistory(key, 0)).first.contentNative,
        'version 1',
      );
    },
  );

  test(
    'named revisions are isolated, bounded and removed with their preset',
    () async {
      final base = await service.get(key);
      await service.edit(key, (c) => c.add('Copy', base));
      for (var i = 0; i < 32; i++) {
        await service.save(
          base.copyWith(contentNative: 'revision $i'),
          presetId: 1,
        );
      }
      await service.edit(key, (c) => c.rename(1, 'A'));
      expect(await db.readPromptHistory(key, 0), isEmpty);
      final history = await db.readPromptHistory(key, 1);
      expect(history, hasLength(30));
      expect(history.first.contentNative, 'revision 30');
      expect(history.last.contentNative, 'revision 1');
      await service.edit(key, (c) => c.remove(1));
      expect(await db.readPromptHistory(key, 1), isEmpty);
    },
  );
}
