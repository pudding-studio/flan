import 'dart:convert';

import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/l10n/app_localizations_ko.dart';
import 'package:flan/models/chat/chat_model.dart';
import 'package:flan/models/chat/custom_model.dart';
import 'package:flan/models/chat/custom_provider.dart';
import 'package:flan/models/chat/model_preset.dart';
import 'package:flan/models/chat/unified_model.dart';
import 'package:flan/providers/chat_model_provider.dart';
import 'package:flan/providers/community_model_provider.dart';
import 'package:flan/providers/diary_model_provider.dart';
import 'package:flan/screens/chat/chat_send_errors.dart';
import 'package:flan/services/chat_model_resolver.dart';
import 'package:flan/widgets/chat/feature_model_selector.dart';
import 'package:flan/widgets/common/common_dropdown_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const owner = CustomProvider(
    id: '1',
    name: 'Demo',
    baseUrl: 'https://example.invalid',
    apiKey: 'test',
    apiFormat: ApiFormat.claude,
    retryCount: 2,
  );
  const model = CustomModel(
    id: 'child',
    providerId: '1',
    modelId: 'demo',
    displayName: 'Demo model',
  );
  late ChatModelSettingsProvider provider;
  late SharedPreferences prefs;
  Future<UnifiedModel> resolve(ModelPreset preset, [String? id]) =>
      ChatModelResolver.resolve(
        provider: provider,
        preset: preset,
        customModelId: id,
        l10n: AppLocalizationsKo(),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'chat_model': 'geminiCarbon4',
      'chat_model_provider': 'googleAIStudio',
      'sub_model': 'gpt63Astra',
      'sub_model_provider': 'openai',
      'custom_models': jsonEncode([model.toJson()]),
      'custom_providers': jsonEncode([owner.toJson()]),
    });
    prefs = await SharedPreferences.getInstance();
    provider = ChatModelSettingsProvider();
    await provider.initialized;
  });

  test(
    'legacy models keep separate providers and keys after migration and reload',
    () async {
      const count = 64;
      final legacy = [
        for (var i = 0; i < count; i++)
          CustomModel(
            id: 'old-$i',
            displayName: 'legacy $i',
            modelId: 'model-$i',
            baseUrl: 'https://example.invalid/v1',
            apiKey: 'local-sample-$i',
          ),
      ];
      await CustomModelRepository.saveAll([
        ...legacy,
        const CustomModel(
          id: 'copy',
          displayName: 'same credentials',
          modelId: 'copy',
          baseUrl: 'https://example.invalid/v1',
          apiKey: 'local-sample-0',
        ),
      ]);
      await prefs.setString('chat_model', 'custom:old-63');
      await prefs.setString('sub_model', 'custom:old-0');
      for (var launch = 0; launch < 2; launch++) {
        provider = ChatModelSettingsProvider();
        await provider.initialized;
        expect(provider.customProviders.length, count + 1);
        expect(
          provider.customProviders.map((p) => p.id).toSet(),
          hasLength(count + 1),
        );
        expect(provider.availableModels, hasLength(1));
        expect(provider.availableSubModels, hasLength(2));
        expect((await resolve(ModelPreset.primary)).apiKey, 'local-sample-63');
        for (final entry in legacy) {
          expect(
            provider.findModel('custom:${entry.id}')!.apiKey,
            entry.apiKey,
          );
        }
      }
    },
  );

  test(
    'duplicate owners require an exact match before credentials are reused',
    () async {
      final other = owner.copyWith(name: 'other', apiKey: 'different');
      await CustomProviderRepository.saveAll([owner, other]);
      await CustomModelRepository.saveAll([
        model.copyWith(
          baseUrl: other.baseUrl,
          apiFormat: other.apiFormat,
          apiKey: other.apiKey,
        ),
        const CustomModel(
          id: 'unknown',
          providerId: '1',
          modelId: 'u',
          displayName: 'Review',
        ),
      ]);
      await expectLater(
        ChatModelResolver.loadStored('custom:child'),
        throwsStateError,
      );
      await provider.refreshCustomCatalog();
      expect(provider.customProviders.map((p) => p.id).toSet(), hasLength(3));
      final matched = await ChatModelResolver.loadStored('custom:child');
      expect(matched.apiKey, other.apiKey);
      final missing = await ChatModelResolver.loadStored('custom:unknown');
      expect(missing.apiKey, isEmpty);
      expect(missing.baseUrl, isEmpty);
      expect(provider.customProviders.map((p) => p.name), contains('Review'));
      expect(
        provider.customProviders.map((p) => p.apiKey),
        contains(owner.apiKey),
      );
      await provider.refreshCustomCatalog();
      expect(provider.customProviders.length, 3);
    },
  );

  test('room-specific providers do not change either global preset', () async {
    for (final id in ['vertexGeminiArgon4', 'custom:child', 'gpt63Astra']) {
      expect((await resolve(ModelPreset.custom, id)).id, id);
    }
    expect(
      (await resolve(ModelPreset.custom, 'geminiArgon4')).id,
      'geminiCarbon4',
    );
    expect((await resolve(ModelPreset.primary)).id, 'geminiCarbon4');
    expect((await resolve(ModelPreset.secondary)).id, 'gpt63Astra');
    expect(prefs.getString('chat_model'), 'geminiCarbon4');
    expect(prefs.getString('chat_model_provider'), 'googleAIStudio');
    expect(prefs.getString('sub_model'), 'gpt63Astra');
  });

  test(
    'a restored model determines its provider despite stale dropdown keys',
    () async {
      await prefs.setString('chat_model', 'vertexGeminiArgon4');
      await prefs.setString('chat_model_provider', 'googleAIStudio');
      await prefs.setString('chat_model_custom_provider_id', 'removed');
      await prefs.setString('sub_model', 'custom:child');
      await prefs.setString('sub_model_provider', 'custom');
      await prefs.setString('sub_model_custom_provider_id', 'removed');
      provider = ChatModelSettingsProvider();
      await provider.initialized;

      expect(provider.selectedProvider, ChatModelProvider.vertexAi);
      expect(provider.selectedCustomProviderId, isNull);
      expect(prefs.getString('chat_model_provider'), 'vertexAi');
      expect(prefs.containsKey('chat_model_custom_provider_id'), isFalse);
      expect(provider.availableModels, contains(provider.selectedModel));
      expect(provider.primaryModelLabel, contains('Gemini Enterprise'));
      expect((await resolve(ModelPreset.primary)).apiKeyType, 'vertex_ai');
      expect(provider.subProvider, ChatModelProvider.custom);
      expect(provider.subCustomProviderId, owner.id);
      expect(prefs.getString('sub_model_custom_provider_id'), owner.id);
      expect(provider.availableSubModels, contains(provider.subModel));
      expect((await resolve(ModelPreset.secondary)).apiKey, owner.apiKey);
    },
  );

  test(
    'changing models also persists the correct provider and clears stale IDs',
    () async {
      await provider.setModel(provider.findModel('custom:child')!);
      await provider.setSubModel(provider.findModel('vertexGeminiArgon4')!);
      expect(prefs.getString('chat_model_provider'), 'custom');
      expect(prefs.getString('chat_model_custom_provider_id'), owner.id);
      expect(prefs.getString('sub_model_provider'), 'vertexAi');
      await provider.setModel(provider.findModel('geminiCarbon4')!);
      expect(prefs.containsKey('chat_model_custom_provider_id'), isFalse);
      final renewed = ChatModelSettingsProvider();
      await renewed.initialized;
      expect(renewed.selectedProvider, ChatModelProvider.googleAIStudio);
      expect(renewed.subProvider, ChatModelProvider.vertexAi);
      expect(renewed.availableSubModels, contains(renewed.subModel));
    },
  );

  test(
    'provider-only partial settings cannot send to a different default',
    () async {
      await prefs.setString('chat_model_provider', 'anthropic');
      await prefs.remove('chat_model');
      await prefs.remove('sub_model');
      provider = ChatModelSettingsProvider();
      await provider.initialized;
      for (final type in [ModelPreset.primary, ModelPreset.secondary]) {
        await expectLater(
          resolve(type),
          throwsA(isA<ChatModelLoadException>()),
        );
      }
      await expectLater(ChatModelResolver.loadSecondary(), throwsStateError);
      await provider.setProvider(ChatModelProvider.anthropic);
      expect(
        (await resolve(ModelPreset.primary)).provider,
        ChatModelProvider.anthropic,
      );
    },
  );

  test(
    'failed saved choices stay unavailable until explicitly replaced',
    () async {
      await provider.setCustomProviderSelection(owner.id);
      await provider.setSubCustomProviderSelection(owner.id);
      await provider.deleteCustomModel(model.id);
      for (final type in ModelPreset.values) {
        await expectLater(
          resolve(type, 'custom:child'),
          throwsA(isA<ChatModelLoadException>()),
        );
      }
      await expectLater(ChatModelResolver.loadSecondary(), throwsStateError);
      await expectLater(
        ChatModelResolver.loadStored('unknown'),
        throwsStateError,
      );
      await provider.setProvider(ChatModelProvider.vertexAi);
      await provider.setSubProvider(ChatModelProvider.openai);
      expect(
        (await resolve(ModelPreset.primary)).provider,
        ChatModelProvider.vertexAi,
      );
      expect(
        (await resolve(ModelPreset.secondary)).provider,
        ChatModelProvider.openai,
      );
    },
  );

  test(
    'a missing custom owner is never silently replaced with built-in credentials',
    () async {
      await CustomProviderRepository.delete(owner.id);
      await provider.refreshCustomCatalog();
      expect(provider.findModel('custom:child'), isNull);
      await expectLater(
        resolve(ModelPreset.custom, 'custom:child'),
        throwsA(isA<ChatModelLoadException>()),
      );
      await expectLater(
        ChatModelResolver.loadStored('custom:child'),
        throwsStateError,
      );
    },
  );

  test('both presets follow edited provider settings and model IDs', () async {
    await provider.setCustomProviderSelection(owner.id);
    await provider.setSubCustomProviderSelection(owner.id);
    await provider.updateCustomProvider(owner.copyWith(apiKey: 'changed'));
    await provider.updateCustomModel(model.copyWith(modelId: 'demo2'));
    for (final preset in ModelPreset.values) {
      final selected = await resolve(preset, 'custom:child');
      expect(selected.apiKey, 'changed');
      expect(selected.modelId, 'demo2');
      expect(selected.apiFormat, ApiFormat.claude);
      expect(selected.retryCount, 2);
    }
    await provider.deleteCustomProvider(owner.id);
    expect(provider.hasPrimaryLoadFailed, isTrue);
    expect(provider.hasSubLoadFailed, isTrue);
    await provider.setModel(UnifiedModel.fromChatModel(ChatModel.gpt63Astra));
    await provider.setSubModel(
      UnifiedModel.fromChatModel(ChatModel.vertexGeminiArgon4),
    );
    expect(provider.hasPrimaryLoadFailed, isFalse);
    expect(provider.hasSubLoadFailed, isFalse);
  });

  test('diary and community IDs survive restart and missing models', () async {
    final diary = DiaryModelProvider();
    final community = CommunityModelProvider();
    await Future.wait([diary.initialized, community.initialized]);
    await diary.setModel(provider.findModel('custom:child')!);
    await community.setModel(provider.findModel('vertexGeminiArgon4')!);
    await provider.deleteCustomProvider(owner.id);
    final d = DiaryModelProvider();
    final c = CommunityModelProvider();
    await Future.wait([d.initialized, c.initialized]);
    expect(d.selectedModelId, 'custom:child');
    expect(c.selectedModelId, 'vertexGeminiArgon4');
    expect(c.selectedModel.provider, ChatModelProvider.vertexAi);
    await expectLater(
      resolve(ModelPreset.custom, d.selectedModelId),
      throwsA(isA<ChatModelLoadException>()),
    );
  });

  testWidgets(
    'room picker displays its own provider and only matching models',
    (tester) async {
      UnifiedModel? changed;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: FeatureModelSelector(
                modelId: 'custom:child',
                providerLabel: 'Provider',
                modelLabel: 'Model',
                onChanged: (value) => changed = value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dropdown = tester.widget<CommonDropdownButton<ProviderOption>>(
        find.byType(CommonDropdownButton<ProviderOption>),
      );
      expect(dropdown.value?.customProviderId, owner.id);
      final models = tester.widget<CommonDropdownButton<UnifiedModel>>(
        find.byType(CommonDropdownButton<UnifiedModel>),
      );
      expect(models.items.single.id, 'custom:child');
      dropdown.onChanged!(ProviderOption.builtIn(ChatModelProvider.vertexAi));
      expect(changed?.apiKeyType, 'vertex_ai');
      expect(provider.selectedProvider, ChatModelProvider.googleAIStudio);
    },
  );
}
