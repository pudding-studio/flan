import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/common/common_button.dart';
import '../../widgets/common/common_custom_text_field.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/common_filter_chip.dart';
import '../../widgets/common/common_settings.dart';
import '../../widgets/common/common_title_medium.dart';
import '../../services/ai_service.dart';
import '../../services/provider_retry_settings.dart';
import '../../services/vertex_auth_service.dart';

enum ApiKeyType {
  googleAiStudio('Google AI Studio', 'google'),
  vertexAi('Gemini Enterprise', 'vertex_ai'),
  openai('OpenAI', 'openai'),
  anthropic('Anthropic', 'anthropic');

  final String displayName;
  final String prefsKey;
  const ApiKeyType(this.displayName, this.prefsKey);

  String get storageKey => 'api_key_$prefsKey';
  String get multiStorageKey => 'api_keys_$prefsKey';
  String get activeIndexKey => 'api_key_active_$prefsKey';
}

class ApiKeyScreen extends StatefulWidget {
  const ApiKeyScreen({super.key});

  @override
  State<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends State<ApiKeyScreen> {
  ApiKeyType _selectedApiKeyType = ApiKeyType.googleAiStudio;

  Widget _buildApiKeyTypeSelector(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children:
            ApiKeyType.values.map((type) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: CommonFilterChip(
                  label: type.displayName,
                  selected: _selectedApiKeyType == type,
                  onSelected: (selected) {
                    if (selected) setState(() => _selectedApiKeyType = type);
                  },
                ),
              );
            }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: CommonAppBar(title: l10n.settingsApiKey),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CommonSettingsInfoCard(
              title: l10n.settingsApiKey,
              description: l10n.apiKeyMultiInfo,
            ),
            const SizedBox(height: 24),
            _buildApiKeyTypeSelector(context),
            const SizedBox(height: 16),
            ApiKeySection(type: _selectedApiKeyType, showRetry: true),
          ],
        ),
      ),
    );
  }
}

/// A separate state per provider keeps pending validations and edits scoped
/// to the provider that started them, including when switching model tabs.
class ApiKeySection extends StatefulWidget {
  final ApiKeyType type;
  final bool showRetry;

  ApiKeySection({required this.type, this.showRetry = false})
    : super(key: ValueKey(type));

  @override
  State<ApiKeySection> createState() => _ApiKeySectionState();
}

class _ApiKeySectionState extends State<ApiKeySection> {
  final _formKey = GlobalKey<FormState>();
  final _apiKeyController = TextEditingController();
  bool _isLoading = false;
  ApiKeyType get _selectedApiKeyType => widget.type;
  List<String> _keys = [];
  int _activeIndex = 0;
  int? _editingIndex;
  int _retryCount = 0;
  bool get _isVertexAi => _selectedApiKeyType == ApiKeyType.vertexAi;

  @override
  void initState() {
    super.initState();
    _migrateAndLoadApiKeys();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _migrateAndLoadApiKeys() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();

      // Migrate legacy single 'api_key' to 'api_key_google'
      final legacyKey = prefs.getString('api_key');
      if (legacyKey != null && legacyKey.isNotEmpty) {
        final googleKey = prefs.getString('api_key_google');
        if (googleKey == null || googleKey.isEmpty) {
          await prefs.setString('api_key_google', legacyKey);
        }
      }

      // Migrate single key to multi-key format for all types
      for (final type in ApiKeyType.values) {
        final multiKeys = prefs.getString(type.multiStorageKey);
        if (multiKeys == null) {
          final singleKey = prefs.getString(type.storageKey);
          if (singleKey != null && singleKey.isNotEmpty) {
            await prefs.setString(
              type.multiStorageKey,
              jsonEncode([singleKey]),
            );
            await prefs.setInt(type.activeIndexKey, 0);
          }
        }
      }

      if (!mounted) return;
      await _loadKeysForType(_selectedApiKeyType);
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).apiKeyLoadFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadKeysForType(ApiKeyType type) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final multiKeys = prefs.getString(type.multiStorageKey);
    final activeIdx = prefs.getInt(type.activeIndexKey) ?? 0;

    if (multiKeys != null) {
      final List<dynamic> decoded = jsonDecode(multiKeys);
      _keys = decoded.cast<String>();
    } else {
      _keys = [];
    }

    _activeIndex = _keys.isEmpty ? 0 : activeIdx.clamp(0, _keys.length - 1);
    _editingIndex = null;
    _apiKeyController.clear();
    if (widget.showRetry) {
      _retryCount = await ProviderRetrySettings.read(type.prefsKey);
    }

