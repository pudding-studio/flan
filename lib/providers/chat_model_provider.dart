import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat/chat_model.dart';
import '../models/chat/custom_model.dart';
import '../models/chat/custom_provider.dart';
import '../models/chat/unified_model.dart';

class ChatModelSettingsProvider extends ChangeNotifier {
  static const String _providerKey = 'chat_model_provider';
  static const String _modelKey = 'chat_model';
  static const String _customProviderIdKey = 'chat_model_custom_provider_id';

  static const String _subProviderKey = 'sub_model_provider';
  static const String _subModelKey = 'sub_model';
  static const String _subCustomProviderIdKey = 'sub_model_custom_provider_id';

  ChatModelProvider _selectedProvider = ChatModelProvider.googleAIStudio;
  String? _selectedCustomProviderId;
  UnifiedModel _selectedModel =
      UnifiedModel.fromChatModel(ChatModel.geminiPro31Preview);

  ChatModelProvider _subProvider = ChatModelProvider.googleAIStudio;
  String? _subCustomProviderId;
  UnifiedModel _subModel =
      UnifiedModel.fromChatModel(ChatModel.geminiFlash25);

  List<CustomModel> _customModels = [];
  List<CustomProvider> _customProviders = [];

  // Saved model identifiers that failed to resolve at load time.
  // When non-null, it means the user's saved choice could not be found
  // (e.g. custom model deleted, built-in renamed) — callers MUST treat
  // this as a load failure rather than silently using a default.
  String? _unresolvedPrimaryModelId;
  String? _unresolvedSubModelId;

  final Completer<void> _initCompleter = Completer<void>();
  Future<void> get initialized => _initCompleter.future;

  ChatModelProvider get selectedProvider => _selectedProvider;
  String? get selectedCustomProviderId => _selectedCustomProviderId;
  UnifiedModel get selectedModel => _selectedModel;

  ChatModelProvider get subProvider => _subProvider;
  String? get subCustomProviderId => _subCustomProviderId;
  UnifiedModel get subModel => _subModel;

  bool get hasPrimaryLoadFailed => _unresolvedPrimaryModelId != null;
  bool get hasSubLoadFailed => _unresolvedSubModelId != null;
  String? get unresolvedPrimaryModelId => _unresolvedPrimaryModelId;
  String? get unresolvedSubModelId => _unresolvedSubModelId;

  List<CustomModel> get customModels => _customModels;
  List<CustomProvider> get customProviders => _customProviders;

  /// Returns "{provider name} > {model name}" for the primary model.
  String get primaryModelLabel {
    if (hasPrimaryLoadFailed) return _unresolvedPrimaryModelId!;
    final providerName = _selectedProvider == ChatModelProvider.custom &&
            _selectedCustomProviderId != null
        ? _customProviders
                .where((p) => p.id == _selectedCustomProviderId)
                .firstOrNull
                ?.name ??
            'Custom'
        : _selectedProvider.displayName;
    return '$providerName > ${_selectedModel.displayName}';
  }

  /// Returns "{provider name} > {model name}" for the secondary model.
  String get subModelLabel {
    if (hasSubLoadFailed) return _unresolvedSubModelId!;
    final providerName = _subProvider == ChatModelProvider.custom &&
            _subCustomProviderId != null
        ? _customProviders
                .where((p) => p.id == _subCustomProviderId)
                .firstOrNull
                ?.name ??
            'Custom'
        : _subProvider.displayName;
    return '$providerName > ${_subModel.displayName}';
  }

  List<UnifiedModel> get availableModels {
    if (_selectedProvider == ChatModelProvider.custom &&
        _selectedCustomProviderId != null) {
      return UnifiedModel.getByCustomProvider(
          _selectedCustomProviderId!, _customModels, _customProviders);
    }
    return UnifiedModel.getByProvider(
        _selectedProvider, _customModels, _customProviders);
  }

  List<UnifiedModel> get availableSubModels {
    if (_subProvider == ChatModelProvider.custom &&
        _subCustomProviderId != null) {
      return UnifiedModel.getByCustomProvider(
          _subCustomProviderId!, _customModels, _customProviders);
    }
    return UnifiedModel.getByProvider(
        _subProvider, _customModels, _customProviders);
  }

  ChatModelSettingsProvider() {
    _loadSettings().then((_) {
      if (!_initCompleter.isCompleted) _initCompleter.complete();
    }).catchError((e) {
      _unresolvedPrimaryModelId ??= _modelKey;
      _unresolvedSubModelId ??= _subModelKey;
      if (!_initCompleter.isCompleted) _initCompleter.complete();
    });
  }

  // A model ID uniquely determines the endpoint and key type. The separately
  // saved provider names are only UI hints when that ID can no longer resolve.
  void _applyModel(UnifiedModel model, {required bool secondary}) {
    final owner = model.isCustom
        ? _customModels.where((m) => 'custom:${m.id}' == model.id).firstOrNull?.providerId
        : null;
    if (secondary) {
      _subModel = model;
      _subProvider = model.provider;
      _subCustomProviderId = owner;
      _unresolvedSubModelId = null;
    } else {
      _selectedModel = model;
      _selectedProvider = model.provider;
      _selectedCustomProviderId = owner;
      _unresolvedPrimaryModelId = null;
    }
  }

