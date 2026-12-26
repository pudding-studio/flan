import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat/chat_model.dart';
import '../models/chat/custom_model.dart';
import '../models/chat/custom_provider.dart';
import '../models/chat/model_preset.dart';
import '../models/chat/unified_model.dart';

class CommunityModelProvider extends ChangeNotifier {
  static const String _providerKey = 'community_selected_provider';
  static const String _modelIdKey = 'community_selected_model_id';
  static const String _presetKey = 'community_model_preset';

  String? _savedModelId;
  String get selectedModelId => _savedModelId ?? _selectedModel.id;

  ChatModelProvider _selectedProvider = ChatModelProvider.googleAIStudio;
  UnifiedModel _selectedModel = UnifiedModel.fromChatModel(ChatModel.geminiPro31Preview);
  List<CustomModel> _customModels = [];
  List<CustomProvider> _customProviders = [];
  ModelPreset _modelPreset = ModelPreset.secondary;
  late final Future<void> initialized;

  ChatModelProvider get selectedProvider => _selectedProvider;
  UnifiedModel get selectedModel => _selectedModel;
  List<CustomProvider> get customProviders => _customProviders;
  ModelPreset get modelPreset => _modelPreset;

  List<UnifiedModel> get availableModels => UnifiedModel.getByProvider(
        _selectedProvider,
        _customModels,
        _customProviders,
      );

  CommunityModelProvider() {
    initialized = _load();
  }

  Future<void> _load() async {
    _customProviders = await CustomProviderRepository.loadAll();
    _customModels = await CustomModelRepository.loadAll();

    final prefs = await SharedPreferences.getInstance();

    final providerStr = prefs.getString(_providerKey);
    if (providerStr != null) {
      _selectedProvider = ChatModelProvider.values.firstWhere(
        (p) => p.name == providerStr,
        orElse: () => ChatModelProvider.googleAIStudio,
      );
    }

    final savedId = prefs.getString(_modelIdKey);
    if (savedId != null) {
      _savedModelId = savedId;
      final id = ChatModel.migrateStoredId(savedId);
      final match = availableModels.where((m) => m.id == id);
      if (match.isNotEmpty) _selectedModel = match.first;
    }

    final presetStr = prefs.getString(_presetKey);
    if (presetStr != null) {
      _modelPreset = ModelPreset.fromString(presetStr);
    }

    notifyListeners();
  }

  Future<void> setModelPreset(ModelPreset preset) async {
    _modelPreset = preset;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_presetKey, preset.name);
  }

  Future<void> setProvider(ChatModelProvider provider) async {
    _selectedProvider = provider;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_providerKey, provider.name);
    // Reset model to first available for new provider
    final models = availableModels;
    if (models.isNotEmpty && !models.any((m) => m.id == _selectedModel.id)) {
      _selectedModel = models.first;
      _savedModelId = _selectedModel.id;
      await prefs.setString(_modelIdKey, _selectedModel.id);
    }
    notifyListeners();
  }

  Future<void> setModel(UnifiedModel model) async {
    _selectedModel = model;
    _savedModelId = model.id;
    _selectedProvider = model.provider;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_providerKey, model.provider.name);
    await prefs.setString(_modelIdKey, model.id);
    notifyListeners();
  }
}
