import 'dart:convert';
import 'dart:typed_data';

import '../models/chat/custom_model.dart';
import '../models/chat/custom_provider.dart';
import '../providers/chat_model_provider.dart';
import '../utils/log_redaction.dart';
import 'backup/backup_preferences.dart';

class CustomModelTransfer {
  /// A shared configuration contains endpoints and pricing. Credentials
  /// remain in the user's local settings.
  static Uint8List encode(
    List<CustomProvider> providers,
    List<CustomModel> models,
  ) {
    final exported = [
      for (final provider in providers)
        {
          'name': provider.name,
          'baseUrl': LogRedaction.publicEndpoint(
            provider.baseUrl,
            provider.apiKey,
          ),
          'apiFormat': provider.apiFormat.name,
          'retryCount': provider.retryCount,
          'models': [
            for (final model in models)
              if (model.providerId == provider.id)
                {
                  'displayName': model.displayName,
                  'modelId': model.modelId,
                  'pricing': model.pricing.toJson(),
                },
          ],
        },
    ];
    return utf8.encode(const JsonEncoder.withIndent('  ').convert(exported));
  }

  static Future<({int providers, int models})> importBytes(
    Uint8List bytes,
    ChatModelSettingsProvider settings,
  ) async {
    await settings.initialized;
    final input = jsonDecode(utf8.decode(bytes));
    if (input is! List || input.isEmpty) {
      throw const FormatException('Invalid provider list');
    }
    final providers = await CustomProviderRepository.loadAll();
    final models = await CustomModelRepository.loadAll();
    final originalModels = models.length;
    final ids = {for (final p in providers) p.id, for (final m in models) m.id};
    var next = DateTime.now().microsecondsSinceEpoch;
    String newId() {
      while (!ids.add(next.toString())) {
        next++;
      }
      return (next++).toString();
    }

    // Parse all records before the first write. Legacy exports may contain
    // a provider API key and should still be importable.
    for (final record in input) {
      if (record is! Map<String, dynamic>) {
        throw const FormatException('Invalid provider');
      }
      final provider = CustomProvider.fromJson({...record, 'id': newId()});
      if (provider.name.trim().isEmpty) {
        throw const FormatException('Missing provider name');
      }
      providers.add(provider);
      final children = record['models'] ?? const [];
      if (children is! List) throw const FormatException('Invalid model list');
      for (final model in children) {
        if (model is! Map<String, dynamic>) {
          throw const FormatException('Invalid model');
        }
        final parsed = CustomModel.fromJson({
          'id': newId(),
          'displayName': model['displayName'],
          'modelId': model['modelId'],
          'pricing': model['pricing'],
          'providerId': provider.id,
        });
        if (parsed.displayName.trim().isEmpty ||
            parsed.modelId.trim().isEmpty) {
          throw const FormatException('Missing model name');
        }
        models.add(parsed);
      }
    }
    await BackupPreferences.restore({
      'custom_providers': jsonEncode(providers.map((p) => p.toJson()).toList()),
      'custom_models': jsonEncode(models.map((m) => m.toJson()).toList()),
    }, (apply) => apply());
    await settings.refreshCustomCatalog();
    return (providers: input.length, models: models.length - originalModels);
  }
}
