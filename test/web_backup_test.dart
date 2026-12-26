import 'dart:convert';
import 'dart:typed_data';

import 'package:flan/database/database_helper.dart';
import 'package:flan/models/character/character.dart';
import 'package:flan/models/character/cover_image.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  final backups = WebBackupService();
  late SharedPreferences prefs;
  late Uint8List snapshot;
  late int id;

  setUp(() async {
    prefs = await SharedPreferences.getInstance();
    await prefs.setString('sub_model', 'vertexGeminiArgon4');
    await prefs.setString('api_key_google', 'local-test-key');
    await prefs.setString(
      'custom_models',
      jsonEncode([
        {
          'id': '1',
          'displayName': 'custom',
          'modelId': 'test',
          'apiKey': 'private-value',
        },
      ]),
    );
    id = await helper.createCharacter(Character(name: '테스트'));
    await helper.createCoverImage(
      CoverImage(
        characterId: id,
        name: '사진',
        order: 1,
        imageData: Uint8List.fromList([1, 127, 255]),
      ),
    );
    snapshot = await backups.exportToBytes();
    await (await helper.database).update('characters', {'name': '나중'});
    await prefs.setString('sub_model', 'gpt63Astra');
  });

  Uint8List change(void Function(Map<String, dynamic> data) mutate) {
    final data = jsonDecode(utf8.decode(snapshot)) as Map<String, dynamic>;
    mutate(data);
    return Uint8List.fromList(utf8.encode(jsonEncode(data)));
  }

  test(
    'confirmation uses the creation date and cancellation preserves current data',
    () async {
      final date = jsonDecode(utf8.decode(snapshot))['created_at'];
      final before = await helper.readCharacter(id);
      final result = await backups.restoreWithConfirmation(
        snapshot,
        confirm: (timestamp) async {
          expect(timestamp, date);
          return false;
        },
      );
      expect(result, isNull);
      expect((await helper.readCharacter(id))?.name, before?.name);
    },
  );

  test('full snapshot restores images and settings without API keys', () async {
    expect(utf8.decode(snapshot), isNot(contains('private-value')));
    expect(utf8.decode(snapshot), isNot(contains('local-test-key')));
    final result = await backups.restoreFromBytes(
      change((data) {
        data['preferences']['api_key_google'] = 'other-value';
      }),
    );
    expect(result.hasSchemaMismatch, isFalse);
    expect(prefs.getString('api_key_google'), 'local-test-key');
    expect(prefs.getString('sub_model'), 'vertexGeminiArgon4');
    expect((await helper.readCharacter(id))?.name, '테스트');
    final rows = await (await helper.database).query('cover_images');
    expect(rows.single['image_data'], [1, 127, 255]);
  });

  test(
    'invalid preferences, missing tables, wrong versions, corrupt images and duplicates roll back',
    () async {
      for (final broken in <void Function(Map<String, dynamic>)>[
        (d) => d['format_version'] = 99,
        (d) => d['schema_version'] = DatabaseHelper.schemaVersion + 1,
        (d) => d['tables'].remove('chat_messages'),
        (d) => d['tables'] = {},
        (d) => d['preferences']['chat_model'] = false,
        (d) => d['preferences']['custom_models'] = '{}',
        (d) => d['tables']['cover_images'][0]['image_data'] = {'__b64__': '!'},
        (d) => d['tables']['characters'][0]['name'] = 12,
        (d) => d['tables']['cover_images'].add(d['tables']['cover_images'][0]),
        (d) => d['created_at'] = 12,
      ]) {
        await expectLater(
          backups.restoreFromBytes(change(broken)),
          throwsFormatException,
        );
        expect((await helper.readCharacter(id))?.name, '나중');
        expect(prefs.getString('sub_model'), 'gpt63Astra');
      }
    },
  );

  test(
    'old snapshots can omit auxiliary prompts and summary markers',
    () async {
      final result = await backups.restoreFromBytes(
        change((d) {
          d['schema_version'] = 57;
          d['tables'].remove('auxiliary_prompts');
          d['tables']['chat_message_metadata'] = [
            {
              'id': 1,
              'chat_message_id': 1,
              'chat_room_id': 1,
              'is_pinned': 1,
              'created_at': DateTime.now().toIso8601String(),
            },
          ];
        }),
      );
      expect(result.hasSchemaMismatch, isTrue);
      final rows = await (await helper.database).query('chat_message_metadata');
      expect(rows.single['agent_summarized'], 1);
    },
  );

  test('a late failure rolls back all earlier batches', () async {
    final corrupt = change((d) {
      final rows = d['tables']['characters'] as List;
      for (var i = 2; i <= 270; i++) {
        rows.add({...rows.first as Map, 'id': i});
      }
      rows.add(rows.first);
    });
    await expectLater(backups.restoreFromBytes(corrupt), throwsFormatException);
    final rows = await (await helper.database).query('characters');
    expect(rows.single['name'], '나중');
  });
}
