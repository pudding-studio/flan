import 'dart:async';
import 'dart:convert';

import 'package:flan/database/database_helper.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/models/chat/chat_message.dart';
import 'package:flan/models/chat/request_usage.dart';
import 'package:flan/screens/settings/ai_requests_screen.dart';
import 'package:flutter/material.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/services/ai_requests.dart';
import 'package:flan/services/ai_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fixture.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDatabase();
  final model = UnifiedModel.fromChatModel(ChatModel.gpt6Astra);
  final requests = AiRequests.instance;
  Future<AiResponse> send(
    AiService ai, {
    int room = 1,
    void Function(int)? retry,
  }) => ai.sendMessage(
    systemPrompt: 'do not retain',
    contents: const [],
    model: model,
    chatRoomId: room,
    onRetry: retry,
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'api_key_openai': 'fixture',
      'retry_count_openai': 3,
    });
  });
  tearDown(() => expect(requests.active, isEmpty));

  test(
    'stop aborts only the chosen transport, ignores a late success and never retries',
    () async {
      final opened = Completer<void>();
      final release = Completer<void>();
      final closed = Completer<void>();
      final aborted = Completer<void>();
      final ai = AiService();
      var count = 0;
      await http.runWithClient(
        () async {
          final pending = send(ai);
          await opened.future;
          final rejected = expectLater(
            pending,
            throwsA(isA<RequestCancelled>()),
          );
          final unaffected = send(ai, room: 2);
          expect(requests.active, hasLength(2));
          final first = requests.active.firstWhere((r) => r.roomId == 1);
          first.cancel();
          first.cancel();
          await rejected.timeout(const Duration(seconds: 1));
          await aborted.future.timeout(const Duration(seconds: 1));
          release.complete();
          await closed.future;
          expect((await unaffected).text, 'response');
          expect(count, 2);
        },
        () => MockClient.streaming((request, stream) async {
          count++;
          if (count == 1) {
            (request as http.AbortableRequest).abortTrigger!.then(
              (_) => aborted.complete(),
            );
            opened.complete();
            await release.future;
            closed.complete();
          }
          return http.StreamedResponse(
            Stream.value(
              utf8.encode('{"choices":[{"message":{"content":"response"}}]}'),
            ),
            200,
          );
        }),
      );
    },
  );

  test(
    'stop during retry delay ends immediately without another HTTP attempt',
    () async {
      final backoff = Completer<void>();
      final ai = AiService(retryDelay: (_) => const Duration(minutes: 2));
      var count = 0;
      await http.runWithClient(
        () async {
          final pending = send(ai, retry: (_) => backoff.complete());
          await backoff.future.timeout(const Duration(seconds: 4));
          final task = requests.active.single;
          expect(task.retry, 1);
          final rejected = expectLater(
            pending,
            throwsA(isA<RequestCancelled>()),
          );
          task.cancel();
          await rejected.timeout(const Duration(seconds: 1));
          expect(count, 1);
        },
        () => MockClient((_) async {
          count++;
          return http.Response('error', 503);
        }),
      );
    },
  );
  test('cached input, separate reasoning and missing pricing are explicit', () {
    const usage = UsageMetadata(
      promptTokenCount: 100,
      cachedContentTokenCount: 30,
      candidatesTokenCount: 20,
      thoughtsTokenCount: 5,
    );
    final measured = RequestMeasurement(
      elapsedMs: 730,
      success: true,
      usage: usage,
      pricing: const ModelPricing(
        inputPrice: 2,
        cachedInputPrice: 1,
        outputPrice: 4,
        thinkingOutputPrice: 6,
      ),
    );
    expect(measured.input, 100);
    expect(measured.output, 25);
    expect(measured.cost, closeTo(0.000280, 1e-12));
    final unknown = RequestMeasurement(
      elapsedMs: 10,
      success: true,
      pricing: const ModelPricing.zero(),
      usage: usage,
    );
    expect(unknown.cost, isNull);
    expect(unknown.input, 100);
  });

  test(
    'usage groups by feature with each retry counted once and no fabricated costs',
    () async {
      final fixture = await seedChat(
        await DatabaseHelper.instance.database,
        'usage',
      );
      final service = AiService(retryDelay: (_) => Duration.zero);
      var calls = 0;
      await http.runWithClient(
        () async {
          await send(service, room: fixture.room);
          await service.sendMessage(
            systemPrompt: '',
            contents: const [],
            model: model,
            logType: 'news',
          );
        },
        () => MockClient((request) async {
          calls++;
          if (calls == 1) return http.Response('temporary', 503);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'yes'},
                },
              ],
              if (calls == 2)
                'usage': {
                  'prompt_tokens': 70,
                  'completion_tokens': 23,
                  'total_tokens': 93,
                  'prompt_tokens_details': {'cached_tokens': 15},
                },
            }),
            200,
          );
        }),
      );
      final rows = await DatabaseHelper.instance.requestUsage();
      expect(rows, hasLength(2));
      final chat = rows.singleWhere((e) => e.type == 'ai');
      expect(chat.count, 2);
      expect(chat.failures, 1);
      expect(chat.input, 70);
      expect(chat.output, 23);
      expect(
        chat.cost,
        model.pricing.calculateCost(
          promptTokens: 70,
          cachedTokens: 15,
          outputTokens: 23,
        ),
      );
      expect(chat.partial, isTrue);
      expect(chat.meanMs, greaterThanOrEqualTo(0));
      final news = rows.singleWhere((e) => e.type == 'news');
      expect(news.cost, isNull);
      expect(news.input, isNull);
      expect(news.failures, 0);
      expect(news.count, 1);
    },
  );

  testWidgets(
    'monitor shows a running request and can stop it without displaying prompts',
    (tester) async {
      final done = Completer<void>();
      final pending = requests.run(
        AiRequest(
          owner: Object(),
          type: 'news_event',
          model: 'Demo',
          pricing: model.pricing,
        ),
        () => done.future,
      );
      final rejected = expectLater(pending, throwsA(isA<RequestCancelled>()));
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: AiRequestsScreen(),
        ),
      );
      expect(find.textContaining('Demo'), findsOneWidget);
      expect(find.text('News · Event'), findsOneWidget);
      await tester.tap(find.byTooltip('Stop generation'));
      await tester.pump();
      await rejected;
      done.complete();
      await tester.pump();
      expect(find.text('No active requests.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
