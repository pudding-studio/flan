import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../models/chat/chat_model.dart';
import '../models/chat/model_preset.dart';
import '../models/chat/unified_model.dart';
import '../models/prompt/auxiliary_prompt.dart';
import '../models/prompt/prompt_parameters.dart';
import '../providers/chat_model_provider.dart';
import 'chat_model_resolver.dart';

class AuxiliaryDelivery {
  final UnifiedModel model;
  final PromptParameters? parameters;

  const AuxiliaryDelivery(this.model, [this.parameters]);

  static Future<AuxiliaryDelivery> resolve(AuxiliaryPrompt prompt) async {
    final generation = prompt.generation;
    final id = generation.modelId;
    if (id != null) {
      final settings =
          prompt.key == AuxiliaryPromptKey.agentSummary
              ? await DatabaseHelper.instance.getAutoSummarySettings(0)
              : null;
      final parameters = settings?.parameters;
      return AuxiliaryDelivery(
        await ChatModelResolver.loadStored(id),
        generation.parameters(
          parameters?.isNotEmpty == true
              ? PromptParameters.fromJson(jsonDecode(parameters!))
              : null,
        ),
      );
    }
    final fallback = await _default(prompt);
    return AuxiliaryDelivery(
      fallback.model,
      generation.parameters(fallback.parameters),
    );
  }

  static Future<AuxiliaryDelivery> _default(AuxiliaryPrompt prompt) async {
    final prefs = await SharedPreferences.getInstance();
    final key = prompt.key;
    if (key == AuxiliaryPromptKey.agentSummary) {
      final settings = await DatabaseHelper.instance.getAutoSummarySettings(0);
      if (settings != null) {
        return AuxiliaryDelivery(
          settings.useSubModel
              ? await ChatModelResolver.loadSecondary()
              : await ChatModelResolver.loadStored(settings.summaryModel),
          settings.parameters?.isNotEmpty == true
              ? PromptParameters.fromJson(jsonDecode(settings.parameters!))
              : null,
        );
      }
    }
    if (key == AuxiliaryPromptKey.agentSummary ||
        key == AuxiliaryPromptKey.chatTranslation) {
      return AuxiliaryDelivery(await ChatModelResolver.loadSecondary());
    }
    final prefix = switch (key) {
      AuxiliaryPromptKey.flanAgentSystem => 'agent',
      AuxiliaryPromptKey.diaryGenerate => 'diary',
      _ => 'community',
    };
    final preset = ModelPreset.fromString(
      prefs.getString('${prefix}_model_preset') ?? ModelPreset.secondary.name,
    );
    final custom =
        prefs.getString('${prefix}_selected_model_id') ??
        (prefix == 'agent'
            ? null
            : UnifiedModel.fromChatModel(ChatModel.geminiPro31Preview).id);
    final id =
        preset == ModelPreset.custom && custom != null
            ? custom
            : ChatModelSettingsProvider.storedModelId(
              prefs,
              secondary: preset == ModelPreset.secondary,
            );
    if (id == null) throw StateError('Model unavailable');
    return AuxiliaryDelivery(await ChatModelResolver.loadStored(id));
  }
}
