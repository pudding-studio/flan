import '../../../utils/common_dialog.dart';
import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../database/database_helper.dart';
import '../../../models/chat/chat_room.dart';
import '../../../models/chat/chat_summary.dart';
import '../../../models/chat/unified_model.dart';
import '../../../models/character/character.dart';
import '../../../models/character/character_book_folder.dart';
import '../../../models/character/persona.dart';
import '../../../models/prompt/chat_prompt.dart';
import '../../../models/prompt/prompt_condition.dart';
import '../../../models/prompt/prompt_condition_option.dart';
import '../../../models/prompt/prompt_condition_preset.dart';
import '../../../models/prompt/prompt_condition_preset_value.dart';
import '../../../widgets/chat/feature_model_selector.dart';
import '../../../models/chat/model_preset.dart';
import '../../../providers/chat_background_provider.dart';
import '../../../providers/chat_model_provider.dart';
import '../../../models/chat/agent_entry.dart';
import '../../../widgets/common/common_dropdown_button.dart';
import '../../../widgets/common/common_edit_text.dart';
import '../../../widgets/common/common_field_section.dart';
import 'drawer_agent_panel.dart';
import 'drawer_lorebook_panel.dart';
import 'drawer_summary_panel.dart';

enum DrawerTab {
  info,
  persona,
  character,
  lorebook,
  summary,
}

class ChatRoomDrawer extends StatefulWidget {
  final ChatRoom chatRoom;
  final Character character;
  final int? selectedPersonaId;
  final DrawerTab initialTab;
  final ValueChanged<DrawerTab> onTabChanged;
  final ValueChanged<String> onMemoSaved;
  final ValueChanged<String> onDescriptionSaved;
  final List<ChatPrompt> chatPrompts;
  final List<Persona> personas;
  final ValueChanged<UnifiedModel> onModelChanged;
  final ValueChanged<String> onModelPresetChanged;
  final ValueChanged<int?> onPromptChanged;
  final ValueChanged<int?> onPersonaChanged;
  final ValueChanged<int?> onAutoPinByMessageCountChanged;
  final ValueChanged<int?> onPresetChanged;
  final ValueChanged<bool> onShowImagesChanged;
  final VoidCallback? onModulesChanged;

  const ChatRoomDrawer({
    super.key,
    required this.chatRoom,
    required this.character,
    this.selectedPersonaId,
    this.initialTab = DrawerTab.info,
    required this.onTabChanged,
    required this.onMemoSaved,
    required this.onDescriptionSaved,
    required this.chatPrompts,
    required this.personas,
    required this.onModelChanged,
    required this.onModelPresetChanged,
    required this.onPromptChanged,
    required this.onPersonaChanged,
    required this.onAutoPinByMessageCountChanged,
    required this.onPresetChanged,
    required this.onShowImagesChanged,
    this.onModulesChanged,
  });

  @override
  ChatRoomDrawerState createState() => ChatRoomDrawerState();
}

class ChatRoomDrawerState extends State<ChatRoomDrawer> {
  final DatabaseHelper _db = DatabaseHelper.instance;

  // Keys for child panels that need save-on-tab-change
  final _lorebookKey = GlobalKey<DrawerLorebookPanelState>();
  final _summaryKey = GlobalKey<DrawerSummaryPanelState>();

