import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/chat/custom_model.dart';
import '../models/chat/custom_provider.dart';
import '../models/chat/model_preset.dart';
import '../models/chat/unified_model.dart';
import '../providers/chat_model_provider.dart';
import '../screens/chat/chat_send_errors.dart';

/// Resolve saved choices without modifying the application's global presets.
class ChatModelResolver {
  static Future<UnifiedModel> resolve({
    required ChatModelSettingsProvider provider,
    required ModelPreset preset,
    required String? customModelId,
    required AppLocalizations l10n,
  }) async {
    await provider.initialized;
    if (preset == ModelPreset.secondary) {
      if (!await provider.retryLoadSub()) {
        throw ChatModelLoadException(
          l10n.chatRoomSubModelLoadFailed(provider.unresolvedSubModelId ?? '?'),
        );
      }
      return provider.subModel;
    }

    if (preset == ModelPreset.custom && customModelId != null) {
      var selected = provider.findModel(customModelId);
      if (selected == null) {
        await provider.refreshCustomCatalog();
        selected = provider.findModel(customModelId);
      }
      if (selected == null) {
        throw ChatModelLoadException(
          l10n.chatRoomCustomModelLoadFailed(customModelId),
        );
      }
      return selected;
    }

    // Older custom presets without a saved ID inherit the primary choice.
    if (!await provider.retryLoadPrimary()) {
      throw ChatModelLoadException(
        l10n.chatRoomMainModelLoadFailed(
          provider.unresolvedPrimaryModelId ?? '?',
        ),
      );
    }
    return provider.selectedModel;
  }

  /// Background tasks run without a widget tree. Missing custom models must
  /// never send the prompt to an unrelated built-in service.
  static Future<UnifiedModel> loadStored(String id) async {
    final custom = id.startsWith('custom:');
    final model = UnifiedModel.find(
      id,
      custom ? await CustomModelRepository.loadAll() : const [],
      custom ? await CustomProviderRepository.loadAll() : const [],
    );
    if (model == null) throw StateError('Model unavailable: $id');
    return model;
  }

  static Future<UnifiedModel> loadSecondary() async {
    final prefs = await SharedPreferences.getInstance();
    final id = ChatModelSettingsProvider.storedModelId(prefs, secondary: true);
    if (id == null) throw StateError('Secondary model unavailable');
    return loadStored(id);
  }
}
