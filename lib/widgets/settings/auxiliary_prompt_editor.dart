import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../services/auxiliary_prompt_service.dart';
import '../../screens/settings/auxiliary_preview_screen.dart';
import '../../services/prompt_translation_service.dart';
import '../../utils/common_dialog.dart';

class _MessageDraft {
  AuxiliaryPromptRole role;
  final TextEditingController native;
  final TextEditingController english;

  _MessageDraft(AuxiliaryPromptMessage message)
    : role = message.role,
      native = TextEditingController(text: message.contentNative),
      english = TextEditingController(text: message.contentEnglish);

  AuxiliaryPromptMessage toMessage() => AuxiliaryPromptMessage(
    role: role,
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

  const AuxiliaryPromptEditor({
    super.key,
    required this.promptKey,
    this.onDirtyChanged,
  });

  @override
  State<AuxiliaryPromptEditor> createState() => _AuxiliaryPromptEditorState();
}

class _AuxiliaryPromptEditorState extends State<AuxiliaryPromptEditor>
    with AutomaticKeepAliveClientMixin {
  final _service = AuxiliaryPromptService.instance;
  final _scroll = ScrollController();
  final _drafts = <_MessageDraft>[];
  bool _loading = true;
  bool _saving = false;
  bool _useEnglish = false;
  bool _showEnglish = false;
  _MessageDraft? _translating;

  @override
  bool get wantKeepAlive => true;

  bool get _busy => _saving || _translating != null;

  @override
  void initState() {
    super.initState();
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
    _scroll.dispose();
    _clearDrafts();
    super.dispose();
  }

  void _apply(AuxiliaryPrompt prompt) {
    _clearDrafts();
    _drafts.addAll(prompt.messages.map(_MessageDraft.new));
    _useEnglish = prompt.useEnglish;
    _showEnglish = false;
  }

  Future<void> _load() async {
    try {
      final prompt = await _service.get(widget.promptKey);
      if (!mounted) return;
      setState(() {
        _apply(prompt);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changed() => widget.onDirtyChanged?.call(true);

  AuxiliaryPrompt _snapshot() => AuxiliaryPrompt(
    key: widget.promptKey,
    role: _drafts.first.role,
    contentNative: _drafts.first.native.text,
    contentEnglish: _drafts.first.english.text,
    additionalMessages: _drafts.skip(1).map((d) => d.toMessage()).toList(),
    useEnglish: _useEnglish,
    updatedAt: DateTime.now(),
  );

  void _preview() {
    FocusScope.of(context).unfocus();
    final prompt = _snapshot();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AuxiliaryPreviewScreen(prompt: prompt)),
    );
  }

  Future<void> _save({bool reset = false}) async {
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
      if (reset) {
        final restored = await _service.resetToDefaults(widget.promptKey);
        if (!mounted) return;
        setState(() => _apply(restored));
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } else {
        final first = _drafts.first;
        await _service.upsert(
          key: widget.promptKey,
          role: first.role,
          contentNative: first.native.text,
          contentEnglish: first.english.text,
          additionalMessages: [
            for (final draft in _drafts.skip(1)) draft.toMessage(),
          ],
          useEnglish: _useEnglish,
        );
      }
      if (!mounted) return;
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
      final english = await PromptTranslationService().translateToEnglish(
        native,
      );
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
      CommonDialog.showSnackBar(
        context: context,
        message: l10n.auxTranslateFailed(e.toString()),
      );
    } finally {
      if (mounted) setState(() => _translating = null);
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

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                const SizedBox(height: 12),
                Text(
                  l10n.auxMessageHelp,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (int i = 0; i < _drafts.length; i++) _message(i, l10n),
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
              IconButton(
                tooltip: l10n.auxPreview,
                icon: const Icon(Icons.preview_outlined),
                onPressed: _busy ? null : _preview,
              ),
              IconButton(
                tooltip: l10n.auxResetToDefaults,
                icon: const Icon(Icons.restart_alt),
                onPressed: _busy ? null : () => _save(reset: true),
              ),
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
          const SizedBox(height: 6),
          TextField(
            key: ValueKey('aux-text-$index-$_showEnglish'),
            controller: _showEnglish ? draft.english : draft.native,
            readOnly: _busy,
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