  // Drawer label styles (+2pt from default)
  TextStyle? get _sectionHeaderStyle =>
      Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 16);
  TextStyle? get _fieldLabelStyle =>
      Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 14);
  TextStyle? get _subLabelStyle =>
      Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 14);

  late DrawerTab _selectedTab;
  bool _memoExpanded = true;

  late TextEditingController _memoController;
  late TextEditingController _descriptionController;
  late TextEditingController _personaNameController;
  late TextEditingController _personaContentController;

  Persona? _persona;

  List<PromptConditionPreset> _presets = [];
  List<PromptCondition> _conditions = [];
  final Map<int, TextEditingController> _customValueControllers = {};

  List<CharacterBookFolder> _folders = [];
  List<CharacterBook> _standaloneBooks = [];

  late TextEditingController _pinMessageCountController;

  List<ChatSummary> _summaries = [];

  // Agent mode state
  bool _autoSummaryEnabled = false;
  bool _agentEnabled = false;
  List<AgentEntry> _agentEntries = [];

  bool _isLoading = true;
  bool _switchingPersona = false;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _memoController = TextEditingController(text: widget.chatRoom.memo);
    _descriptionController = TextEditingController(text: widget.character.description ?? '');
    _personaNameController = TextEditingController();
    _personaContentController = TextEditingController();
    _pinMessageCountController = TextEditingController(
      text: widget.chatRoom.autoPinByMessageCount?.toString() ?? '',
    );
    _loadData();
  }

  @override
  void didUpdateWidget(covariant ChatRoomDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatRoom.selectedChatPromptId != widget.chatRoom.selectedChatPromptId) {
      _presets = [];
      _conditions = [];
      _loadPresetsAndConditions();
    }
    if (oldWidget.chatRoom.selectedChatPromptId != widget.chatRoom.selectedChatPromptId ||
        oldWidget.chatRoom.selectedConditionPresetId != widget.chatRoom.selectedConditionPresetId) {
      for (final controller in _customValueControllers.values) {
        controller.dispose();
      }
      _customValueControllers.clear();
    }
  }

  @override
  void dispose() {
    saveCurrentTabData();
    _memoController.dispose();
    _descriptionController.dispose();
    _personaNameController.dispose();
    _personaContentController.dispose();
    _pinMessageCountController.dispose();
    for (final c in _customValueControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void saveCurrentTabData() {
    switch (_selectedTab) {
      case DrawerTab.info:
        _saveMemo();
        break;
      case DrawerTab.persona:
        _savePersona();
        break;
      case DrawerTab.character:
        _saveDescription();
        break;
      case DrawerTab.lorebook:
        _lorebookKey.currentState?.save();
        break;
      case DrawerTab.summary:
        _summaryKey.currentState?.saveAll();
        break;
    }
  }

  Future<void> _loadData() async {
    final characterId = widget.character.id!;
    final roomId = widget.chatRoom.id!;

    final initialId = widget.selectedPersonaId;
    if (initialId != null) {
      final persona = await _db.readPersona(initialId);
      if (!mounted) return;
      if (!_switchingPersona && widget.selectedPersonaId == initialId && persona != null) {
        setState(() => _showPersona(persona));
      }
    }

    await _loadPresetsAndConditions();

    final folders = await _db.readCharacterBookFolders(characterId);
    for (final folder in folders) {
      final books = await _db.readCharacterBooksByFolder(folder.id!);
      for (final book in books) {
        await _loadDrawerBookImages(book);
      }
      folder.characterBooks.addAll(books);
    }
    final standaloneBooks = await _db.readStandaloneCharacterBooks(characterId);
    for (final book in standaloneBooks) {
      await _loadDrawerBookImages(book);
    }

    final summaries = await _db.getChatSummaries(roomId);

    // Load agent settings and entries
    final summarySettings = await _db.getAutoSummarySettings(0);
    final agentEntries = await _db.getAgentEntries(roomId);

    if (!mounted) return;
    setState(() {
      _folders = folders;
      _standaloneBooks = standaloneBooks;
      _summaries = summaries;
      _autoSummaryEnabled = summarySettings?.isEnabled ?? false;
      _agentEnabled = summarySettings?.isAgentEnabled ?? false;
      _agentEntries = agentEntries;
      _isLoading = false;
    });
  }

  /// Loads the character-book's images (if any) into the in-memory model.
  /// Drawer is read-only, so this is purely for display.
  Future<void> _loadDrawerBookImages(CharacterBook book) async {
    if (book.id == null || book.id! <= 0) return;
    final images = await _db.readCharacterBookImages(book.id!);
    book.images
      ..clear()
      ..addAll(images);
  }

  Future<void> _loadPresetsAndConditions() async {
    final promptId = widget.chatRoom.selectedChatPromptId;
    if (promptId == null) {
      _presets = [];
      _conditions = [];
      return;
    }

    final presets = await _db.readPromptConditionPresets(promptId);
    for (final preset in presets) {
      final values = await _db.readPromptConditionPresetValues(preset.id!);
      preset.values.addAll(values);
    }

    final conditions = await _db.readPromptConditions(promptId);
    for (final condition in conditions) {
      final options = await _db.readPromptConditionOptions(condition.id!);
      condition.options.addAll(options);
    }

    if (!mounted || widget.chatRoom.selectedChatPromptId != promptId) return;
    setState(() {
      _presets = presets;
      _conditions = conditions;
    });
  }

  PromptConditionPreset? get _selectedPreset {
    final presetId = widget.chatRoom.selectedConditionPresetId;
    if (presetId == null) {
      // Return default preset
      try {
        return _presets.firstWhere((p) => p.isDefault);
      } catch (_) {
        return _presets.isNotEmpty ? _presets.first : null;
      }
    }
    try {
      return _presets.firstWhere((p) => p.id == presetId);
    } catch (_) {
      return _presets.isNotEmpty ? _presets.first : null;
    }
  }

  PromptConditionPresetValue? _getValueForCondition(PromptConditionPreset preset, int? conditionId) {
    if (conditionId == null) return null;
    try {
      return preset.values.firstWhere((v) => v.conditionId == conditionId);
    } catch (_) {
      return null;
    }
  }

  void _setValueForCondition(PromptConditionPreset preset, PromptCondition condition, String value, {String? customValue}) {
    setState(() {
      final existingIndex = preset.values.indexWhere((v) => v.conditionId == condition.id);
      final presetValue = PromptConditionPresetValue(
        presetId: preset.id,
        conditionId: condition.id,
        value: value,
        customValue: customValue,
      );
      if (existingIndex != -1) {
        preset.values[existingIndex] = presetValue;
      } else {
        preset.values.add(presetValue);
      }
    });
    _savePresetValues(preset);
  }

  Future<void> _savePresetValues(PromptConditionPreset preset) async {
    if (preset.id == null) return;
    try {
      await _db.replacePromptConditionPresetValues(preset.id!, preset.values);
    } catch (_) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).customModelSaveFailed,
      );
      await _loadPresetsAndConditions();
    }
  }

  TextEditingController _getCustomValueController(int conditionId, String? initialValue) {
    if (!_customValueControllers.containsKey(conditionId)) {
      _customValueControllers[conditionId] = TextEditingController(text: initialValue ?? '');
    }
    return _customValueControllers[conditionId]!;
  }

  Future<void> _saveMemo() async {
    if (_memoController.text == widget.chatRoom.memo) return;
    final updated = widget.chatRoom.copyWith(
      memo: _memoController.text,
      updatedAt: DateTime.now(),
    );
    final onSaved = widget.onMemoSaved;
    await _db.updateChatRoom(updated, previous: widget.chatRoom);
    onSaved(updated.memo);
  }

  void _showPersona(Persona? persona) {
    _persona = persona;
    _personaNameController.text = persona?.name ?? '';
    _personaContentController.text = persona?.content ?? '';
  }

  Future<bool> _savePersona() async {
    final current = _persona;
    if (current == null) return true;
    final name = _personaNameController.text.trim();
    final content = _personaContentController.text;
    final updated = current.copyWith(
      name: name.isEmpty ? current.name : name,
      content: content == (current.content ?? '') ? current.content : content,
    );
    if (updated.name == current.name && updated.content == current.content) {
      return true;
    }
    try {
      await _db.updatePersona(updated, previous: current);
      if (_persona?.id == updated.id) _persona = updated;
      return true;
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).customModelSaveFailed,
        );
      }
      return false;
    }
  }

  Future<void> _createNewPersona() async {
    final newPersonaName = AppLocalizations.of(context).drawerNewPersona;
    final characterId = widget.character.id!;
    final personas = await _db.readPersonas(characterId);
    final newPersona = Persona(
      characterId: characterId,
      name: newPersonaName,
      order: personas.length,
      content: '',
    );
    final newId = await _db.createPersona(newPersona);
    if (!mounted) return;
    _showPersona(newPersona.copyWith(id: newId));
    widget.onPersonaChanged(newId);
  }

  Future<void> _saveDescription() async {
    if (_descriptionController.text == (widget.character.description ?? '')) return;
    final updated = widget.character.copyWith(
      description: _descriptionController.text,
      updatedAt: DateTime.now(),
    );
    final onSaved = widget.onDescriptionSaved;
    await _db.updateCharacter(updated, previous: widget.character);
    onSaved(updated.description ?? '');
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: MediaQuery.of(context).size.width * 0.95,
      child: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              _buildTabBar(),
              const SizedBox(height: 8),
              Expanded(child: _buildTabContent()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildChip(
              icon: Icons.chat_outlined,
              label: l10n.drawerTabInfo,
              tab: DrawerTab.info,
            ),
            const SizedBox(width: 8),
            _buildChip(
              icon: Icons.face_outlined,
              label: l10n.drawerTabPersona,
              tab: DrawerTab.persona,
            ),
            const SizedBox(width: 8),
            _buildChip(
              icon: Icons.person_outlined,
              label: l10n.drawerTabCharacter,
              tab: DrawerTab.character,
            ),
            const SizedBox(width: 8),
            _buildChip(
              icon: Icons.description_outlined,
              label: l10n.drawerTabLorebook,
              tab: DrawerTab.lorebook,
            ),
            const SizedBox(width: 8),
            _buildChip(
              icon: Icons.history,
              label: l10n.drawerTabSummary,
              tab: DrawerTab.summary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChip({
    required IconData icon,
    required String label,
    required DrawerTab tab,
  }) {
    final selected = _selectedTab == tab;
    return FilterChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        saveCurrentTabData();
        setState(() => _selectedTab = tab);
        widget.onTabChanged(tab);
      },
      showCheckmark: false,
    );
  }

  Widget _buildTabContent() {
    switch (_selectedTab) {
      case DrawerTab.info:
        return _buildInfoTab();
      case DrawerTab.persona:
        return _buildPersonaTab();
      case DrawerTab.character:
        return _buildCharacterTab();
      case DrawerTab.lorebook:
        return _buildLorebookTab();
      case DrawerTab.summary:
        return _buildSummaryTab();
    }
  }

  // ==================== 기본 정보 탭 ====================

  Widget _buildInfoTab() {
    final l10n = AppLocalizations.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
            children: [
              Text(
                widget.character.name,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 24,
                ),
              ),
              const SizedBox(height: 24),
              _buildChatSettings(),
              const SizedBox(height: 24),
              InkWell(
                onTap: () => setState(() => _memoExpanded = !_memoExpanded),
                child: Row(
                  children: [
                    Text(
                      l10n.drawerChatMemo,
                      style: _sectionHeaderStyle,
                    ),
                    const Spacer(),
                    Icon(
                      _memoExpanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                    ),
                  ],
                ),
              ),
              if (_memoExpanded) ...[
                const SizedBox(height: 8),
                CommonEditText(
                  controller: _memoController,
                  hintText: l10n.drawerMemoHint,
                  maxLines: null,
                  minLines: 5,
                  size: CommonEditTextSize.small,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildChatSettings() {
    final l10n = AppLocalizations.of(context);
    final modelProvider = context.watch<ChatModelSettingsProvider>();
    final currentPreset = ModelPreset.fromString(widget.chatRoom.modelPreset);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.drawerChatSettings,
          style: _sectionHeaderStyle,
        ),
        const SizedBox(height: 12),
        _buildVerticalSettingRow(
          label: l10n.drawerModelPreset,
          child: CommonDropdownButton<ModelPreset>(
            value: currentPreset,
            items: ModelPreset.values,
            onChanged: (preset) {
              if (preset != null) {
                widget.onModelPresetChanged(preset.name);
              }
            },
            labelBuilder: (preset) => switch (preset) {
              ModelPreset.primary => l10n.modelPresetPrimary,
              ModelPreset.secondary => l10n.modelPresetSecondary,
              ModelPreset.custom => l10n.modelPresetCustom,
            },
            size: CommonDropdownButtonSize.xsmall,
          ),
        ),
        if (currentPreset != ModelPreset.custom) ...[
          const SizedBox(height: 4),
          Text(
            currentPreset == ModelPreset.primary
                ? modelProvider.primaryModelLabel
                : modelProvider.subModelLabel,
            style: _subLabelStyle?.copyWith(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
        if (currentPreset == ModelPreset.custom) ...[
          const SizedBox(height: 8),
          FeatureModelSelector(
            modelId: widget.chatRoom.selectedModelId,
            providerLabel: l10n.drawerProvider,
            modelLabel: l10n.drawerChatModel,
            onChanged: widget.onModelChanged,
          ),
        ],
        const SizedBox(height: 8),
        _buildVerticalSettingRow(
          label: l10n.drawerChatPrompt,
          child: CommonDropdownButton<int?>(
            value: widget.chatRoom.selectedChatPromptId,
            hintText: l10n.drawerNone,
            items: [...widget.chatPrompts.map((p) => p.id), null],
            onChanged: (id) => widget.onPromptChanged(id),
            labelBuilder: (id) {
              if (id == null) return l10n.drawerNone;
              return widget.chatPrompts.firstWhere((p) => p.id == id).name;
            },
            size: CommonDropdownButtonSize.xsmall,
          ),
        ),
        if (widget.chatRoom.selectedChatPromptId != null && _presets.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildPresetSection(),
        ],
      ],
    );
  }

  Widget _buildPresetSection() {
    final l10n = AppLocalizations.of(context);
    final selectedPreset = _selectedPreset;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.drawerPromptPreset, style: _fieldLabelStyle),
        const SizedBox(height: 4),
        CommonDropdownButton<int?>(
          value: selectedPreset?.id,
          items: _presets.map((p) => p.id).toList(),
          onChanged: widget.onPresetChanged,
          labelBuilder: (id) {
            if (id == null) return l10n.drawerNone;
            try {
              return _presets.firstWhere((p) => p.id == id).name;
            } catch (_) {
              return l10n.drawerNone;
            }
          },
          size: CommonDropdownButtonSize.xsmall,
        ),
        if (selectedPreset != null && _conditions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _conditions.map((condition) =>
                _buildPresetConditionRow(selectedPreset, condition),
              ).toList(),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Text(l10n.drawerShowImages, style: _fieldLabelStyle),
            const Spacer(),
            SizedBox(
              height: 28,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Switch(
                  value: widget.chatRoom.showImages,
                  onChanged: (value) {
                    widget.onShowImagesChanged(value);
                  },
                ),
              ),
            ),
          ],
        ),
        Consumer<ChatBackgroundProvider>(
          builder: (context, provider, _) => Row(
            children: [
              Text(l10n.settingsBackgroundImage, style: _fieldLabelStyle),
              const Spacer(),
              SizedBox(
                height: 28,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Switch(
                    value: provider.enabled,
                    onChanged: provider.setEnabled,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPresetConditionRow(PromptConditionPreset preset, PromptCondition condition) {
    switch (condition.type) {
      case ConditionType.toggle:
        return _buildPresetToggleRow(preset, condition);
      case ConditionType.singleSelect:
        return _buildPresetSingleSelectRow(preset, condition);
      case ConditionType.variable:
        return _buildPresetVariableRow(preset, condition);
    }
  }

  Widget _buildPresetToggleRow(PromptConditionPreset preset, PromptCondition condition) {
    final l10n = AppLocalizations.of(context);
    final presetValue = _getValueForCondition(preset, condition.id);
    final isOn = presetValue?.value == 'true';

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              condition.name.isEmpty ? l10n.drawerNoName : condition.name,
              style: _subLabelStyle,
            ),
          ),
          Expanded(
            flex: 1,
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: 28,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Switch(
                    value: isOn,
                    onChanged: (value) {
                      _setValueForCondition(preset, condition, value ? 'true' : 'false');
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetSingleSelectRow(PromptConditionPreset preset, PromptCondition condition) {
    final l10n = AppLocalizations.of(context);
    final presetValue = _getValueForCondition(preset, condition.id);
    final selectedOption = condition.options.cast<PromptConditionOption?>().firstWhere(
      (o) => o!.name == presetValue?.value,
      orElse: () => null,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            flex: 1,
            child: Text(
              condition.name.isEmpty ? l10n.drawerNoName : condition.name,
              style: _subLabelStyle,
            ),
          ),
          Expanded(
            flex: 2,
            child: CommonDropdownButton<PromptConditionOption>(
              value: selectedOption,
              items: condition.options,
              size: CommonDropdownButtonSize.xsmall,
              hintText: l10n.drawerSelectItem,
              onChanged: (value) {
                if (value != null) {
                  _setValueForCondition(preset, condition, value.name);
                }
              },
              labelBuilder: (o) => o.name,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetVariableRow(PromptConditionPreset preset, PromptCondition condition) {
    final l10n = AppLocalizations.of(context);
    final presetValue = _getValueForCondition(preset, condition.id);
    final isCustom = presetValue?.value == PromptConditionPresetValue.customOptionKey;

    final optionsWithCustom = [
      ...condition.options,
      PromptConditionOption(id: -9999, name: l10n.drawerOther, order: condition.options.length),
    ];

    PromptConditionOption? selectedOption;
    if (isCustom) {
      selectedOption = optionsWithCustom.last;
    } else if (presetValue != null) {
      selectedOption = optionsWithCustom.cast<PromptConditionOption?>().firstWhere(
        (o) => o!.name == presetValue.value && o.id != -9999,
        orElse: () => null,
      );
    }

    final customController = _getCustomValueController(
      condition.id!,
      presetValue?.customValue,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 1,
                child: Text(
                  condition.name.isEmpty ? l10n.drawerNoName : condition.name,
                  style: _subLabelStyle,
                ),
              ),
              Expanded(
                flex: 2,
                child: CommonDropdownButton<PromptConditionOption>(
                  value: selectedOption,
                  items: optionsWithCustom,
                  size: CommonDropdownButtonSize.xsmall,
                  hintText: l10n.drawerSelectItem,
                  onChanged: (value) {
                    if (value != null) {
                      if (value.id == -9999) {
                        _setValueForCondition(
                          preset,
                          condition,
                          PromptConditionPresetValue.customOptionKey,
                          customValue: customController.text,
                        );
                      } else {
                        _setValueForCondition(preset, condition, value.name);
                        customController.clear();
                      }
                    }
                  },
                  labelBuilder: (o) => o.name,
                ),
              ),
            ],
          ),
          if (isCustom) ...[
            const SizedBox(height: 4),
            CommonEditText(
              controller: customController,
              size: CommonEditTextSize.small,
              hintText: l10n.drawerEnterValue,
              onFocusLost: (value) {
                _setValueForCondition(
                  preset,
                  condition,
                  PromptConditionPresetValue.customOptionKey,
                  customValue: value.trim(),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVerticalSettingRow({required String label, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _fieldLabelStyle),
        const SizedBox(height: 4),
        child,
      ],
    );
  }

  static const int _createNewPersonaId = -1;

  Future<void> _onPersonaDropdownChanged(int? id) async {
    if (_switchingPersona || id == widget.selectedPersonaId) return;
    setState(() => _switchingPersona = true);
    try {
      if (!await _savePersona() || !mounted) return;
      if (id == _createNewPersonaId) {
        await _createNewPersona();
        return;
      }
      final persona = id == null ? null : await _db.readPersona(id);
      if (!mounted) return;
      _showPersona(persona);
      widget.onPersonaChanged(persona?.id);
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).customModelSaveFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _switchingPersona = false);
    }
  }

  // ==================== 페르소나 탭 ====================

  Widget _buildPersonaTab() {
    final l10n = AppLocalizations.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
            children: [
              CommonFieldSection(
                label: l10n.drawerSelectPersona,
                labelStyle: _sectionHeaderStyle,
                labelSpacing: 8,
                child: CommonDropdownButton<int?>(
                  value: widget.chatRoom.selectedPersonaId,
                  hintText: l10n.drawerNone,
                  items: [null, ...widget.personas.map((p) => p.id), _createNewPersonaId],
                  onChanged: _switchingPersona ? null : _onPersonaDropdownChanged,
                  labelBuilder: (id) {
                    if (id == null) return l10n.drawerNone;
                    if (id == _createNewPersonaId) return l10n.drawerCreateNewPersona;
                    return widget.personas.firstWhere((p) => p.id == id).name;
                  },
                  size: CommonDropdownButtonSize.xsmall,
                ),
              ),
              if (_persona != null) ...[
                CommonFieldSection(
                  label: l10n.drawerPersonaName,
                  labelStyle: _sectionHeaderStyle,
                  labelSpacing: 8,
                  child: CommonEditText(
                    controller: _personaNameController,
                    enabled: !_switchingPersona,
                    hintText: l10n.drawerPersonaName,
                    size: CommonEditTextSize.small,
                  ),
                ),
                CommonFieldSection(
                  label: l10n.drawerPersonaDescription,
                  labelStyle: _sectionHeaderStyle,
                  labelSpacing: 8,
                  bottomSpacing: 0,
                  child: CommonEditText(
                    controller: _personaContentController,
                    enabled: !_switchingPersona,
                    hintText: l10n.drawerPersonaDescriptionHint,
                    maxLines: null,
                    minLines: 10,
                    size: CommonEditTextSize.small,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ==================== 캐릭터 정보 탭 ====================

  Widget _buildCharacterTab() {
    final l10n = AppLocalizations.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
            children: [
              Text(
                l10n.drawerCharacter,
                style: _sectionHeaderStyle,
              ),
              const SizedBox(height: 8),
              CommonEditText(
                controller: _descriptionController,
                hintText: l10n.drawerCharacterDescriptionHint,
                maxLines: null,
                minLines: 10,
                size: CommonEditTextSize.small,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== 로어북 탭 ====================

  Widget _buildLorebookTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return DrawerLorebookPanel(
      key: _lorebookKey,
      roomId: widget.chatRoom.id,
      onModulesChanged: widget.onModulesChanged,
      folders: _folders,
      standaloneBooks: _standaloneBooks,
      db: _db,
      characterId: widget.character.id!,
    );
  }

  // ==================== 요약 탭 ====================

  Widget _buildSummaryTab() {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        // Toggles
        SwitchListTile(
          secondary: const Icon(Icons.auto_awesome, size: 20),
          title: Text(l10n.drawerAutoSummary),
          dense: true,
          value: _autoSummaryEnabled,
          onChanged: (value) async {
            setState(() => _autoSummaryEnabled = value);
            final settings = await _db.getAutoSummarySettings(0);
            if (settings != null) {
              await _db.updateAutoSummarySettings(
                settings.copyWith(isEnabled: value),
              );
            }
          },
        ),
        if (_autoSummaryEnabled)
          SwitchListTile(
            secondary: const Icon(Icons.smart_toy_outlined, size: 20),
            title: Text(l10n.drawerAgentMode),
            dense: true,
            value: _agentEnabled,
            onChanged: (value) async {
              setState(() => _agentEnabled = value);
              final settings = await _db.getAutoSummarySettings(0);
              if (settings != null) {
                await _db.updateAutoSummarySettings(
                  settings.copyWith(isAgentEnabled: value),
                );
              }
            },
          ),
        if (_autoSummaryEnabled)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: _buildVerticalSettingRow(
              label: l10n.drawerSummaryMessageCount,
              child: SizedBox(
                width: double.infinity,
                child: CommonEditText(
                  controller: _pinMessageCountController,
                  hintText: l10n.drawerMessageCountHint,
                  size: CommonEditTextSize.small,
                  keyboardType: TextInputType.number,
                  onChanged: (value) {
                    final count = int.tryParse(value);
                    widget.onAutoPinByMessageCountChanged(count != null && count > 0 ? count : null);
                  },
                ),
              ),
            ),
          ),
        const Divider(height: 1),
        // Content area
        Expanded(
          child: _autoSummaryEnabled && _agentEnabled
              ? DrawerAgentPanel(
                  agentEntries: _agentEntries,
                  db: _db,
                  onDataChanged: _loadData,
                )
              : DrawerSummaryPanel(
                  key: _summaryKey,
                  summaries: _summaries,
                  chatRoomId: widget.chatRoom.id!,
                  db: _db,
                  onDataChanged: _loadData,
                ),
        ),
      ],
    );
  }

}
