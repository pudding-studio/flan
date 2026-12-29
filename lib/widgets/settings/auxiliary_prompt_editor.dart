import 'package:flutter/material.dart';
import '../../database/database_helper.dart';
import '../../models/chat/custom_model.dart';
import '../../models/chat/custom_provider.dart';
import '../../models/chat/unified_model.dart';
import '../../models/prompt/auxiliary_catalog.dart';
import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../services/auxiliary_prompt_service.dart';
import '../../models/prompt/shared_prompt.dart';
import '../../models/prompt/prompt_parameters.dart';
import '../../services/shared_prompt_service.dart';
import '../common/prompt_parameters_editor.dart';
import '../../services/prompt_output_format.dart';
import 'prompt_log_import.dart';
import '../../screens/settings/auxiliary_preview_screen.dart';
import '../../screens/settings/auxiliary_history_screen.dart';
import '../../services/prompt_translation_service.dart';
import '../../utils/common_dialog.dart';
import '../common/request_controls.dart';
import '../../utils/file_transfer.dart';
import '../../services/auxiliary_preset_transfer.dart';

part 'auxiliary_preset_controls.dart';
part 'auxiliary_shared_controls.dart';

class _MessageDraft {
  AuxiliaryPromptRole role;
  final bool isOutputFormat;
  final TextEditingController native;
  final TextEditingController english;

  _MessageDraft(AuxiliaryPromptMessage message)
    : role = message.role,
      isOutputFormat = message.isOutputFormat,
      native = TextEditingController(text: message.contentNative),
      english = TextEditingController(text: message.contentEnglish);

  AuxiliaryPromptMessage toMessage() => AuxiliaryPromptMessage(
    role: role,
    isOutputFormat: isOutputFormat,
    contentNative: native.text,
    contentEnglish: english.text,
  );

  void dispose() {
    native.dispose();
    english.dispose();
  }
}

enum _Action { up, down, delete }

/// A tab owns its unsaved messages until the user saves or leaves the editor.
class AuxiliaryPromptEditor extends StatefulWidget {
  final AuxiliaryPromptKey promptKey;
  final ValueChanged<bool>? onDirtyChanged;
  final SharedPrompt? sharedDraft;

  const AuxiliaryPromptEditor({
    super.key,
    required this.promptKey,
    this.onDirtyChanged,
    this.sharedDraft,
  });

  @override
  State<AuxiliaryPromptEditor> createState() => _AuxiliaryPromptEditorState();
}