    if (mounted) setState(() {});
  }

  Future<void> _saveKeys() async {
    final type = _selectedApiKeyType;
    final keys = List<String>.of(_keys);
    final active = _activeIndex;
    final prefs = await SharedPreferences.getInstance();
    if (keys.isEmpty) {
      await prefs.remove(type.multiStorageKey);
      await prefs.remove(type.activeIndexKey);
      await prefs.remove(type.storageKey);
      if (type == ApiKeyType.googleAiStudio) await prefs.remove('api_key');
    } else {
      await prefs.setString(type.multiStorageKey, jsonEncode(keys));
      await prefs.setInt(type.activeIndexKey, active);
      await prefs.setString(type.storageKey, keys[active]);
      if (type == ApiKeyType.googleAiStudio) {
        await prefs.setString('api_key', keys[active]);
      }
    }
  }

  Future<void> _saveOrUpdateKey() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    try {
      final key = _apiKeyController.text.trim();

      // Validate API key before saving (skip for types that incur API costs)
      const costFreeTypes = [ApiKeyType.openai, ApiKeyType.vertexAi];
      if (costFreeTypes.contains(_selectedApiKeyType)) {
        final validationError = await AiService.validateApiKey(
          _selectedApiKeyType.prefsKey,
          key,
        );
        if (validationError != null) {
          if (mounted) {
            await CommonDialog.showInfo(
              context: context,
              title: AppLocalizations.of(context).apiKeyValidationFailed,
              content: validationError,
            );
          }
          return;
        }
      }

      if (!mounted) return;
      if (_editingIndex != null) {
        _keys[_editingIndex!] = key;
        if (_keys.length == 1) _activeIndex = 0;
      } else {
        _keys.add(key);
        if (_keys.length == 1) _activeIndex = 0;
      }

      await _saveKeys();
      if (!mounted) return;

      _editingIndex = null;
      _apiKeyController.clear();

      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).tutorialApiKeySaved(_selectedApiKeyType.displayName),
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).tutorialApiKeySaveFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteKey(int index) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.commonDeleteConfirmTitle,
      content: l10n.chatModelApiKeyDeleteContent,
      confirmText: l10n.commonDelete,
      isDestructive: true,
    );

    if (!mounted || confirmed != true) return;

    setState(() => _isLoading = true);
    try {
      _keys.removeAt(index);

      if (index < _activeIndex) {
        _activeIndex--;
      } else if (index == _activeIndex && _activeIndex >= _keys.length) {
        _activeIndex = _keys.isEmpty ? 0 : _keys.length - 1;
      }

      if (_editingIndex == index) {
        _editingIndex = null;
        _apiKeyController.clear();
      } else if (_editingIndex != null && _editingIndex! > index) {
        _editingIndex = _editingIndex! - 1;
      }

      await _saveKeys();

      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.apiKeyDeleted,
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.apiKeyDeleteFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _setActiveKey(int index) async {
    if (_keys.length <= 1 || _isLoading || index == _activeIndex) return;

    setState(() {
      _activeIndex = index;
      _isLoading = true;
    });
    try {
      await _saveKeys();
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }

    if (mounted) {
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).apiKeyActivated(index + 1),
      );
    }
  }

  void _startEditing(int index) {
    setState(() {
      _editingIndex = index;
      _apiKeyController.text = _keys[index];
    });
  }

  void _cancelEditing() {
    setState(() {
      _editingIndex = null;
      _apiKeyController.clear();
    });
  }

  Future<void> _pickVertexAiJsonFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    if (!mounted || result == null || result.files.single.bytes == null) return;

    setState(() => _isLoading = true);
    try {
      final jsonString = utf8.decode(result.files.single.bytes!);

      // Validate JSON structure
      final validationError =
          await VertexAuthService.validateServiceAccountJson(jsonString);
      if (validationError != null) {
        if (mounted) {
          await CommonDialog.showInfo(
            context: context,
            title: AppLocalizations.of(context).chatModelVertexValidationFailed,
            content: validationError,
          );
        }
        return;
      }

      if (!mounted) return;
      if (_editingIndex != null) {
        _keys[_editingIndex!] = jsonString;
        if (_keys.length == 1) _activeIndex = 0;
      } else {
        _keys.add(jsonString);
        if (_keys.length == 1) _activeIndex = 0;
      }

      await _saveKeys();
      if (!mounted) return;

      _editingIndex = null;
      _apiKeyController.clear();

      if (mounted) {
        final email = VertexAuthService.extractClientEmail(jsonString) ?? '';
        CommonDialog.showSnackBar(
          context: context,
          message:
              '${AppLocalizations.of(context).tutorialVertexSaved} ($email)',
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).tutorialJsonReadFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _vertexAiKeyLabel(String jsonString) {
    final projectId = VertexAuthService.extractProjectId(jsonString);
    final email = VertexAuthService.extractClientEmail(jsonString);
    if (projectId != null && email != null) {
      return '$projectId\n$email';
    }
    return AppLocalizations.of(context).apiKeyServiceAccountLabel;
  }

  String _obscureKey(String key) {
    if (key.length <= 8) return '•' * key.length;
    return '${key.substring(0, 4)}${'•' * (key.length - 8)}${key.substring(key.length - 4)}';
  }

  Future<void> _setRetryCount(int count) async {
    setState(() => _retryCount = count);
    await ProviderRetrySettings.write(_selectedApiKeyType.prefsKey, count);
  }

  Widget _buildRetrySetting() {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CommonTitleMedium(text: l10n.customModelRetrySection),
        const SizedBox(height: 4),
        Text(
          l10n.apiKeyRetryDescription,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.customModelRetryCount,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('retryCountDecrease'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed:
                  _retryCount > 0
                      ? () => _setRetryCount(_retryCount - 1)
                      : null,
            ),
            SizedBox(
              width: 32,
              child: Text(
                '$_retryCount',
                key: const ValueKey('retryCountValue'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('retryCountIncrease'),
              icon: const Icon(Icons.add_circle_outline),
              onPressed:
                  _retryCount < ProviderRetrySettings.maxRetries
                      ? () => _setRetryCount(_retryCount + 1)
                      : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeyList() {
    if (_keys.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          AppLocalizations.of(context).chatModelNoApiKey,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      children: List.generate(_keys.length, (index) {
        final isActive = index == _activeIndex;
        final isEditing = _editingIndex == index;

        return Card(
          color:
              isEditing
                  ? Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.3)
                  : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setActiveKey(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Semantics(
                      checked: isActive,
                      inMutuallyExclusiveGroup: true,
                      child: Icon(
                        isActive
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color:
                            isActive
                                ? Theme.of(context).colorScheme.primary
                                : null,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.of(context).apiKeyNumber(index + 1),
                          style: Theme.of(
                            context,
                          ).textTheme.labelSmall?.copyWith(
                            color:
                                isActive
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          _isVertexAi
                              ? _vertexAiKeyLabel(_keys[index])
                              : _obscureKey(_keys[index]),
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: _isVertexAi ? 2 : 1,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    onPressed: () => _startEditing(index),
                    tooltip: AppLocalizations.of(context).commonEdit,
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => _deleteKey(index),
                    tooltip: AppLocalizations.of(context).commonDelete,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.showRetry) CommonTitleMedium(text: l10n.settingsApiKey),
          _buildKeyList(),
          const SizedBox(height: 16),
          if (_isVertexAi) ...[
            CommonButton.filled(
              onPressed: _isLoading ? null : _pickVertexAiJsonFile,
              icon: _editingIndex != null ? Icons.refresh : Icons.upload_file,
              label:
                  _editingIndex != null
                      ? l10n.tutorialReRegister
                      : l10n.tutorialVertexImport,
            ),
            if (_editingIndex != null) ...[
              const SizedBox(height: 8),
              CommonButton.outlined(
                onPressed: _cancelEditing,
                icon: Icons.close,
                label: l10n.commonCancel,
              ),
            ],
          ] else ...[
            CommonCustomTextField(
              controller: _apiKeyController,
              label:
                  _editingIndex != null
                      ? l10n.apiKeyNumber(_editingIndex! + 1)
                      : l10n.chatModelNewApiKey,
              hintText: l10n.tutorialApiKeyHint,
              maxLines: 1,
              obscureText: true,
              enableObscureToggle: true,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return l10n.tutorialApiKeyEmpty;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (_editingIndex != null) ...[
                  Expanded(
                    child: CommonButton.outlined(
                      onPressed: _cancelEditing,
                      icon: Icons.close,
                      label: l10n.commonCancel,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: CommonButton.filled(
                    onPressed: _isLoading ? null : _saveOrUpdateKey,
                    icon: _editingIndex != null ? Icons.save : Icons.add,
                    label:
                        _editingIndex != null
                            ? l10n.commonSave
                            : l10n.chatModelKeyAdd,
                  ),
                ),
              ],
            ),
          ],
          if (widget.showRetry) ...[
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
            _buildRetrySetting(),
          ],
        ],
      ),
    );
  }
}
