// Models the providers shut down move saved choices to their successors
// and keep their price for costing past messages.

import 'package:flan/models/chat/chat_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('saved selections of retired models land on their successors', () {
    expect(ChatModel.tryResolveStored('o3'), ChatModel.gpt62Sol);
    expect(ChatModel.tryResolveStored('o3Pro'), ChatModel.gpt62Sol);
    expect(ChatModel.tryResolveStored('o3-pro'), ChatModel.gpt62Sol);
    expect(ChatModel.tryResolveStored('o1'), ChatModel.gpt62Sol);
    expect(ChatModel.migrateStoredId('o3'), 'gpt62Sol');
    expect(ChatModel.migrateStoredId('gpt63Astra'), 'gpt63Astra');
  });

  test('Gemini 4 Argon is available only on Gemini Enterprise', () {
    const argon = ChatModel.vertexGeminiArgon4;
    final matches = ChatModel.values.where((m) => m.modelId == 'gemini-4-argon');

    expect(matches, [argon]);
    expect(argon.provider, ChatModelProvider.vertexAi);
    expect(argon.apiFormat, ApiFormat.gemini);
    expect(argon.pricing.inputPrice, 4.00);
    expect(argon.pricing.cachedInputPrice, 0.20);
    expect(argon.pricing.outputPrice, 20.00);
    expect(ChatModel.tryResolveStored('vertexGeminiArgon4'), argon);
    expect(ChatModel.migrateStoredId('vertexGeminiArgon4'), argon.name);
  });

  test('AI Studio Argon selections still migrate to Carbon', () {
    expect(ChatModel.tryResolveStored('geminiArgon4'), ChatModel.geminiCarbon4);
    expect(ChatModel.migrateStoredId('geminiArgon4'), 'geminiCarbon4');
    expect(ChatModel.tryResolveStored('gemini-4-argon'), ChatModel.geminiCarbon4);
  });

  test('past messages of retired models keep their price and name', () {
    expect(ChatModel.historicalPricing('o3-pro')?.outputPrice, 80.00);
    expect(ChatModel.historicalPricing('gemini-4-argon')?.inputPrice, 4.00);
    expect(ChatModel.historicalDisplayName('gemini-4-argon'), 'Gemini 4 Argon');
  });

  test('GPT-6.3 Astra is listed for OpenAI', () {
    expect(ChatModel.fromModelId('gpt-6.3-astra'), ChatModel.gpt63Astra);
    expect(ChatModel.getModelsByProvider(ChatModelProvider.openai).first,
        ChatModel.gpt63Astra);
  });
}