class _AuxiliaryPromptEditorState extends State<AuxiliaryPromptEditor>
    with AutomaticKeepAliveClientMixin {
  final _translator = PromptTranslationService();
  final _service = AuxiliaryPromptService.instance;
  final _scroll = ScrollController();
  final _drafts = <_MessageDraft>[];
  late AuxiliaryCatalog _catalog;
  final _sharedName = TextEditingController();
  late final VoidCallback _onSharedChanged = _reloadShared;
  List<SharedPrompt> _sharedOptions = [];
  int? _sharedId;
  _MessageDraft? _formatDraft;
  bool get _editingShared => widget.sharedDraft != null;
  bool get _canLink => !_editingShared && widget.promptKey.supportsShared;
  bool get _linked => _sharedId != null && _formatDraft != null;
  void _refresh(VoidCallback change) => setState(change);
  int _presetId = 0;
  bool _dirty = false;
  bool _loading = true;
  bool _saving = false;
  bool _managing = false;
  bool _useEnglish = false;
  AuxiliaryGeneration _generation = const AuxiliaryGeneration();
  bool _showEnglish = false;
  _MessageDraft? _translating;

  @override
  bool get wantKeepAlive => true;

  bool get _busy => _managing || _saving || _translating != null;

  @override
  void initState() {
    super.initState();
    if (_editingShared) {
      _sharedName.text = widget.sharedDraft!.name;
      _drafts.addAll(widget.sharedDraft!.messages.map(_MessageDraft.new));
      _loading = false;
      return;
    }
    if (_canLink) SharedPromptService.changes.addListener(_onSharedChanged);
    _load();
  }

  void _clearDrafts() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    _drafts.clear();
  }

  @override
  void dispose() {
    if (_canLink) SharedPromptService.changes.removeListener(_onSharedChanged);
    _sharedName.dispose();
    _formatDraft?.dispose();
    _scroll.dispose();
    _clearDrafts();
    super.dispose();
  }

  void _apply(AuxiliaryPrompt prompt) {
    _clearDrafts();
    _drafts.addAll(prompt.messages.map(_MessageDraft.new));
    _formatDraft?.dispose();
    _formatDraft = null;
    _sharedId = prompt.shared?.id;
    if (prompt.shared case final link?) _formatDraft = _formatMessage(link);
    _generation = prompt.generation;
    _useEnglish = prompt.useEnglish;
    _showEnglish = false;
  }

  Future<void> _load() async {
    try {
      final catalog = await _service.catalog(widget.promptKey);
      if (_canLink) _sharedOptions = await SharedPromptService.all();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _presetId = catalog.selected;
        _apply(catalog.prompt(_presetId));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changed() {
    if (_dirty) return;
    if (_editingShared) {
      setState(() => _dirty = true);
    } else {
      _dirty = true;
    }
    widget.onDirtyChanged?.call(true);
  }

  Future<void> _select(int? id) async {
    if (_busy || id == null || id == _presetId) return;
    final l = AppLocalizations.of(context);
    if (_dirty &&
        await CommonDialog.showConfirmation(
              context: context,
              title: l.auxUnsavedChangesTitle,
              content: l.auxUnsavedChangesContent,
              confirmText: l.auxDiscardChanges,
              isDestructive: true,
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    _switchTo(id);
  }

  void _switchTo(int id) {
    FocusScope.of(context).unfocus();
    setState(() {
      _presetId = id;
      _apply(_catalog.prompt(id));
      _dirty = false;
    });
    widget.onDirtyChanged?.call(false);
  }

  Future<void> _manage([_PresetAction? action]) async {
    if (_busy) return;
    if ((action == _PresetAction.add || action == _PresetAction.share) &&
        !_validateLink()) {
      return;
    }
    final l = AppLocalizations.of(context);
    final key = widget.promptKey;
    FocusScope.of(context).unfocus();
    setState(() => _managing = true);
    try {
      switch (action) {
        case null:
          setState(() => _saving = true);
          _catalog = await _service.edit(key, (c) => c.assign(_presetId));
        case _PresetAction.history:
          setState(() => _saving = true);
          final current = _snapshot();
          final builtin = await _service.defaultPrompt(key);
          final versions = await DatabaseHelper.instance.readPromptHistory(
            key,
            _presetId,
          );
          if (!mounted) return;
          setState(() => _saving = false);
          final version = await Navigator.push<AuxiliaryPrompt>(
            context,
            MaterialPageRoute(
              builder:
                  (_) => AuxiliaryHistoryScreen(
                    current: current,
                    builtin: builtin,
                    versions: versions,
                    sharedNames: {
                      for (final s in _sharedOptions) s.id!: s.name,
                    },
                  ),
            ),
          );
          if (!mounted || version == null) return;
          setState(() => _saving = true);
          await _service.save(
            version.copyWith(updatedAt: DateTime.now()),
            presetId: _presetId,
          );
          _catalog = await _service.catalog(key);
          if (mounted) _switchTo(_presetId);
        case _PresetAction.generation:
          final generation = await _editGeneration(context, _generation);
          if (generation == null || !mounted) return;
          _generation = generation;
          _changed();
          return;
        case _PresetAction.share:
          final name = _catalog.named[_presetId]?.name ?? l.auxBase;
          final saved = await FileTransfer.save(
            '${key.storageKey}-$name.json',
            AuxiliaryPresetTransfer.encode(
              name,
              await SharedPromptService.resolve(_snapshot()),
            ),
          );
          if (saved == null) return;
        case _PresetAction.load:
        case _PresetAction.add:
          NamedPrompt? imported;
          if (action == _PresetAction.load) {
            final picked = await FileTransfer.pick(json: true);
            if (picked == null || !mounted) return;
            try {
              imported = AuxiliaryPresetTransfer.decode(picked.bytes, key);
            } on FormatException {
              CommonDialog.showSnackBar(
                context: context,
                message: l.auxPresetBadFile,
              );
              return;
            }
            if (_dirty &&
                await CommonDialog.showConfirmation(
                      context: context,
                      title: l.auxUnsavedChangesTitle,
                      content: l.auxUnsavedChangesContent,
                      confirmText: l.auxDiscardChanges,
                    ) !=
                    true) {
              return;
            }
            if (!mounted) return;
          }
          final draft = imported?.prompt ?? _snapshot();
          final name = await _presetName(
            context,
            _catalog,
            suggested: imported?.name,
          );
          if (name == null || !mounted) return;
          late int id;
          setState(() => _saving = true);
          _catalog = await _service.edit(key, (c) => id = c.add(name, draft));
          if (mounted) _switchTo(id);
        case _PresetAction.rename:
          final name = await _presetName(context, _catalog, rename: _presetId);
          if (name == null || !mounted) return;
          setState(() => _saving = true);
          _catalog = await _service.edit(key, (c) => c.rename(_presetId, name));
        case _PresetAction.delete:
          if (await CommonDialog.showConfirmation(
                    context: context,
                    title: l.commonDeleteConfirmTitle,
                    content: l.commonDeleteConfirmContent(
                      _catalog.named[_presetId]!.name,
                    ),
                    isDestructive: true,
                    confirmText: l.commonDelete,
                  ) !=
                  true ||
              !mounted) {
            return;
          }
          setState(() => _saving = true);
          _catalog = await _service.edit(key, (c) => c.remove(_presetId));
          if (mounted) _switchTo(_catalog.selected);
        case _PresetAction.assign:
          final selected = await _chooseAssignments(context, _catalog);
          if (selected == null || !mounted) return;
          setState(() => _saving = true);
          _catalog = await _service.edit(key, (c) {
            for (final id in {...selected.keys, ..._catalog.assignments.keys}) {
              if (selected[id] != _catalog.assignments[id]) {
                c.assign(selected[id], characterId: id);
              }
            }
          });
      }
      if (mounted) {
        CommonDialog.showSnackBar(context: context, message: l.auxSaveSuccess);
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l.auxSaveFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _managing = false;
        });
      }
    }
  }

  AuxiliaryPrompt _snapshot() => AuxiliaryPrompt(
    key: widget.promptKey,
    role: _drafts.first.role,
    isOutputFormat: _drafts.first.isOutputFormat,
    generation: _generation,
    shared:
        _linked
            ? SharedPromptLink(
              _sharedId!,
              _formatDraft!.native.text,
              _formatDraft!.english.text,
            )
            : null,
    contentNative: _drafts.first.native.text,
    contentEnglish: _drafts.first.english.text,
    additionalMessages: _drafts.skip(1).map((d) => d.toMessage()).toList(),
    useEnglish: _useEnglish,
    updatedAt: DateTime.now(),
  );

  void _preview() {
    FocusScope.of(context).unfocus();
    if (!_validateLink()) return;
    final draft = _snapshot();
    final prompt = _linked ? _selectedShared!.compose(draft) : draft;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AuxiliaryPreviewScreen(prompt: prompt)),
    );
  }

  Future<void> _save({bool reset = false}) async {
    if (_editingShared) return _saveShared();
    if (!reset && !_validateLink()) return;
    final l10n = AppLocalizations.of(context);
    if (reset) {
      final confirm = await CommonDialog.showConfirmation(
        context: context,
        title: l10n.auxResetConfirmTitle,
        content: l10n.auxResetConfirmContent,
        confirmText: l10n.auxResetToDefaults,
        isDestructive: true,
      );
      if (!mounted || confirm != true) return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final draft =
          reset ? await _service.defaultPrompt(widget.promptKey) : _snapshot();
      await _service.save(draft, presetId: _presetId);
      _catalog = await _service.catalog(widget.promptKey);
      if (!mounted) return;
      if (reset) {
        setState(() => _apply(draft));
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
      _dirty = false;
      widget.onDirtyChanged?.call(false);
      CommonDialog.showSnackBar(context: context, message: l10n.auxSaveSuccess);
    } catch (e) {
      if (!mounted) return;
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.auxSaveFailed(e.toString()),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _translate(_MessageDraft draft) async {
    final l10n = AppLocalizations.of(context);
    final native = draft.native.text;
    if (native.trim().isEmpty) {
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.promptItemsTranslateEmpty,
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _translating = draft);
    try {
      final english = await _translator.translateToEnglish(native);
      if (!mounted) return;
      setState(() {
        draft.english.text = english;
        _showEnglish = true;
      });
      _changed();
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.auxTranslateSuccess,
      );
    } catch (e) {
      if (!mounted) return;
      showRequestError(context, e, l10n.auxTranslateFailed(e.toString()));
    } finally {
      if (mounted) setState(() => _translating = null);
    }
  }

  Future<void> _importPrompt({
    _MessageDraft? target,
    PromptPaste? paste,
    bool fromMain = false,
  }) async {
    if (!mounted || _busy) return;
    final l = AppLocalizations.of(context);
    final english = _showEnglish;
    setState(() => _managing = true);
    try {
      final choice = await PromptLogImport.open(
        context,
        english: english,
        paste: paste,
        fromMain: fromMain,
      );
      if (!mounted || choice == null) return;
      if (choice.plain && target != null && paste != null) {
        (english ? target.english : target.native).value = paste.edited;
        _changed();
        return;
      }
      final format = await PromptOutputFormat.auxiliary(widget.promptKey);
      if (!mounted) return;
      final current = _drafts.map((draft) => draft.toMessage()).toList();
      final updated = format.mergeAuxiliary(
        existing: current,
        messages: choice.messages,
        english: english,
        overwrite: choice.overwrite,
        at: target == null ? null : _drafts.indexOf(target),
        insertAfter: paste?.wholeField == false,
      );
      if (identical(current, updated)) {
        CommonDialog.showSnackBar(
          context: context,
          message: l.promptLogDuplicate,
        );
        return;
      }
      setState(() {
        _clearDrafts();
        final messages =
            _editingShared
                ? SharedPromptService.template(updated, format)
                : updated;
        _drafts.addAll(messages.map(_MessageDraft.new));
      });
      _changed();
      if (choice.overwrite && _scroll.hasClients) _scroll.jumpTo(0);
    } catch (_) {
      if (mounted) {
        CommonDialog.showSnackBar(context: context, message: l.promptLogFailed);
      }
    } finally {
      if (mounted) setState(() => _managing = false);
    }
  }

  void _add() {
    FocusScope.of(context).unfocus();
    final role =
        _drafts.last.role == AuxiliaryPromptRole.user
            ? AuxiliaryPromptRole.assistant
            : AuxiliaryPromptRole.user;
    setState(
      () => _drafts.add(_MessageDraft(AuxiliaryPromptMessage(role: role))),
    );
    _changed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _act(int index, _Action action) async {
    FocusScope.of(context).unfocus();
    if (action == _Action.delete) {
      final l10n = AppLocalizations.of(context);
      final confirm = await CommonDialog.showConfirmation(
        context: context,
        title: l10n.commonDeleteConfirmTitle,
        content: l10n.auxDeleteMessageConfirm,
        confirmText: l10n.commonDelete,
        isDestructive: true,
      );
      if (!mounted || confirm != true) return;
      setState(() => _drafts.removeAt(index).dispose());
    } else {
      final target = index + (action == _Action.up ? -1 : 1);
      setState(() => _drafts.insert(target, _drafts.removeAt(index)));
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_drafts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.auxPromptLoadError),
            TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: Text(l10n.commonRetry),
            ),
          ],
        ),
      );
    }

    final editor = Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_editingShared)
                  _sharedHeader(l10n)
                else ...[
                  _PresetBar(
                    catalog: _catalog,
                    id: _presetId,
                    onSelect: _busy ? null : _select,
                    onActivate: _busy ? null : () => _manage(),
                    onAction: _busy ? null : _manage,
                  ),
                  if (_canLink) _sharedPicker(l10n),
                  if (_linked || _generation.toJson().isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.tune),
                      label: Text(
                        [
                          l10n.auxPresetGeneration,
                          if (_generation.modelId != null) _generation.modelId!,
                          if (_generation.temperature != null)
                            'T=${_generation.temperature}',
                          if (_generation.maxOutputTokens != null)
                            '${l10n.auxPresetLimit} ${_generation.maxOutputTokens}',
                        ].join(' · '),
                      ),
                      onPressed:
                          _busy
                              ? null
                              : () => _manage(_PresetAction.generation),
                    ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.auxUseEnglish),
                    value: _useEnglish,
                    onChanged:
                        _busy
                            ? null
                            : (value) {
                              setState(() => _useEnglish = value);
                              _changed();
                            },
                  ),
                ],
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(l10n.auxLanguageNative),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(l10n.auxLanguageEnglish),
                    ),
                  ],
                  selected: {_showEnglish},
                  onSelectionChanged: (selection) {
                    FocusScope.of(context).unfocus();
                    setState(() => _showEnglish = selection.single);
                  },
                ),
                const SizedBox(height: 8),
                if (_linked)
                  _sharedFormat(l10n)
                else ...[
                  PromptImportActions(
                    onImport:
                        _busy
                            ? null
                            : (fromMain) => _importPrompt(fromMain: fromMain),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.auxMessageHelp,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (int i = 0; i < _drafts.length; i++) _message(i, l10n),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              if (!_editingShared)
                IconButton(
                  tooltip: l10n.auxPreview,
                  icon: const Icon(Icons.preview_outlined),
                  onPressed: _busy ? null : _preview,
                ),
              if (!_editingShared)
                IconButton(
                  tooltip: l10n.auxResetToDefaults,
                  icon: const Icon(Icons.restart_alt),
                  onPressed: _busy ? null : () => _save(reset: true),
                ),
              if (_linked)
                const Spacer()
              else
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _add,
                    icon: const Icon(Icons.add, size: 18),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(l10n.auxAddMessage),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _busy ? null : () => _save(),
                icon:
                    _saving
                        ? _spinner
                        : const Icon(Icons.save_outlined, size: 18),
                label: Text(l10n.commonSave),
              ),
            ],
          ),
        ),
      ],
    );
    return _editingShared ? _sharedScreen(l10n, editor) : editor;
  }

  static const _spinner = SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  Widget _message(int index, AppLocalizations l10n) {
    final draft = _drafts[index];
    return Padding(
      key: ObjectKey(draft),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Row(
            children: [
              if (draft.isOutputFormat)
                Tooltip(
                  message: l10n.promptLogFormat,
                  child: const Icon(Icons.shield_outlined, size: 18),
                ),
              Text('${index + 1}. '),
              Expanded(
                child: Semantics(
                  label: l10n.promptItemsLabelRole,
                  child: DropdownButton<AuxiliaryPromptRole>(
                    key: ValueKey('aux-role-$index'),
                    value: draft.role,
                    isExpanded: true,
                    items: [
                      for (final role in AuxiliaryPromptRole.values)
                        DropdownMenuItem(
                          value: role,
                          child: Text(
                            role.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged:
                        _busy
                            ? null
                            : (role) {
                              if (role == null || role == draft.role) return;
                              setState(() => draft.role = role);
                              _changed();
                            },
                  ),
                ),
              ),
              if (_translating == draft)
                RequestStop(owner: _translator.requestOwner)
              else
                IconButton(
                  tooltip: l10n.auxTranslateButton,
                  onPressed: _busy ? null : () => _translate(draft),
                  icon:
                      _translating == draft
                          ? _spinner
                          : const Icon(Icons.translate),
                ),
              if (_drafts.length > 1)
                PopupMenuButton<_Action>(
                  key: ValueKey('aux-actions-$index'),
                  enabled: !_busy,
                  onSelected: (action) => _act(index, action),
                  itemBuilder:
                      (_) => [
                        if (index > 0)
                          PopupMenuItem(
                            value: _Action.up,
                            child: Text(l10n.auxMoveUp),
                          ),
                        if (index < _drafts.length - 1)
                          PopupMenuItem(
                            value: _Action.down,
                            child: Text(l10n.auxMoveDown),
                          ),
                        PopupMenuItem(
                          value: _Action.delete,
                          child: Text(l10n.commonDelete),
                        ),
                      ],
                ),
            ],
          ),
          if (_editingShared)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: ValueKey('shared-slot-$index'),
                icon: const Icon(Icons.data_object, size: 18),
                label: Text(l10n.auxSharedSlot),
                onPressed: _busy ? null : () => _moveSlot(draft),
              ),
            ),
          const SizedBox(height: 6),
          TextField(
            key: ValueKey('aux-text-$index-$_showEnglish'),
            controller: _showEnglish ? draft.english : draft.native,
            readOnly: _busy,
            inputFormatters: [
              PromptPasteFormatter(
                (paste) => _importPrompt(target: draft, paste: paste),
              ),
            ],
            onChanged: (_) => _changed(),
            minLines: 5,
            maxLines: 13,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ],
      ),
    );
  }
}