  static String? storedModelId(SharedPreferences prefs, {required bool secondary}) {
    final id = prefs.getString(secondary ? _subModelKey : _modelKey);
    if (id != null) return id;
    final fallback = secondary ? ChatModel.geminiFlash25 : ChatModel.geminiPro31Preview;
    final provider = prefs.getString(secondary ? _subProviderKey : _providerKey);
    if (provider != null && provider != fallback.provider.name) return null;
    return fallback.name;
  }

  void _refreshSelectedModels() {
    final primaryId = _unresolvedPrimaryModelId ?? _selectedModel.id;
    final primary = findModel(primaryId);
    if (primary != null) {
      _applyModel(primary, secondary: false);
    } else {
      _unresolvedPrimaryModelId = primaryId;
    }
    final subId = _unresolvedSubModelId ?? _subModel.id;
    final sub = findModel(subId);
    if (sub != null) {
      _applyModel(sub, secondary: true);
    } else {
      _unresolvedSubModelId = subId;
    }
  }

  /// Resolves a stored model identifier to a [UnifiedModel].
  /// Returns null when the identifier no longer matches any built-in or
  /// custom model — callers must handle this explicitly instead of
  /// substituting a default.
  UnifiedModel? findModel(String id) =>
      UnifiedModel.find(id, _customModels, _customProviders);

