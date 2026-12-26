import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/app_localizations.dart';
import '../../models/chat/chat_model.dart';
import '../../models/chat/unified_model.dart';
import '../../providers/chat_model_provider.dart';
import '../../services/vertex_auth_service.dart';
import '../../utils/common_dialog.dart';
import '../settings/api_key_screen.dart';

class _HelpStep {
  final String label;
  final String? url;
  const _HelpStep(this.label, [this.url]);
}

const String _tutorialCompletedKey = 'tutorial_completed';
const String showAgentHighlightKey = 'show_agent_highlight';

Future<bool> isTutorialCompleted() async {
  final prefs = await SharedPreferences.getInstance();

  if (prefs.get(_tutorialCompletedKey) == true) return true;

  bool hasValue(Object? value) => value is String && value.trim().isNotEmpty;
  bool containsEntry(String key, bool Function(Object?) accept) {
    final value = prefs.get(key);
    if (value is! String) return false;
    try {
      final decoded = jsonDecode(value);
      return decoded is List && decoded.any(accept);
    } on FormatException {
      // A damaged preference must not strand the user on the splash screen.
      return false;
    }
  }

  if (hasValue(prefs.get('api_key'))) return true;
  for (final type in ApiKeyType.values) {
    if (hasValue(prefs.get(type.storageKey)) ||
        containsEntry(type.multiStorageKey, hasValue)) {
      return true;
    }
  }
  return containsEntry('custom_models', (entry) =>
      entry is Map && hasValue(entry['id']));
}

Future<void> setTutorialCompleted() async {
  final prefs = await SharedPreferences.getInstance();
  if (!await prefs.setBool(showAgentHighlightKey, true) ||
      !await prefs.setBool(_tutorialCompletedKey, true)) {
    throw StateError('Could not persist tutorial completion');
  }
}

/// Provider → recommended models mapping
class _ProviderModels {
  final ChatModelProvider provider;
  final List<ChatModel> mainCandidates;
  final List<ChatModel> subCandidates;
  final ChatModel defaultMain;
  final ChatModel defaultSub;

  const _ProviderModels({
    required this.provider,
    required this.mainCandidates,
    required this.subCandidates,
    required this.defaultMain,
    required this.defaultSub,
  });
}

final Map<ApiKeyType, _ProviderModels> _providerModelMap = {
  ApiKeyType.googleAiStudio: _ProviderModels(
    provider: ChatModelProvider.googleAIStudio,
    mainCandidates: [
      ChatModel.geminiPro31Preview,
      ChatModel.geminiPro25,
    ],
    subCandidates: [
      ChatModel.geminiFlash3Preview,
      ChatModel.geminiFlashLite31,
      ChatModel.geminiFlash25,
      ChatModel.geminiFlashLite25,
    ],
    defaultMain: ChatModel.geminiPro31Preview,
    defaultSub: ChatModel.geminiFlash3Preview,
  ),
  ApiKeyType.vertexAi: _ProviderModels(
    provider: ChatModelProvider.vertexAi,
    mainCandidates: [
      ChatModel.vertexGeminiPro31Preview,
      ChatModel.vertexGeminiPro31,
      ChatModel.vertexGeminiPro25,
    ],
    subCandidates: [
      ChatModel.vertexGeminiFlash3Preview,
      ChatModel.vertexGeminiFlashLite31,
      ChatModel.vertexGeminiFlash25,
      ChatModel.vertexGeminiFlashLite25,
    ],
    defaultMain: ChatModel.vertexGeminiPro31Preview,
    defaultSub: ChatModel.vertexGeminiFlash3Preview,
  ),
  ApiKeyType.openai: _ProviderModels(
    provider: ChatModelProvider.openai,
    mainCandidates: [
      ChatModel.gpt54,
      ChatModel.gpt41,
      ChatModel.gpt62Sol,
    ],
    subCandidates: [
      ChatModel.gpt54Mini,
      ChatModel.gpt54Nano,
      ChatModel.gpt41Mini,
      ChatModel.gpt41Nano,
    ],
    defaultMain: ChatModel.gpt54,
    defaultSub: ChatModel.gpt54Mini,
  ),
  ApiKeyType.anthropic: _ProviderModels(
    provider: ChatModelProvider.anthropic,
    mainCandidates: [
      ChatModel.claudeSonnet46,
      ChatModel.claudeOpus46,
      ChatModel.claudeSonnet45,
      ChatModel.claudeOpus45,
    ],
    subCandidates: [
      ChatModel.claudeHaiku45,
      ChatModel.claudeSonnet46,
      ChatModel.claudeSonnet45,
      ChatModel.claudeHaiku55,
    ],
    defaultMain: ChatModel.claudeSonnet46,
    defaultSub: ChatModel.claudeHaiku45,
  ),
};

