import 'dart:convert';

import '../models/chat/chat_model.dart';
import '../models/chat/custom_model.dart';
import '../models/chat/custom_provider.dart';
import 'backup/backup_preferences.dart';

/// Upgrade legacy model-owned settings and repair IDs generated in the same
/// millisecond by older browser builds. Keep both preference lists in sync.
Future<({List<CustomProvider> providers, List<CustomModel> models})>
loadCustomCatalog() async {
  final providers = await CustomProviderRepository.loadAll();
  final models = await CustomModelRepository.loadAll();
  final used = <String>{};
  final duplicates = <String>{
    for (final provider in providers)
      if (!used.add(provider.id)) provider.id,
  };
  if (duplicates.isEmpty && models.every((m) => m.providerId != null)) {
    return (providers: providers, models: models);
  }

  // Also reserve dangling references. A deleted provider must stay unresolved.
  used.addAll(models.map((m) => m.providerId).whereType<String>());
  var next = DateTime.now().microsecondsSinceEpoch;
  String newId() {
    while (!used.add(next.toString())) {
      next++;
    }
    return (next++).toString();
  }

  final remapped = <String, List<CustomProvider>>{};
  for (var i = 0; i < providers.length; i++) {
    final original = providers[i];
    if (!duplicates.contains(original.id)) continue;
    final replacement = original.copyWith(id: newId());
    providers[i] = replacement;
    (remapped[original.id] ??= []).add(replacement);
  }

  final legacy = <(String, String, ApiFormat), String>{};
  for (var i = 0; i < models.length; i++) {
    final model = models[i];
    final parent = model.providerId;
    final candidates = remapped[parent];
    if (parent == null) {
      final key = (model.baseUrl, model.apiKey, model.apiFormat);
      final id = legacy.putIfAbsent(key, () {
        final host = Uri.tryParse(model.baseUrl)?.host;
        final provider = CustomProvider(
          id: newId(),
          name: host == null || host.isEmpty ? 'Custom' : host,
          baseUrl: model.baseUrl,
          apiKey: model.apiKey,
          apiFormat: model.apiFormat,
        );
        providers.add(provider);
        return provider.id;
      });
      models[i] = model.copyWith(providerId: id);
    } else if (candidates != null) {
      final matches = candidates.where(
        (p) =>
            p.baseUrl == model.baseUrl &&
            p.apiKey == model.apiKey &&
            p.apiFormat == model.apiFormat,
      );
      if (matches.length == 1) {
        models[i] = model.copyWith(providerId: matches.single.id);
      } else {
        // Keep an ambiguous model editable, without choosing an account for it.
        final empty = CustomProvider(
          id: newId(),
          name: model.displayName,
          baseUrl: '',
          apiKey: '',
          apiFormat: model.apiFormat,
        );
        providers.add(empty);
        models[i] = model.copyWith(providerId: empty.id);
      }
    }
  }

  await BackupPreferences.restore({
    'custom_providers': jsonEncode(providers.map((p) => p.toJson()).toList()),
    'custom_models': jsonEncode(models.map((m) => m.toJson()).toList()),
  }, (apply) => apply());
  return (providers: providers, models: models);
}
