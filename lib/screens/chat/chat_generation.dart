import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../database/chat_defaults.dart';
import '../../database/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../models/character/character.dart';
import '../../models/chat/chat_message.dart';
import '../../models/chat/chat_message_metadata.dart';
import '../../models/chat/chat_room.dart';
import '../../models/chat/model_preset.dart';
import '../../models/prompt/prompt_regex_rule.dart';
import '../../providers/chat_model_provider.dart';
import '../../providers/context_pdf_provider.dart';
import '../../providers/localization_provider.dart';
import '../../providers/tokenizer_provider.dart';
import '../../services/agent_summary_service.dart';
import '../../services/auto_summary_service.dart';
import '../../services/chat_api_data_builder.dart';
import '../../services/chat_model_resolver.dart';
import '../../services/emotion_service.dart';
import '../../services/generation_tasks.dart';
import '../../utils/regex_processor.dart';
import '../../database/module_library.dart';
import '../../utils/card_rules.dart';
import '../../utils/token_counter.dart';

/// The send captures everything it needs before the route can be removed.
class ChatGeneration {
  ChatGeneration(
    BuildContext context,
    this.room,
    this.character,
    List<ChatMessage> messages,
    Map<int, ChatMessageMetadata> metadata,
  ) : _messages = List.of(messages),
      _metadata = Map.of(metadata),
      _models = context.read<ChatModelSettingsProvider>(),
      tokenizer = context.read<TokenizerProvider>().selectedTokenizer,
      _pdf = context.read<ContextPdfProvider>(),
      _language = context.read<LocalizationProvider>().effectiveAiLanguageName,
      _l10n = AppLocalizations.of(context);

  final ChatRoom room;
  final Character character;
  late final ActiveModules _modules;
  late final _cardRules = _modules.rules(character);
  late final _cardScript = _modules.display(character)?.script;
  final List<ChatMessage> _messages;
  final Map<int, ChatMessageMetadata> _metadata;
  final ChatModelSettingsProvider _models;
  final TokenizerType tokenizer;
  final ContextPdfProvider _pdf;
  final String _language;
  final AppLocalizations _l10n;
  final _db = DatabaseHelper.instance;
  final _autoSummaryService = AutoSummaryService();

  Future<ChatMessage> _saveUser(GenerationTask task, String draft) async {
    final text = _cardRules.apply(draft.trim(), CardStage.input, role: 'user');
    // Fetch and prepend unused favorite community posts
    final favoritePosts = await _db.readUnusedFavoritePosts(task.room);
    String favoritePrefix = '';
    if (favoritePosts.isNotEmpty) {
      final parts = favoritePosts.map((p) {
        final buf = StringBuffer('[${p.author}] ${p.title}\n${p.content}');
        for (final c in p.comments) {
          buf.write('\n  ㄴ ${c.author}: ${c.content}');
        }
        return buf.toString();
      });
      favoritePrefix = '【SNS|${parts.join('\n\n')}】';
    }

    String combinedUserMessage;
    late final ChatMessage outgoing;

    // Safety net: if the user added CharacterBook entries AFTER the chat
    // room was created (room creation already seeds, but later-added books
    // would be missed), re-seed on the first user message. Idempotent.
    final isFirstUserMessage =
        !_messages.any((m) => m.role == MessageRole.user);
    if (isFirstUserMessage) {
      await AgentSummaryService().seedFromCharacterBooks(
        chatRoomId: task.room,
        characterId: character.id!,
      );
    }

    task.check();
    if (_messages.isNotEmpty && _messages.last.role == MessageRole.user) {
      final lastUserMessage = _messages.last;
      final baseContent =
          text.isEmpty
              ? lastUserMessage.content
              : '${lastUserMessage.content}\n$text';
      combinedUserMessage =
          favoritePrefix.isNotEmpty
              ? '$favoritePrefix\n\n$baseContent'
              : baseContent;

      final tokenCount = TokenCounter.estimateTokenCount(
        combinedUserMessage,
        tokenizer: tokenizer,
      );
      outgoing = lastUserMessage.copyWith(
        content: combinedUserMessage,
        tokenCount: tokenCount,
        editedAt: DateTime.now(),
      );
    } else {
      combinedUserMessage =
          favoritePrefix.isNotEmpty ? '$favoritePrefix\n\n$text' : text;
      final tokenCount = TokenCounter.estimateTokenCount(
        combinedUserMessage,
        tokenizer: tokenizer,
      );
      outgoing = ChatMessage(
        chatRoomId: task.room,
        role: MessageRole.user,
        content: combinedUserMessage,
        tokenCount: tokenCount,
      );
    }

    final id = await _db.saveOutgoingMessage(
      outgoing, draft, favoritePosts.map((post) => post.id!),
      cardScript: _cardScript,
      sentWith: room,
    );
    final sent = outgoing.copyWith(id: id);
    await task.sent(sent);
    return sent;
  }

