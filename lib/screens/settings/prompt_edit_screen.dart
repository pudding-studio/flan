import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../constants/ui_constants.dart';
import '../../constants/ai_model_constants.dart';
import '../../database/database_helper.dart';
import '../../database/prompt_persistence.dart';
import '../../models/prompt/chat_prompt.dart';
import '../../models/prompt/prompt_item.dart';
import '../../models/prompt/prompt_item_folder.dart';
import '../../models/prompt/prompt_parameters.dart';
import '../../services/prompt_translation_service.dart';
import '../../services/prompt_output_format.dart';
import '../../services/prompt_log_merge.dart';
import '../../widgets/settings/prompt_log_import.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/common/common_custom_text_field.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/common_dropdown_button.dart';
import '../../widgets/common/common_edit_text.dart';
import '../../widgets/common/common_info_box.dart';
import '../../widgets/common/common_parameter_field.dart';
import '../../widgets/common/common_title_medium.dart';
import '../../models/prompt/prompt_condition.dart';
import '../../models/prompt/prompt_condition_preset.dart';
import '../../models/prompt/prompt_regex_rule.dart';
import 'tabs/prompt_items_tab.dart';
import '../../widgets/common/prompt_parameters_editor.dart';
import 'tabs/prompt_other_settings_tab.dart';
import 'tabs/prompt_regex_tab.dart';

class PromptEditScreen extends StatefulWidget {
  final ChatPrompt? prompt;

  // The template provides initial content only. Saving creates a new row.
  final ChatPrompt? template;

  const PromptEditScreen({super.key, this.prompt, this.template})
      : assert(prompt == null || template == null);

  @override
  State<PromptEditScreen> createState() => _PromptEditScreenState();
}