({String main, String sub}) _providerDescriptions(
  ApiKeyType type,
  AppLocalizations l10n,
) {
  switch (type) {
    case ApiKeyType.googleAiStudio:
    case ApiKeyType.vertexAi:
      return (main: l10n.tutorialMainDescGemini, sub: l10n.tutorialSubDescGemini);
    case ApiKeyType.openai:
      return (main: l10n.tutorialMainDescOpenai, sub: l10n.tutorialSubDescOpenai);
    case ApiKeyType.anthropic:
      return (
        main: l10n.tutorialMainDescAnthropic,
        sub: l10n.tutorialSubDescAnthropic
      );
  }
}

class TutorialScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const TutorialScreen({super.key, required this.onComplete});

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends State<TutorialScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  static const int _totalPages = 4;

  // API key state
  ApiKeyType _selectedApiKeyType = ApiKeyType.googleAiStudio;
  final _apiKeyController = TextEditingController();
  bool _isApiKeySaving = false;
  bool _apiKeySaved = false;
  bool _isFinishing = false;

  bool get _busy => _isApiKeySaving || _isFinishing;
  bool get _hasPendingKey =>
      _currentPage == 1 && !_isVertexAi && !_apiKeySaved &&
      _apiKeyController.text.trim().isNotEmpty;

  bool get _isVertexAi => _selectedApiKeyType == ApiKeyType.vertexAi;

  // Model selection state
  late ChatModel _selectedMainModel;
  late ChatModel _selectedSubModel;

  @override
  void initState() {
    super.initState();
    _applyProviderDefaults();
  }

  void _applyProviderDefaults() {
    final pm = _providerModelMap[_selectedApiKeyType]!;
    _selectedMainModel = pm.defaultMain;
    _selectedSubModel = pm.defaultSub;
  }

  _ProviderModels get _currentProviderModels =>
      _providerModelMap[_selectedApiKeyType]!;

  @override
  void dispose() {
    _pageController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _nextPage() async {
    if (_busy) return;
    if (_hasPendingKey) {
      await _saveApiKey();
      if (!mounted || !_apiKeySaved) return;
    }
    if (_currentPage < _totalPages - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _onApiKeyTypeChanged(ApiKeyType type) {
    if (_busy || type == _selectedApiKeyType) return;
    setState(() {
      _selectedApiKeyType = type;
      _apiKeySaved = false;
      _apiKeyController.clear();
      _applyProviderDefaults();
    });
  }

  Future<void> _saveApiKey() async {
    if (_busy || _apiKeySaved || _isVertexAi) return;
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).tutorialApiKeyEmpty,
      );
      return;
    }
    setState(() => _isApiKeySaving = true);
    try {
      await _persistKey(_selectedApiKeyType, key);
    } finally {
      if (mounted) setState(() => _isApiKeySaving = false);
    }
  }

  Future<void> _pickVertexAiJsonFile() async {
    if (_busy || _apiKeySaved || !_isVertexAi) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isApiKeySaving = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (!mounted || result == null || result.files.single.bytes == null) return;
      final jsonString = utf8.decode(result.files.single.bytes!);

      final validationError =
          await VertexAuthService.validateServiceAccountJson(jsonString);
      if (validationError != null) {
        if (mounted) {
          await CommonDialog.showInfo(
            context: context,
            title: l10n.tutorialVertexValidationFailed,
            content: validationError,
          );
        }
        return;
      }

      if (!mounted || !_isVertexAi) return;
      await _persistKey(ApiKeyType.vertexAi, jsonString);
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.tutorialJsonReadFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _isApiKeySaving = false);
    }
  }

  Future<void> _persistKey(ApiKeyType type, String key) async {
    final l10n = AppLocalizations.of(context);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || type != _selectedApiKeyType) return;
      final saved = await prefs.setString(type.multiStorageKey, jsonEncode([key])) &&
          await prefs.setInt(type.activeIndexKey, 0) &&
          await prefs.setString(type.storageKey, key) &&
          (type != ApiKeyType.googleAiStudio || await prefs.setString('api_key', key));
      if (!saved) throw StateError('Storage write failed');

      if (mounted) {
        setState(() => _apiKeySaved = true);
        final label = type == ApiKeyType.vertexAi
            ? l10n.tutorialVertexSaved
            : l10n.tutorialApiKeySaved(type.displayName);
        CommonDialog.showSnackBar(context: context, message: label);
      }
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(context: context, message: l10n.tutorialSetupFailed);
      }
    }
  }

  Future<void> _saveModelsAndFinish() async {
    if (_busy) return;
    final pm = _currentProviderModels;
    final provider = context.read<ChatModelSettingsProvider>();
    setState(() => _isFinishing = true);
    try {
      await provider.setProvider(pm.provider);
      await provider.setModel(UnifiedModel.fromChatModel(_selectedMainModel));
      await provider.setSubProvider(pm.provider);
      await provider.setSubModel(UnifiedModel.fromChatModel(_selectedSubModel));
      await setTutorialCompleted();
      if (mounted) widget.onComplete();
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).tutorialSetupFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _isFinishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Progress indicator
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Row(
                children: List.generate(_totalPages, (index) {
                  return Expanded(
                    child: Container(
                      height: 3,
                      margin: EdgeInsets.only(
                        right: index < _totalPages - 1 ? 4 : 0,
                      ),
                      decoration: BoxDecoration(
                        color: index <= _currentPage
                            ? colorScheme.primary
                            : colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                }),
              ),
            ),

            // Pages
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (page) {
                  setState(() => _currentPage = page);
                },
                children: [
                  _scrollablePage(_buildWelcomePage(theme, colorScheme, l10n)),
                  _buildApiKeyPage(theme, colorScheme, l10n),
                  _buildModelSelectionPage(theme, colorScheme, l10n),
                  _scrollablePage(_buildCompletePage(theme, colorScheme, l10n)),
                ],
              ),
            ),

            // Navigation buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Row(
                mainAxisAlignment: _currentPage == 0
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (_currentPage > 0)
                    Flexible(
                      child: TextButton(
                        onPressed: _busy ? null : _previousPage,
                        child: Text(l10n.tutorialPrevious),
                      ),
                    ),
                  if (_currentPage < _totalPages - 1)
                    Flexible(
                      flex: 2,
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _apiKeyController,
                        builder: (context, value, _) => FilledButton(
                          onPressed: _busy ? null : _nextPage,
                          child: Text(_hasPendingKey ? l10n.tutorialSaveAndNext : l10n.tutorialNext),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _busy ? null : _saveModelsAndFinish,
                        child: Text(l10n.tutorialStart),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scrollablePage(Widget page) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: page,
        ),
      ),
    );
  }

  // Page 0: Welcome
  Widget _buildWelcomePage(
      ThemeData theme, ColorScheme colorScheme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.auto_awesome,
            size: 80,
            color: colorScheme.primary,
          ),
          const SizedBox(height: 32),
          Text(
            l10n.tutorialWelcomeTitle,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            l10n.tutorialWelcomeBody,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // Page 1: API Key
  Widget _buildApiKeyPage(
      ThemeData theme, ColorScheme colorScheme, AppLocalizations l10n) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            theme: theme,
            colorScheme: colorScheme,
            step: 1,
            title: l10n.tutorialApiKeyTitle,
            description: l10n.tutorialApiKeyDesc,
            l10n: l10n,
          ),
          const SizedBox(height: 20),

          // Provider selector
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ApiKeyType.values.map((type) {
                final isSelected = _selectedApiKeyType == type;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(type.displayName),
                    selected: isSelected,
                    onSelected: _busy || _apiKeySaved
                        ? null
                        : (_) => _onApiKeyTypeChanged(type),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 20),

          if (_isVertexAi) ...[
            // Vertex AI: JSON file upload
            SizedBox(
              width: double.infinity,
              child: _apiKeySaved
                  ? OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _apiKeySaved = false;
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.tutorialReRegister),
                    )
                  : FilledButton.icon(
                      onPressed: _isApiKeySaving ? null : _pickVertexAiJsonFile,
                      icon: _isApiKeySaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.upload_file),
                      label: Text(l10n.tutorialVertexImport),
                    ),
            ),
          ] else ...[
            // Text key input
            TextField(
              controller: _apiKeyController,
              obscureText: true,
              enabled: !_busy && !_apiKeySaved,
              decoration: InputDecoration(
                hintText: l10n.tutorialApiKeyHint,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: _apiKeySaved
                    ? Icon(Icons.check_circle, color: colorScheme.primary)
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: _apiKeySaved
                  ? OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _apiKeySaved = false;
                          _apiKeyController.clear();
                        });
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.tutorialReInput),
                    )
                  : FilledButton.icon(
                      onPressed: _isApiKeySaving ? null : _saveApiKey,
                      icon: _isApiKeySaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save),
                      label: Text(l10n.commonSave),
                    ),
            ),
          ],

          const SizedBox(height: 24),
          _buildApiKeyHelpCard(theme, colorScheme, l10n),
        ],
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _buildApiKeyHelpCard(
      ThemeData theme, ColorScheme colorScheme, AppLocalizations l10n) {
    final String helpTitle;
    final List<_HelpStep> steps;

    switch (_selectedApiKeyType) {
      case ApiKeyType.googleAiStudio:
        helpTitle = l10n.tutorialHelpGoogleAi;
        steps = [
          _HelpStep(l10n.tutorialStepGoogleAiAccess, 'https://aistudio.google.com'),
          _HelpStep(l10n.tutorialStepGoogleAiPayment),
          _HelpStep(l10n.tutorialStepGetApiKey),
          _HelpStep(l10n.tutorialStepCreateApiKey),
          _HelpStep(l10n.tutorialStepCopyKey),
        ];
      case ApiKeyType.vertexAi:
        helpTitle = l10n.tutorialHelpVertex;
        steps = [
          _HelpStep(l10n.tutorialStepVertexAccess, 'https://console.cloud.google.com'),
          _HelpStep(l10n.tutorialStepVertexBilling, 'https://console.cloud.google.com/billing'),
          _HelpStep(l10n.tutorialStepVertexServiceAccount),
          _HelpStep(l10n.tutorialStepVertexRole),
          _HelpStep(l10n.tutorialStepVertexCreateKey),
        ];
      case ApiKeyType.openai:
        helpTitle = l10n.tutorialHelpOpenai;
        steps = [
          _HelpStep(l10n.tutorialStepOpenaiAccess, 'https://platform.openai.com'),
          _HelpStep(l10n.tutorialStepApiKeysMenu),
          _HelpStep(l10n.tutorialStepCreateSecretKey),
          _HelpStep(l10n.tutorialStepCopyKey),
        ];
      case ApiKeyType.anthropic:
        helpTitle = l10n.tutorialHelpAnthropic;
        steps = [
          _HelpStep(l10n.tutorialStepAnthropicAccess, 'https://console.anthropic.com'),
          _HelpStep(l10n.tutorialStepApiKeysMenu),
          _HelpStep(l10n.tutorialStepAnthropicCreate),
          _HelpStep(l10n.tutorialStepCopyKey),
        ];
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline,
                  size: 18, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(helpTitle, style: theme.textTheme.titleSmall),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...steps.asMap().entries.map((entry) {
            final index = entry.key;
            final step = entry.value;
            final hasLink = step.url != null;

            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                onTap: hasLink ? () => _openUrl(step.url!) : null,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${index + 1}.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          step.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: hasLink
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                            decoration: hasLink
                                ? TextDecoration.underline
                                : null,
                            decorationColor:
                                hasLink ? colorScheme.primary : null,
                          ),
                        ),
                      ),
                      if (hasLink)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.open_in_new,
                            size: 12,
                            color: colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // Page 2: Model selection (main + sub)
  Widget _buildModelSelectionPage(
      ThemeData theme, ColorScheme colorScheme, AppLocalizations l10n) {
    final pm = _currentProviderModels;
    final descriptions = _providerDescriptions(_selectedApiKeyType, l10n);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            theme: theme,
            colorScheme: colorScheme,
            step: 2,
            title: l10n.tutorialModelTitle,
            description: l10n.tutorialModelDesc,
            l10n: l10n,
          ),
          const SizedBox(height: 20),

          // Provider selector
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ApiKeyType.values.map((type) {
                final isSelected = _selectedApiKeyType == type;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(type.displayName),
                    selected: isSelected,
                    onSelected: (_) {
                      if (!isSelected) _onApiKeyTypeChanged(type);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 20),

          // Main model
          Row(
            children: [
              Icon(Icons.star, size: 20, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(l10n.tutorialMainModel, style: theme.textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            descriptions.main,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          ...(pm.mainCandidates.map((model) => _buildModelOption(
                theme: theme,
                colorScheme: colorScheme,
                model: model,
                isSelected: _selectedMainModel == model,
                recommended: model == pm.defaultMain,
                onTap: () => setState(() => _selectedMainModel = model),
                l10n: l10n,
              ))),

          const SizedBox(height: 28),

          // Sub model
          Row(
            children: [
              Icon(Icons.flash_on, size: 20, color: colorScheme.secondary),
              const SizedBox(width: 8),
              Text(l10n.tutorialSubModel, style: theme.textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            descriptions.sub,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          ...(pm.subCandidates.map((model) => _buildModelOption(
                theme: theme,
                colorScheme: colorScheme,
                model: model,
                isSelected: _selectedSubModel == model,
                recommended: model == pm.defaultSub,
                onTap: () => setState(() => _selectedSubModel = model),
                l10n: l10n,
              ))),
        ],
      ),
    );
  }

  // Page 3: Complete
  Widget _buildCompletePage(
      ThemeData theme, ColorScheme colorScheme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 80,
            color: colorScheme.primary,
          ),
          const SizedBox(height: 32),
          Text(
            l10n.tutorialCompleteTitle,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            l10n.tutorialCompleteSubtitle,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.auto_awesome,
                        color: colorScheme.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.tutorialAgentBoxTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.tutorialAgentBoxSubtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.tutorialAgentBoxBody,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepHeader({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required int step,
    required String title,
    required String description,
    required AppLocalizations l10n,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: colorScheme.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            l10n.tutorialStep(step),
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildModelOption({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required ChatModel model,
    required bool isSelected,
    required bool recommended,
    required VoidCallback onTap,
    required AppLocalizations l10n,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.5)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color:
                      isSelected ? colorScheme.primary : colorScheme.outline,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              model.displayName,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (recommended) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: colorScheme.tertiary
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                l10n.tutorialModelRecommended,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.tertiary,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _modelPriceLabel(model, l10n),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _modelPriceLabel(ChatModel model, AppLocalizations l10n) {
    final p = model.pricing;
    return l10n.tutorialModelPrice('\$${p.inputPrice}', '\$${p.outputPrice}');
  }
}