  /// A null text reuses the last saved user message on retry.
  Future<void> run(GenerationTask task, {String? text}) async {
    task.unsentText = text;
    _modules = await ModuleLibrary(await _db.database).active(task.room);
    final model = await ChatModelResolver.resolve(
      provider: _models,
      preset: ModelPreset.fromString(room.modelPreset),
      customModelId: room.selectedModelId,
      l10n: _l10n,
    );
    task.check();
    ChatMessage? original;
    int? before;
    final ChatMessage user;
    if (task.targetId case final id?) {
      final index = _messages.indexWhere((m) => m.id == id);
      if (index <= 0) throw StateError('Missing reply');
      original = _messages[index];
      before = index - 1;
      user = _messages[before];
    } else if (text == null) {
      user = _messages.last;
      task.sentMessageId = user.id;
    } else {
      user = await _saveUser(task, text);
    }
    if (user.role != MessageRole.user) throw StateError('Missing user message');
    task.check();
    if (text == null && original == null) {
      // A manual resend uses the room's current choices without inserting
      // another user message. Regenerating an existing reply is not a send.
      await ChatDefaults.remember(await _db.database, room.toMap());
    }
    final api = await ChatApiDataBuilder.instance.build(
      chatRoom: room,
      character: character,
      chatRoomId: task.room,
      messages: _messages,
      metadataMap: _metadata,
      userMessage: user.content,
      outputLanguage: _language,
      tokenizer: tokenizer,
      promptLoadFailedMessage: _l10n.chatRoomPromptLoadFailed,
      excludeMessageIds: original == null ? [user.id!] : null,
      beforeMessageIndex: before,
      modules: _modules,
      allowContextPdf: _pdf.appliesTo(model),
      modelId: model.modelId,
    );
    final answer = await task.send(
      systemPrompt: api.systemPrompt,
      contents: api.contents,
      model: model,
      promptParameters: api.parameters,
      characterId: character.id,
    );
    final reply = RegexProcessor.apply(
      _cardRules.apply(answer.text, CardStage.output, role: 'model'),
      api.regexRules,
      RegexTarget.outputModify,
    );
    final tokens =
        answer.usageMetadata?.candidatesTokenCount ??
        TokenCounter.estimateTokenCount(reply, tokenizer: tokenizer);
    final message =
        original == null
            ? ChatMessage(
              chatRoomId: task.room,
              role: MessageRole.assistant,
              content: reply,
              tokenCount: tokens,
              usageMetadata: answer.usageMetadata,
              modelId: answer.modelId,
            )
            : original.withNewVersion(
              ChatMessageVersion(
                content: reply,
                tokenCount: tokens,
                createdAt: DateTime.now(),
                usageMetadata: answer.usageMetadata,
                modelId: answer.modelId,
              ),
            );

    task.saving();
    final result = await _db.saveGeneratedReply(
      message,
      userId: user.id!,
      cardScript: _cardScript,
      pinInterval: room.autoPinByMessageCount,
      original: original,
    );
    task.replyId = result.id;
    // Finish the original request even for a trashed room, without starting
    // new classifier or summary requests on its behalf.
    final summarize = await _shouldSummarize(pinCreated: result.pinned);
    if (summarize == null) return;
    if (!_models.hasSubLoadFailed) {
      unawaited(
        EmotionService()
            .pickForReply(
              character: character,
              messageId: result.id,
              reply: reply,
              history: _messages,
              model: _models.subModel,
            )
            .then(task.emotionPicked),
      );
    }

    await task.published(summarizing: summarize);
    if (summarize) {
      try {
        await _autoSummaryService.generateAllPendingSummaries(
          chatRoomId: task.room,
        );
      } catch (e) {
        task.summaryError = e;
      }
    }
    if (original == null) await _processFuturePlan(reply);
  }

  /// Automatic summaries run once a new pin was created; agent summaries
  /// also catch up pin ranges an earlier run missed.
  Future<bool?> _shouldSummarize({required bool pinCreated}) async {
    try {
      final latestChatRoom = await _db.readChatRoom(room.id!);
      if (latestChatRoom == null) return null;
      return await _autoSummaryService.shouldTriggerSummary(
        chatRoomId: room.id!,
        currentTokenCount: latestChatRoom.totalTokenCount,
        pinCreated: pinCreated,
      );
    } catch (e) {
      debugPrint('Summary trigger check failed: $e');
      return false;
    }
  }

  Future<void> _processFuturePlan(String reply) async {
    try {
      final agentSettings = await _db.getAutoSummarySettings(0);
      if (agentSettings?.usesAgentMode ?? false) {
        await AgentSummaryService().processFuturePlan(room.id!, reply);
      }
    } catch (e) {
      debugPrint('Future plan processing failed: $e');
    }
  }
}
