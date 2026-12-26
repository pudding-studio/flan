import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/models/chat/chat_log.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/services/ai_service.dart';
import 'package:flan/services/backup/web_backup_service.dart';
import 'package:flan/utils/log_redaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  useTestDatabase();
  final helper = DatabaseHelper.instance;
  const secret = 'synthetic-test-credential';

  test(
    'redaction removes credentials without changing the outgoing request',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('api_key_google', secret);
      await prefs.setString(
        'custom_providers',
        jsonEncode([
          {'id': 'test', 'name': 'custom', 'apiKey': secret},
        ]),
      );
      var sent = false;
      await expectLater(
        http.runWithClient(
          () => AiService().sendMessage(
            systemPrompt: 'test',
            contents: const [],
            model: UnifiedModel.fromChatModel(ChatModel.geminiCarbon4),
          ),
          () => MockClient((request) async {
            sent = request.url.queryParameters['key'] == secret;
            return http.Response('Invalid key $secret in ${request.url}', 400);
          }),
        ),
        throwsA(predicate((error) => !error.toString().contains(secret))),
      );
      expect(sent, isTrue);
      final rows = await (await helper.database).query('chat_logs');
      expect(rows, hasLength(1));
      expect(rows.single['request'], contains('generateContent'));
      expect(rows.single['response'], contains('400'));
      expect(rows.toString(), isNot(contains(secret)));
      expect(
        utf8.decode(await WebBackupService().exportToBytes()),
        isNot(contains(secret)),
      );
    },
  );

  test('header and query values are removed including short credentials', () {
    const uri = 'https://user:pass@example.org/api?alt=x&key=$secret';
    final request = LogRedaction.request(Uri.parse(uri), {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $secret',
      'X-Api-Key': 'short',
    }, '{"prompt":"hello"}');
    expect(request, contains('https://example.org/api'));
    expect(request, isNot(contains('user:pass')));
    expect(request, isNot(contains(secret)));
    expect(request, isNot(contains('short')));
    expect(request, contains('application/json'));
    expect(request, contains('hello'));
  });

  test('v61 logs upgrade in batches without altering Unicode prompts', () async {
    final raw = await helper.database;
    final body = '가🌸' * 3000;
    const prefix =
        'POST https://example.org?alt=sse&key=$secret\n\nAuthorization: Bearer $secret\nX-API-Key: $secret\n\n';
    final batch = raw.batch();
    for (int i = 0; i < 35; i++) {
      batch.insert('chat_logs', {
        'timestamp': DateTime.now().toIso8601String(),
        'type': 'test',
        'request': '$prefix$body',
        'response': 'Error: https://example.org?key=$secret',
      });
    }
    await batch.commit(noResult: true);
    expect((await helper.readChatLog(1))!.request, isNot(contains(secret)));
    await raw.execute('PRAGMA user_version = 61');
    await helper.closeDatabase();
    final saved = await (await helper.database).query('chat_logs');
    expect(saved, hasLength(35));
    for (final row in saved) {
      expect(row['request'], endsWith(body));
      expect(row['response'], isNot(contains(secret)));
      expect(row['request'], isNot(contains(secret)));
      expect(ChatLog.fromMap(row).request, row['request']);
    }
  });
}
