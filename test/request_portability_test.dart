import 'dart:async';
import 'dart:convert';

import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/models/prompt/auxiliary_catalog.dart';
import 'package:flan/models/prompt/auxiliary_history.dart';
import 'package:flan/models/prompt/auxiliary_prompt.dart';
import 'package:flan/services/ai_requests.dart';
import 'package:flan/services/ai_service.dart';
import 'package:flan/services/auxiliary_preset_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'abort reaches the HTTP client and a late response is discarded',
    () async {
      final ai = AiService();
      final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
      SharedPreferences.setMockInitialValues({'api_key_openai': 'test'});
      final started = Completer<void>();
      final release = Completer<void>();
      final abort = Completer<void>();
      final finished = Completer<void>();
      await http.runWithClient(
        () async {
          final result = ai.sendMessage(
            systemPrompt: '분기',
            contents: const [],
            model: model,
          );
          await started.future;
          final rejected = expectLater(
            result,
            throwsA(isA<RequestCancelled>()),
          );
          AiRequests.instance.active.single.cancel();
          await rejected;
          await abort.future;
          release.complete();
          await finished.future;
          expect(AiRequests.instance.active, isEmpty);
        },
        () => MockClient.streaming((request, body) async {
          (request as http.AbortableRequest).abortTrigger!.then(
            (_) => abort.complete(),
          );
          started.complete();
          await release.future;
          finished.complete();
          return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
        }),
      );
    },
  );

  test(
    'Unicode preset transfer loses local IDs and keeps generation settings',
    () {
      final original = AuxiliaryPrompt(
        id: 100,
        key: AuxiliaryPromptKey.diaryGenerate,
        contentNative: '일기 🌿',
        contentEnglish: 'Dear diary',
        useEnglish: false,
        updatedAt: DateTime.utc(2026),
        generation: const AuxiliaryGeneration(
          temperature: 0.25,
          maxOutputTokens: 1536,
        ),
        additionalMessages: const [
          AuxiliaryPromptMessage(
            role: AuxiliaryPromptRole.assistant,
            contentNative: '日記',
          ),
        ],
      );
      final catalog = AuxiliaryCatalog.fromRow(original.toMap());
      final id = catalog.add('테스트', original.copyWith(contentNative: '새 버전'));
      catalog.assign(id, characterId: 23);
      final row = {...original.toMap(), 'catalog': catalog.encode()};
      final history = AuxiliaryHistory.fromRow(row, catalog);
      history.remember(id, original, catalog.prompt(id));
      row['revisions'] = history.encode();
      AuxiliaryHistory.validateBackup(row);
      final selection = AuxiliaryCatalog.fromRow(row).resolve(23);
      final file = AuxiliaryPresetTransfer.encode('시험', selection);
      final imported = AuxiliaryPresetTransfer.decode(file, original.key);
      expect(imported.prompt.id, isNull);
      expect(imported.prompt.contentNative, '새 버전');
      expect(imported.prompt.generation.maxOutputTokens, 1536);
      expect(imported.prompt.messages.last.contentNative, '日記');
      expect(utf8.decode(file), isNot(contains('일기 🌿')));
      expect(utf8.decode(file), isNot(contains('assignments')));
      expect(
        AuxiliaryHistory.fromRow(
          row,
          catalog,
        ).versions(id).single.contentNative,
        '일기 🌿',
      );
    },
  );
}