class _PromptEditScreenState extends State<PromptEditScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  final DatabaseHelper _db = DatabaseHelper.instance;
  bool _isLoading = true;

  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  String _selectedModel = AIModelConstants.all;

  PromptParameters _parameters = const PromptParameters();

  final List<PromptItemFolder> _folders = [];
  final List<PromptItem> _standaloneItems = [];
  final Map<int, TextEditingController> _contentControllers = {};
  final Map<int, TextEditingController> _contentEnglishControllers = {};
  // Snapshot of native-language content at the time each item's English
  // translation was last generated. Used for diff-only re-translation — only
  // items whose current native text differs from this snapshot (or whose
  // English is still empty) get re-sent to the auxiliary model.
  final Map<int, String> _lastTranslatedNative = {};
  PromptLanguageTab _selectedPromptLang = PromptLanguageTab.native;
  bool _useEnglishPrompt = false;
  bool _isTranslating = false;
  int _nextTempId = -1;
  int _getNextTempId() => _nextTempId--;
  int _nextFolderTempId = -1;
  int _getNextFolderTempId() => _nextFolderTempId--;

  // Regex rules
  final List<PromptRegexRule> _regexRules = [];
  final Map<int, TextEditingController> _regexPatternControllers = {};
  final Map<int, TextEditingController> _regexReplacementControllers = {};
  int _nextRegexTempId = -1;
  int _getNextRegexTempId() => _nextRegexTempId--;

  // Conditions
  final List<PromptCondition> _conditions = [];
  int _nextConditionTempId = -1;
  int _getNextConditionTempId() => _nextConditionTempId--;
  int _nextConditionOptionTempId = -1;
  int _getNextConditionOptionTempId() => _nextConditionOptionTempId--;
  bool _conditionsSectionExpanded = true;

  // Presets
  final List<PromptConditionPreset> _presets = [];
  int _nextPresetTempId = -1;
  int _getNextPresetTempId() => _nextPresetTempId--;
  bool _presetsSectionExpanded = true;

  // Parameter controllers
  final _maxInputTokensController = TextEditingController();
  final _maxOutputTokensController = TextEditingController();
  final _thinkingTokensController = TextEditingController();
  final _thinkingMaxTokensController = TextEditingController();
  final _defaultVariablesController = TextEditingController();

  bool get _isEditing => widget.prompt != null;
  bool get _isReadOnly => false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    try {
      final source = widget.prompt ?? widget.template;
      if (source != null) {
        await _loadPromptData(source);
      } else {
        _initDefaultItems(AppLocalizations.of(context));
      }
      if (!mounted) return;
      if (!_presets.any((p) => p.isDefault)) {
        _presets.insert(0, PromptConditionPreset(
          id: _getNextPresetTempId(),
          name: AppLocalizations.of(context).promptEditDefaultName,
          isDefault: true,
          order: 0,
        ));
      }
      setState(() => _isLoading = false);
    } catch (error) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).characterEditDataLoadFailed(error.toString()),
      );
      Navigator.maybePop(context);
    }
  }

  void _initDefaultItems(AppLocalizations l10n) {
    final folder = PromptItemFolder(
      id: _getNextFolderTempId(),
      name: l10n.promptTemplateSystem,
      order: 0,
      isExpanded: true,
    );
    _folders.add(folder);
    final sections = [
      (l10n.promptTemplateCharacter,
       'You are {{char}}.\n{{char_description}}\n\n'
       'Respond in character as {{char}}, maintaining consistent personality and speech patterns.'),
      (l10n.promptTemplateUser, '{{user}}\n{{user_description}}'),
      (l10n.characterEditTabLorebook, '{{character_book}}'),
      (l10n.chatRoomStartSetting, '{{start_setting}}\n{{start_message}}'),
      (l10n.drawerChatMemo, '{{chat_memo}}'),
      (l10n.promptTemplateSummary, '{{chat_historys}}'),
    ];
    for (final (name, content) in sections) {
      folder.items.add(PromptItem(
        id: _getNextTempId(),
        folderId: folder.id,
        role: PromptRole.system,
        name: name,
        content: content,
        order: folder.items.length,
      ));
    }
    _standaloneItems.addAll([
      PromptItem(
        id: _getNextTempId(),
        role: PromptRole.chat,
        name: l10n.promptTemplateHistory,
        content: '',
        order: 1,
        recentChatCount: 40,
      ),
      PromptItem(
        id: _getNextTempId(),
        role: PromptRole.system,
        name: l10n.promptTemplateInstruction,
        content: "[System: Continue the roleplay. Stay in character as {{char}}. "
            "Respond naturally to {{user}}'s latest message.]",
        order: 2,
      ),
    ]);
    for (final item in [...folder.items, ..._standaloneItems]) {
      _contentControllers[item.id!] = TextEditingController(text: item.content);
      _contentEnglishControllers[item.id!] = TextEditingController();
    }
  }

  Future<void> _loadPromptData(ChatPrompt prompt) async {
    if (_isEditing) {
      _nameController.text = prompt.name;
      _descriptionController.text = prompt.description ?? '';
    }
    _selectedModel = prompt.supportedModel;
    _parameters = prompt.parameters ?? const PromptParameters();
    _useEnglishPrompt = prompt.useEnglishPrompt;
    _selectedPromptLang = _useEnglishPrompt
        ? PromptLanguageTab.english
        : PromptLanguageTab.native;

    // Load parameter values to controllers
    _maxInputTokensController.text = _parameters.maxInputTokens?.toString() ?? '';
    _maxOutputTokensController.text = _parameters.maxOutputTokens?.toString() ?? '';
    _thinkingTokensController.text = _parameters.thinkingTokens?.toString() ?? '';
    _thinkingMaxTokensController.text = _parameters.thinkingMaxTokens?.toString() ?? '';
    _defaultVariablesController.text = _parameters.defaultVariables ?? '';

    // Load folders and their items
    final folders = await _db.readPromptItemFolders(prompt.id!);
    for (var folder in folders) {
      final folderItems = await _db.readPromptItemsByFolder(folder.id!);
      if (!mounted) return;
      folder.items.addAll(folderItems);
      for (var item in folderItems) {
        _contentControllers[item.id!] = TextEditingController(text: item.content);
        _contentEnglishControllers[item.id!] =
            TextEditingController(text: item.contentEnglish ?? '');
        if ((item.contentEnglish ?? '').isNotEmpty) {
          _lastTranslatedNative[item.id!] = item.content;
        }
      }
    }
    _folders.addAll(folders);

    // Load standalone items (items without folder)
    final standaloneItems = await _db.readStandalonePromptItems(prompt.id!);
    if (!mounted) return;
    _standaloneItems.addAll(standaloneItems);
    for (var item in standaloneItems) {
      _contentControllers[item.id!] = TextEditingController(text: item.content);
      _contentEnglishControllers[item.id!] =
          TextEditingController(text: item.contentEnglish ?? '');
      if ((item.contentEnglish ?? '').isNotEmpty) {
        _lastTranslatedNative[item.id!] = item.content;
      }
    }

    // Load regex rules
    final regexRules = await _db.readPromptRegexRules(prompt.id!);
    if (!mounted) return;
    _regexRules.addAll(regexRules);
    for (var rule in regexRules) {
      _regexPatternControllers[rule.id!] = TextEditingController(text: rule.pattern);
      _regexReplacementControllers[rule.id!] = TextEditingController(text: rule.replacement);
    }

    // Load conditions
    final conditions = await _db.readPromptConditions(prompt.id!);
    for (var condition in conditions) {
      final options = await _db.readPromptConditionOptions(condition.id!);
      condition.options.addAll(options);
    }
    _conditions.addAll(conditions);

    // Load presets
    final presets = await _db.readPromptConditionPresets(prompt.id!);
    for (var preset in presets) {
      final values = await _db.readPromptConditionPresetValues(preset.id!);
      preset.values.addAll(values);
    }
    _presets.addAll(presets);

  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    for (var controller in _contentControllers.values) {
      controller.dispose();
    }
    for (var controller in _contentEnglishControllers.values) {
      controller.dispose();
    }
    _maxInputTokensController.dispose();
    _maxOutputTokensController.dispose();
    _thinkingTokensController.dispose();
    _thinkingMaxTokensController.dispose();
    _defaultVariablesController.dispose();
    for (var controller in _regexPatternControllers.values) {
      controller.dispose();
    }
    for (var controller in _regexReplacementControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _syncParametersFromControllers() {
    // TextField controller 값을 _parameters에 동기화
    final maxInputTokens = _maxInputTokensController.text.isEmpty
        ? null
        : int.tryParse(_maxInputTokensController.text);
    final maxOutputTokens = _maxOutputTokensController.text.isEmpty
        ? null
        : int.tryParse(_maxOutputTokensController.text);
    final thinkingTokens = _thinkingTokensController.text.isEmpty
        ? null
        : int.tryParse(_thinkingTokensController.text);
    final thinkingMaxTokens = _thinkingMaxTokensController.text.isEmpty
        ? null
        : int.tryParse(_thinkingMaxTokensController.text);

    _parameters = _parameters.copyWith(
      maxInputTokens: maxInputTokens,
      maxOutputTokens: maxOutputTokens,
      thinkingTokens: thinkingTokens,
      thinkingMaxTokens: thinkingMaxTokens,
      defaultVariables: _defaultVariablesController.text.trim().isEmpty
          ? null
          : _defaultVariablesController.text.trim(),
    );
  }

  Future<void> _savePrompt() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    await Future.delayed(Duration.zero);

    if (!mounted || _isLoading) return;
    if (!_formKey.currentState!.validate() || _nameController.text.trim().isEmpty) {
      _tabController.animateTo(0);
      return;
    }

    // Controller 값을 parameters에 반영
    _syncParametersFromControllers();

    setState(() => _isLoading = true);

    try {
      final db = await _db.database;
      if (!mounted) return;
      final description = _descriptionController.text.trim();
      PromptItem currentItem(PromptItem item) => item.copyWith(
        content: _contentControllers[item.id]!.text.trim(),
        contentEnglish: _contentEnglishControllers[item.id]?.text.trim() ?? '',
      );
      await PromptPersistence(db).save(
        prompt: ChatPrompt(
          sourceData: (widget.prompt ?? widget.template)?.sourceData,
          id: widget.prompt?.id,
          name: _nameController.text.trim(),
          description: description.isEmpty ? null : description,
          supportedModel: _selectedModel,
          parameters: _parameters,
          useEnglishPrompt: _useEnglishPrompt,
        ),
        conditions: _conditions,
        presets: _presets,
        folders: [
          for (final folder in _folders)
            folder.copyWith(items: folder.items.map(currentItem).toList()),
        ],
        standalone: _standaloneItems.map(currentItem).toList(),
        rules: [
          for (final rule in _regexRules)
            rule.copyWith(
              pattern: _regexPatternControllers[rule.id]?.text ?? rule.pattern,
              replacement: _regexReplacementControllers[rule.id]?.text ?? rule.replacement,
            ),
        ],
      );

      if (mounted) {
        final l10n = AppLocalizations.of(context);
        CommonDialog.showSnackBar(
          context: context,
          message: _isEditing ? l10n.promptEditUpdated : l10n.promptEditCreated,
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).promptEditSaveFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  int _getNextMixedOrder() {
    int maxOrder = -1;
    for (final folder in _folders) {
      if (folder.order > maxOrder) maxOrder = folder.order;
    }
    for (final item in _standaloneItems) {
      if (item.order > maxOrder) maxOrder = item.order;
    }
    return maxOrder + 1;
  }

  bool _importingPrompt = false;

  Future<void> _importPrompt(
    PromptItem? target,
    PromptPaste? paste, {
    bool fromMain = false,
  }) async {
    if (!mounted ||
        _importingPrompt ||
        _isLoading ||
        _isReadOnly ||
        _isTranslating) {
      return;
    }
    _importingPrompt = true;
    final l = AppLocalizations.of(context);
    final english = _selectedPromptLang == PromptLanguageTab.english;
    final language = Localizations.localeOf(context).languageCode;
    try {
      final choice = await PromptLogImport.open(
        context,
        english: english,
        paste: paste,
        fromMain: fromMain,
      );
      if (!mounted || choice == null || _isLoading) return;
      if (choice.plain && paste != null) {
        final controllers = english
            ? _contentEnglishControllers
            : _contentControllers;
        controllers[target?.id]?.value = paste.edited;
        return;
      }
      final format = await PromptOutputFormat.main(language);
      if (!mounted || _isLoading) return;
      PromptItem draft(PromptItem item) => item.copyWith(
        content: _contentControllers[item.id]!.text,
        contentEnglish: _contentEnglishControllers[item.id]!.text,
      );
      final merged = mergeMainPrompt(
        format: format,
        folders: [
          for (final folder in _folders)
            folder.copyWith(items: folder.items.map(draft).toList()),
        ],
        standalone: _standaloneItems.map(draft).toList(),
        messages: choice.messages,
        english: english,
        overwrite: choice.overwrite,
        nextId: _getNextTempId,
        target: target?.id,
        insertAfter: paste?.wholeField == false,
      );
      if (merged == null) {
        CommonDialog.showSnackBar(
          context: context,
          message: l.promptLogDuplicate,
        );
        return;
      }
      final old = [
        ..._contentControllers.values,
        ..._contentEnglishControllers.values,
      ];
      setState(() {
        _folders
          ..clear()
          ..addAll(merged.folders);
        _standaloneItems
          ..clear()
          ..addAll(merged.standalone);
        _contentControllers.clear();
        _contentEnglishControllers.clear();
        for (final item in [
          ..._standaloneItems,
          for (final f in _folders) ...f.items,
        ]) {
          _contentControllers[item.id!] = TextEditingController(
            text: item.content,
          );
          _contentEnglishControllers[item.id!] = TextEditingController(
            text: item.contentEnglish,
          );
        }
        _lastTranslatedNative.removeWhere(
          (id, _) => !_contentControllers.containsKey(id),
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in old) {
          controller.dispose();
        }
      });
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(context: context, message: l.promptLogFailed);
      }
    } finally {
      _importingPrompt = false;
    }
  }

  void _addItem(PromptItemFolder? folder) {
    setState(() {
      final newItem = PromptItem(
        id: _getNextTempId(),
        role: PromptRole.system,
        content: '',
        order: folder != null ? folder.items.length : _getNextMixedOrder(),
        isExpanded: true,
      );
      _contentControllers[newItem.id!] = TextEditingController();
      _contentEnglishControllers[newItem.id!] = TextEditingController();

      if (folder != null) {
        final folderIndex = _folders.indexOf(folder);
        if (folderIndex != -1) {
          _folders[folderIndex].items.add(newItem);
        }
      } else {
        _standaloneItems.add(newItem);
      }
    });
  }

  void _addFolder() {
    final newFolderName = AppLocalizations.of(context).promptEditNewFolderName;
    setState(() {
      final newFolder = PromptItemFolder(
        id: _getNextFolderTempId(),
        name: newFolderName,
        order: _getNextMixedOrder(),
        isExpanded: true,
      );
      _folders.add(newFolder);
    });
  }

  Future<void> _deleteItem(PromptItem item) async {
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: item.name ?? item.role.displayName,
    );

    if (confirmed) {
      setState(() {
        // Check in standalone items
        if (_standaloneItems.remove(item)) {
          _contentControllers.remove(item.id)?.dispose();
          _contentEnglishControllers.remove(item.id)?.dispose();
          _lastTranslatedNative.remove(item.id);
          return;
        }

        // Check in folders
        for (var folder in _folders) {
          if (folder.items.remove(item)) {
            _contentControllers.remove(item.id)?.dispose();
            _contentEnglishControllers.remove(item.id)?.dispose();
            _lastTranslatedNative.remove(item.id);
            return;
          }
        }
      });
    }
  }

  Future<void> _deleteFolder(PromptItemFolder folder) async {
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: folder.name,
    );

    if (confirmed) {
      setState(() {
        int nextOrder = _getNextMixedOrder();
        for (var item in folder.items) {
          _standaloneItems.add(item.copyWithNullableFolderId(folderId: null, order: nextOrder++));
        }
        _folders.remove(folder);
      });
    }
  }

  void _moveItemToFolder(PromptItem item, PromptItemFolder? fromFolder, PromptItemFolder toFolder) {
    setState(() {
      // Remove from source
      if (fromFolder != null) {
        fromFolder.items.remove(item);
      } else {
        _standaloneItems.remove(item);
      }

      // Add to target folder
      final updatedItem = item.copyWithNullableFolderId(folderId: toFolder.id);
      toFolder.items.add(updatedItem);
    });
  }

  void _moveItemOutOfFolder(PromptItem item, PromptItemFolder fromFolder) {
    setState(() {
      fromFolder.items.remove(item);
      final updatedItem = item.copyWithNullableFolderId(
        folderId: null,
        order: _getNextMixedOrder(),
      );
      _standaloneItems.add(updatedItem);
    });
  }

  void _reorderItem(PromptItem item, int targetIndex, PromptItemFolder? folder) {
    setState(() {
      if (folder != null) {
        final list = folder.items;
        final fromIndex = list.indexOf(item);
        if (fromIndex != -1) {
          list.removeAt(fromIndex);
          final insertIndex = fromIndex < targetIndex ? targetIndex - 1 : targetIndex;
          list.insert(insertIndex, item);
        }
      } else {
        _reassignMixedOrder(movedItem: item, targetMixedIndex: targetIndex);
      }
    });
  }

  void _reorderFolder(PromptItemFolder folder, int targetMixedIndex) {
    setState(() {
      _reassignMixedOrder(movedFolder: folder, targetMixedIndex: targetMixedIndex);
    });
  }

  void _reassignMixedOrder({PromptItem? movedItem, PromptItemFolder? movedFolder, required int targetMixedIndex}) {
    final entries = <Object>[..._folders, ..._standaloneItems];
    entries.sort((a, b) {
      final orderA = a is PromptItemFolder ? a.order : (a as PromptItem).order;
      final orderB = b is PromptItemFolder ? b.order : (b as PromptItem).order;
      return orderA.compareTo(orderB);
    });

    final moved = movedItem ?? movedFolder!;
    final fromIndex = entries.indexOf(moved);
    if (fromIndex != -1) {
      entries.removeAt(fromIndex);
      final insertIndex = fromIndex < targetMixedIndex ? targetMixedIndex - 1 : targetMixedIndex;
      entries.insert(insertIndex.clamp(0, entries.length), moved);
    }

    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry is PromptItemFolder) {
        entry.order = i;
      } else if (entry is PromptItem) {
        final idx = _standaloneItems.indexOf(entry);
        if (idx != -1) {
          _standaloneItems[idx] = entry.copyWith(order: i);
        }
      }
    }
  }

  void _addRegexRule() {
    setState(() {
      final newRule = PromptRegexRule(
        id: _getNextRegexTempId(),
        name: '',
        target: RegexTarget.disabled,
        order: _regexRules.length,
        isExpanded: true,
      );
      _regexRules.add(newRule);
      _regexPatternControllers[newRule.id!] = TextEditingController();
      _regexReplacementControllers[newRule.id!] = TextEditingController();
    });
  }

  Future<void> _deleteRegexRule(PromptRegexRule rule) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: rule.name.isEmpty ? l10n.promptEditDefaultRuleName : rule.name,
    );

    if (confirmed) {
      setState(() {
        _regexRules.remove(rule);
        _regexPatternControllers.remove(rule.id)?.dispose();
        _regexReplacementControllers.remove(rule.id)?.dispose();
      });
    }
  }

  void _addCondition() {
    setState(() {
      _conditions.add(PromptCondition(
        id: _getNextConditionTempId(),
        name: '',
        type: ConditionType.toggle,
        order: _conditions.length,
        isExpanded: true,
      ));
    });
  }

  void _addPreset() {
    setState(() {
      _presets.add(PromptConditionPreset(
        id: _getNextPresetTempId(),
        name: '',
        isDefault: false,
        order: _presets.length,
        isExpanded: true,
      ));
    });
  }

  Future<void> _deletePreset(PromptConditionPreset preset) async {
    if (preset.isDefault) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: preset.name.isEmpty ? l10n.promptEditDefaultPresetName : preset.name,
    );

    if (confirmed) {
      setState(() {
        _presets.remove(preset);
      });
    }
  }

  Future<void> _translateToEnglish() async {
    if (_isTranslating) return;
    final l10n = AppLocalizations.of(context);

    // Snapshot current controller contents by item id across both folders and
    // standalone items. We translate by id so results map back to controllers
    // regardless of where the item lives.
    final currentNative = <int, String>{};
    final currentEnglish = <int, String>{};
    for (final folder in _folders) {
      for (final item in folder.items) {
        final id = item.id;
        if (id == null) continue;
        if (item.role == PromptRole.chat) continue;
        currentNative[id] = _contentControllers[id]?.text ?? '';
        currentEnglish[id] = _contentEnglishControllers[id]?.text ?? '';
      }
    }
    for (final item in _standaloneItems) {
      final id = item.id;
      if (id == null) continue;
      if (item.role == PromptRole.chat) continue;
      currentNative[id] = _contentControllers[id]?.text ?? '';
      currentEnglish[id] = _contentEnglishControllers[id]?.text ?? '';
    }

    final hasAnyContent =
        currentNative.values.any((s) => s.trim().isNotEmpty);
    if (!hasAnyContent) {
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.promptItemsTranslateEmpty,
      );
      return;
    }

    setState(() => _isTranslating = true);
    try {
      final translations = await PromptTranslationService().translateChanged(
        currentNative: currentNative,
        previousNative: _lastTranslatedNative,
        currentEnglish: currentEnglish,
      );

      if (translations.isEmpty) {
        if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: l10n.promptItemsTranslateSkipped,
          );
        }
        return;
      }

      translations.forEach((id, english) {
        _contentEnglishControllers[id]?.text = english;
        _lastTranslatedNative[id] = currentNative[id] ?? '';
      });

      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.promptItemsTranslateSuccess,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.promptItemsTranslateFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  Future<void> _deleteCondition(PromptCondition condition) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: condition.name.isEmpty ? l10n.promptEditDefaultConditionName : condition.name,
    );

    if (confirmed) {
      setState(() {
        _conditions.remove(condition);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: CommonAppBar(
        title: _isReadOnly
            ? l10n.promptEditTitleView
            : (_isEditing ? l10n.promptEditTitleEdit : l10n.promptEditTitleNew),
        actions: [
          if (!_isReadOnly) ...[
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.0),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              CommonAppBarIconButton(
                icon: Icons.check,
                onPressed: _savePrompt,
              ),
          ],
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            overlayColor: WidgetStateProperty.all(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            tabs: [
              Tab(text: l10n.promptEditTabBasic),
              Tab(text: l10n.promptEditTabParameters),
              Tab(text: l10n.promptEditTabPrompt),
              Tab(text: l10n.promptEditTabRegex),
              Tab(text: l10n.promptEditTabOther),
            ],
          ),
        ),
      ),
      body: _isLoading ? const SizedBox.shrink() : Form(
        key: _formKey,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildBasicInfoTab(),
            _buildParametersTab(),
            PromptItemsTab(
              folders: _folders,
              standaloneItems: _standaloneItems,
              contentControllers: _contentControllers,
              contentEnglishControllers: _contentEnglishControllers,
              selectedLanguage: _selectedPromptLang,
              useEnglishPrompt: _useEnglishPrompt,
              isTranslating: _isTranslating,
              onLanguageChanged: (lang) {
                setState(() => _selectedPromptLang = lang);
              },
              onUseEnglishPromptChanged: (value) {
                setState(() => _useEnglishPrompt = value);
              },
              onTranslateToEnglish: _translateToEnglish,
              readOnly: _isReadOnly,
              onUpdate: () => setState(() {}),
              onDeleteItem: _deleteItem,
              onDeleteFolder: _deleteFolder,
              onAddItem: _addItem,
              onAddFolder: _addFolder,
              onImportPrompt: _importPrompt,
              onMoveItemToFolder: _moveItemToFolder,
              onMoveItemOutOfFolder: _moveItemOutOfFolder,
              onReorderItem: _reorderItem,
              onReorderFolder: _reorderFolder,
              conditions: _conditions,
              conditionsSectionExpanded: _conditionsSectionExpanded,
              onConditionsSectionToggle: () =>
                  setState(() => _conditionsSectionExpanded = !_conditionsSectionExpanded),
              onAddCondition: _addCondition,
              onDeleteCondition: _deleteCondition,
              onUpdateConditions: () => setState(() {}),
              getNextConditionOptionTempId: _getNextConditionOptionTempId,
            ),
            PromptRegexTab(
              rules: _regexRules,
              patternControllers: _regexPatternControllers,
              replacementControllers: _regexReplacementControllers,
              readOnly: _isReadOnly,
              onUpdate: () => setState(() {}),
              onDeleteRule: _deleteRegexRule,
              onAddRule: _addRegexRule,
            ),
            PromptOtherSettingsTab(
              presets: _presets,
              conditions: _conditions,
              readOnly: _isReadOnly,
              onUpdate: () => setState(() {}),
              onDeletePreset: _deletePreset,
              onAddPreset: _addPreset,
              presetsSectionExpanded: _presetsSectionExpanded,
              onPresetsSectionToggle: () =>
                  setState(() => _presetsSectionExpanded = !_presetsSectionExpanded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBasicInfoTab() {
    final l10n = AppLocalizations.of(context);
    return IgnorePointer(
      ignoring: _isReadOnly,
      child: ListView(
          padding: const EdgeInsets.all(UIConstants.spacing20),
          children: [
            CommonCustomTextField(
              controller: _nameController,
              label: l10n.promptEditNameLabel,
              hintText: l10n.promptEditNameHint,
              maxLines: null,
              showCounter: true,
              validator: _isReadOnly
                  ? null
                  : (value) {
                      if (value == null || value.trim().isEmpty) {
                        return l10n.promptEditNameRequired;
                      }
                      return null;
                    },
            ),
            const SizedBox(height: UIConstants.spacing20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: CommonCustomTextField.labelHorizontalPadding),
                  child: Row(
                    children: [
                      CommonTitleMedium(text: l10n.promptEditDescriptionTitle),
                    ],
                  ),
                ),
                const SizedBox(height: CommonCustomTextField.labelBottomSpacing),
                CommonEditText(
                  controller: _descriptionController,
                  hintText: l10n.promptEditDescriptionHint,
                  size: CommonEditTextSize.medium,
                  maxLines: null,
                  minLines: 3,
                ),
              ],
            ),
          ],
      ),
    );
  }

  Widget _buildParametersTab() {
    final l10n = AppLocalizations.of(context);
    return IgnorePointer(
      ignoring: _isReadOnly,
      child: ListView(
        padding: const EdgeInsets.all(UIConstants.spacing20),
        children: [
          const CommonInfoBox(message: ''),
          const SizedBox(height: 24),
          CommonParameterTextField(
            label: l10n.promptEditMaxInputSize,
            helpText: l10n.promptEditMaxInputHelp,
            controller: _maxInputTokensController,
            onChanged: (value) {
              setState(() {
                _parameters = _parameters.copyWith(maxInputTokens: value);
              });
            },
          ),
          const SizedBox(height: UIConstants.spacing20),
          CommonParameterTextField(
            label: l10n.promptEditThinkingTokens,
            helpText: l10n.promptEditThinkingHelp,
            controller: _thinkingTokensController,
            showCheckbox: true,
            isChecked: _parameters.thinkingTokens != null,
            onCheckboxChanged: (checked) {
              setState(() {
                _parameters = _parameters.copyWith(thinkingTokens: checked ? 0 : null);
              });
            },
            onChanged: (value) {
              setState(() {
                _parameters = _parameters.copyWith(thinkingTokens: value);
              });
            },
          ),
          const SizedBox(height: UIConstants.spacing20),
          PromptParametersEditor(
            parameters: _parameters,
            maxOutputTokensController: _maxOutputTokensController,
            onChanged: (params) => setState(() => _parameters = params),
          ),
          const SizedBox(height: UIConstants.spacing20),
          _buildStopSequencesSection(),
          const SizedBox(height: 24),
          _buildThinkingSection(),
          const SizedBox(height: UIConstants.spacing20),
          _buildTemplateBehaviorSection(),
        ],
      ),
    );
  }

  /// Prompt-level template behavior that RisuAI presets rely on.
  Widget _buildTemplateBehaviorSection() {
    final l10n = AppLocalizations.of(context);
    Widget toggle({
      required String title,
      required String help,
      required bool? value,
      required PromptParameters Function(bool) update,
    }) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
        subtitle: Text(help, style: Theme.of(context).textTheme.bodySmall),
        value: value == true,
        onChanged: (checked) => setState(() => _parameters = update(checked)),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: CommonTitleMedium(text: l10n.promptEditTemplateBehavior),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  toggle(
                    title: l10n.promptEditUserMessageInChatHistory,
                    help: l10n.promptEditUserMessageInChatHistoryHelp,
                    value: _parameters.userMessageInChatHistory,
                    update: (v) => _parameters.copyWith(
                        userMessageInChatHistory: v ? true : null),
                  ),
                  toggle(
                    title: l10n.promptEditSendChatAsSystem,
                    help: l10n.promptEditSendChatAsSystemHelp,
                    value: _parameters.sendChatAsSystem,
                    update: (v) =>
                        _parameters.copyWith(sendChatAsSystem: v ? true : null),
                  ),
                  toggle(
                    title: l10n.promptEditSendName,
                    help: l10n.promptEditSendNameHelp,
                    value: _parameters.sendName,
                    update: (v) =>
                        _parameters.copyWith(sendName: v ? true : null),
                  ),
                  const SizedBox(height: 12),
                  CommonCustomTextField(
                    label: l10n.promptEditDefaultVariables,
                    helpText: l10n.promptEditDefaultVariablesHelp,
                    hintText: l10n.promptEditDefaultVariablesHint,
                    controller: _defaultVariablesController,
                    maxLines: 6,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStopSequencesSection() {
    final l10n = AppLocalizations.of(context);
    final sequences = _parameters.stopSequences ?? [];
    final controller = TextEditingController();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.promptEditStopStrings,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 8),
        if (sequences.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: sequences.asMap().entries.map((entry) {
              return Chip(
                label: Text(
                  entry.value,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                deleteIcon: const Icon(Icons.close, size: 16),
                onDeleted: _isReadOnly ? null : () {
                  setState(() {
                    final updated = List<String>.from(sequences)..removeAt(entry.key);
                    _parameters = _parameters.copyWith(
                      stopSequences: updated.isEmpty ? null : updated,
                    );
                  });
                },
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
        if (!_isReadOnly) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  style: Theme.of(context).textTheme.bodySmall,
                  decoration: InputDecoration(
                    hintText: l10n.promptEditStopStringsHint,
                    hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onSubmitted: (value) {
                    if (value.trim().isNotEmpty) {
                      setState(() {
                        final updated = List<String>.from(sequences)..add(value.trim());
                        _parameters = _parameters.copyWith(stopSequences: updated);
                      });
                      controller.clear();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.add, size: 20),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                onPressed: () {
                  if (controller.text.trim().isNotEmpty) {
                    setState(() {
                      final updated = List<String>.from(sequences)..add(controller.text.trim());
                      _parameters = _parameters.copyWith(stopSequences: updated);
                    });
                    controller.clear();
                  }
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildThinkingSection() {
    final l10n = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Row(
            children: [
              CommonTitleMedium(text: l10n.promptEditThinkingConfig),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Gemini',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CommonParameterTextField(
                    label: l10n.promptEditThinkingTokenCount,
                    helpText: l10n.promptEditThinkingTokenHelp,
                    controller: _thinkingMaxTokensController,
                    onChanged: (value) {
                      setState(() {
                        _parameters = _parameters.copyWith(thinkingMaxTokens: value);
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: CommonCustomTextField.labelHorizontalPadding),
                        child: CommonTitleMedium(text: l10n.promptEditThinkingLevel),
                      ),
                      const SizedBox(height: CommonCustomTextField.labelBottomSpacing),
                      CommonDropdownButton<ThinkingLevel>(
                        value: _parameters.thinkingLevel ?? ThinkingLevel.unspecified,
                        items: ThinkingLevel.values,
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _parameters = _parameters.copyWith(thinkingLevel: value);
                            });
                          }
                        },
                        labelBuilder: (level) => level.displayName,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