  /// Re-attempts resolution of the primary model from its saved identifier
  /// after refreshing custom models/providers from disk. Used at send time
  /// to recover from a load failure without falling back to a default.
  Future<bool> retryLoadPrimary() async {
    final id = _unresolvedPrimaryModelId;
    if (id == null) return true;
    _customProviders = await CustomProviderRepository.loadAll();
    _customModels = await CustomModelRepository.loadAll();
    if (_unresolvedPrimaryModelId != id) return _unresolvedPrimaryModelId == null;
    final resolved = findModel(id);
    if (resolved != null) {
      _applyModel(resolved, secondary: false);
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Same as [retryLoadPrimary] but for the secondary model.
  Future<bool> retryLoadSub() async {
    final id = _unresolvedSubModelId;
    if (id == null) return true;
    _customProviders = await CustomProviderRepository.loadAll();
    _customModels = await CustomModelRepository.loadAll();
    if (_unresolvedSubModelId != id) return _unresolvedSubModelId == null;
    final resolved = findModel(id);
    if (resolved != null) {
      _applyModel(resolved, secondary: true);
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Refreshes custom models/providers from disk. Used by chat-room
  /// scoped retries when a per-room saved model id needs to be re-checked.
  Future<void> refreshCustomCatalog() async {
    _customProviders = await CustomProviderRepository.loadAll();
    _customModels = await CustomModelRepository.loadAll();
    _refreshSelectedModels();
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    _customProviders = await CustomProviderRepository.loadAll();
    _customModels = await CustomModelRepository.loadAll();
    await _migrateOrphanedModels();

    final prefs = await SharedPreferences.getInstance();
    final repairs = <Future<bool>>[];
    for (final secondary in [false, true]) {
      final id = storedModelId(prefs, secondary: secondary);
      final model = id == null ? null : findModel(id);
      if (model != null) {
        _applyModel(model, secondary: secondary);
        if (prefs.containsKey(secondary ? _subModelKey : _modelKey)) {
          repairs.addAll(_syncProvider(prefs, secondary: secondary));
        }
        continue;
      }

      // Incomplete imports must not send through an unrelated default service.
      final name = prefs.getString(secondary ? _subProviderKey : _providerKey);
      final provider = ChatModelProvider.values.firstWhere(
        (p) => p.name == name,
        orElse: () => ChatModelProvider.googleAIStudio,
      );
      final owner = provider == ChatModelProvider.custom
          ? prefs.getString(secondary ? _subCustomProviderIdKey : _customProviderIdKey)
          : null;
      if (secondary) {
        _subProvider = provider;
        _subCustomProviderId = owner;
        _unresolvedSubModelId = id ?? '?';
      } else {
        _selectedProvider = provider;
        _selectedCustomProviderId = owner;
        _unresolvedPrimaryModelId = id ?? '?';
      }
    }
    await Future.wait(repairs);
    notifyListeners();
  }

  Iterable<Future<bool>> _syncProvider(
    SharedPreferences prefs, {
    required bool secondary,
  }) sync* {
    final provider = secondary ? _subProvider : _selectedProvider;
    final providerKey = secondary ? _subProviderKey : _providerKey;
    if (prefs.getString(providerKey) != provider.name) {
      yield prefs.setString(providerKey, provider.name);
    }
    final owner = secondary ? _subCustomProviderId : _selectedCustomProviderId;
    final ownerKey = secondary ? _subCustomProviderIdKey : _customProviderIdKey;
    if (prefs.getString(ownerKey) != owner) {
      yield owner == null ? prefs.remove(ownerKey) : prefs.setString(ownerKey, owner);
    }
  }

  /// Migrate legacy custom models (no providerId) by grouping them
  /// into auto-created CustomProviders based on (baseUrl, apiKey, apiFormat).
  Future<void> _migrateOrphanedModels() async {
    final orphans = _customModels.where((m) => m.providerId == null).toList();
    if (orphans.isEmpty) return;

    final groups = <String, List<CustomModel>>{};
    for (final m in orphans) {
      final key = '${m.baseUrl}|${m.apiKey}|${m.apiFormat.name}';
      groups.putIfAbsent(key, () => []).add(m);
    }

    for (final entry in groups.entries) {
      final sample = entry.value.first;
      final host = Uri.tryParse(sample.baseUrl)?.host ?? sample.baseUrl;
      final provider = CustomProvider(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: host.isNotEmpty ? host : 'Custom',
        baseUrl: sample.baseUrl,
        apiKey: sample.apiKey,
        apiFormat: sample.apiFormat,
      );
      _customProviders.add(provider);

      for (final m in entry.value) {
        final index = _customModels.indexWhere((cm) => cm.id == m.id);
        if (index != -1) {
          _customModels[index] = m.copyWith(providerId: provider.id);
        }
      }
    }

    await CustomProviderRepository.saveAll(_customProviders);
    await CustomModelRepository.saveAll(_customModels);
  }

  Future<void> _chooseProvider(
    ChatModelProvider provider, {
    required bool secondary,
    String? owner,
  }) async {
    if (owner != null && !_customProviders.any((p) => p.id == owner)) return;
    final choices = owner == null
        ? UnifiedModel.getByProvider(provider, _customModels, _customProviders)
        : UnifiedModel.getByCustomProvider(owner, _customModels, _customProviders);
    if (choices.isEmpty) return;
    final current = secondary ? _subModel : _selectedModel;
    final selected = choices.where((m) => m.id == current.id).firstOrNull ?? choices.first;
    await _chooseModel(selected, secondary: secondary);
  }

  Future<void> _chooseModel(UnifiedModel model, {required bool secondary}) async {
    _applyModel(model, secondary: secondary);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (model != (secondary ? _subModel : _selectedModel)) return;
    await Future.wait([
      prefs.setString(secondary ? _subModelKey : _modelKey, model.id),
      ..._syncProvider(prefs, secondary: secondary),
    ]);
  }

  Future<void> setProvider(ChatModelProvider provider) =>
      _chooseProvider(provider, secondary: false);

  Future<void> setCustomProviderSelection(String customProviderId) =>
      _chooseProvider(ChatModelProvider.custom, secondary: false, owner: customProviderId);

  Future<void> setModel(UnifiedModel model) =>
      _chooseModel(model, secondary: false);

  String getModelId() => _selectedModel.modelId;

  Future<void> setSubProvider(ChatModelProvider provider) =>
      _chooseProvider(provider, secondary: true);

  Future<void> setSubCustomProviderSelection(String customProviderId) =>
      _chooseProvider(ChatModelProvider.custom, secondary: true, owner: customProviderId);

  Future<void> setSubModel(UnifiedModel model) =>
      _chooseModel(model, secondary: true);

  Future<void> addCustomModel(CustomModel model) async {
    await CustomModelRepository.add(model);
    _customModels = await CustomModelRepository.loadAll();
    _refreshSelectedModels();
    notifyListeners();
  }

  Future<void> updateCustomModel(CustomModel model) async {
    await CustomModelRepository.update(model);
    _customModels = await CustomModelRepository.loadAll();

    _refreshSelectedModels();
    notifyListeners();
  }

  Future<void> deleteCustomModel(String id) async {
    await CustomModelRepository.delete(id);
    _customModels = await CustomModelRepository.loadAll();
    _refreshSelectedModels();
    notifyListeners();
  }

  Future<void> addCustomProvider(CustomProvider provider) async {
    await CustomProviderRepository.add(provider);
    _customProviders = await CustomProviderRepository.loadAll();
    notifyListeners();
  }

  Future<void> updateCustomProvider(CustomProvider provider) async {
    await CustomProviderRepository.update(provider);
    _customProviders = await CustomProviderRepository.loadAll();
    _refreshSelectedModels();
    notifyListeners();
  }

  Future<void> deleteCustomProvider(String id) async {
    // Delete all child models
    final remaining = _customModels.where((m) => m.providerId != id).toList();
    await CustomModelRepository.saveAll(remaining);
    _customModels = remaining;

    await CustomProviderRepository.delete(id);
    _customProviders = await CustomProviderRepository.loadAll();
    _refreshSelectedModels();
    notifyListeners();
  }

  List<CustomModel> getModelsByProvider(String providerId) =>
      _customModels.where((m) => m.providerId == providerId).toList();
}
