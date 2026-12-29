part of 'auxiliary_prompt_editor.dart';

extension _SharedControls on _AuxiliaryPromptEditorState {
  SharedPrompt? get _selectedShared =>
      _sharedOptions.where((p) => p.id == _sharedId).firstOrNull;

  _MessageDraft _formatMessage(SharedPromptLink link) => _MessageDraft(
    AuxiliaryPromptMessage(
      isOutputFormat: true,
      contentNative: link.native,
      contentEnglish: link.english,
    ),
  );

  Future<void> _reloadShared() async {
    try {
      final values = await SharedPromptService.all();
      if (mounted) _refresh(() => _sharedOptions = values);
    } catch (e) {
      _sharedError(e);
    }
  }

  void _sharedError(Object error) {
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    CommonDialog.showSnackBar(
      context: context,
      message: l.auxSaveFailed(error.toString()),
    );
  }

  bool _validateLink() {
    if (!_linked) return true;
    final l = AppLocalizations.of(context);
    final valid = _snapshot().shared!.valid;
    if (_selectedShared != null && valid) return true;
    CommonDialog.showSnackBar(
      context: context,
      message:
          _selectedShared == null
              ? l.auxSharedMissing
              : l.auxSharedInvalidFormat,
    );
    return false;
  }

  Future<void> _chooseShared(int? id) async {
    if (_busy || id == null || id == (_sharedId ?? 0)) return;
    FocusScope.of(context).unfocus();
    _refresh(() => _managing = true);
    try {
      if (id > 0 && _formatDraft == null) {
        final link = await SharedPromptService.link(_snapshot(), id);
        if (!mounted) return;
        _formatDraft = _formatMessage(link);
      }
      _refresh(() => _sharedId = id == 0 ? null : id);
      _changed();
    } catch (e) {
      _sharedError(e);
    } finally {
      if (mounted) _refresh(() => _managing = false);
    }
  }

  Future<void> _openShared({required bool create}) async {
    final key = widget.promptKey;
    final selected = _selectedShared;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    FocusScope.of(context).unfocus();
    _refresh(() => _managing = true);
    try {
      final template =
          selected ??
          SharedPrompt(
            name: '',
            messages: SharedPromptService.template(
              _snapshot().messages,
              await PromptOutputFormat.auxiliary(key),
            ),
          );
      if (!mounted) return;
      final id = await Navigator.push<int>(
        context,
        MaterialPageRoute(
          builder:
              (_) => AuxiliaryPromptEditor(
                promptKey: key,
                sharedDraft:
                    create
                        ? SharedPrompt(name: '', messages: template.messages)
                        : template,
              ),
        ),
      );
      if (!mounted || id == null) return;
      await _reloadShared();
      if (!mounted) return;
      _refresh(() => _managing = false);
      await _chooseShared(id);
    } catch (e) {
      _sharedError(e);
    } finally {
      if (mounted) _refresh(() => _managing = false);
    }
  }

  Widget _sharedPicker(AppLocalizations l) {
    if (!_linked && _sharedOptions.isEmpty) {
      return OutlinedButton.icon(
        key: const ValueKey('aux-shared-add'),
        icon: const Icon(Icons.add_link),
        label: Text(l.auxSharedCreate),
        onPressed: _busy ? null : () => _openShared(create: true),
      );
    }
    final missing = _linked && _selectedShared == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l.auxSharedPreset,
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    isDense: true,
                    key: const ValueKey('aux-shared'),
                    value: missing ? 0 : _sharedId ?? 0,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(
                        value: 0,
                        child: Text(
                          l.auxSharedLocal,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final item in _sharedOptions)
                        DropdownMenuItem(
                          value: item.id!,
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy ? null : _chooseShared,
                    icon: const Icon(Icons.expand_more),
                  ),
                ),
              ),
            ),
            if (_selectedShared != null)
              IconButton(
                tooltip: l.auxSharedEdit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: _busy ? null : () => _openShared(create: false),
              ),
            IconButton(
              key: const ValueKey('aux-shared-add'),
              tooltip: l.auxSharedCreate,
              icon: const Icon(Icons.add_link),
              onPressed: _busy ? null : () => _openShared(create: true),
            ),
          ],
        ),
        if (missing) Text(l.auxSharedMissing),
      ],
    );
  }

  Widget _sharedFormat(AppLocalizations l) {
    final draft = _formatDraft!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.auxSharedHelp, style: theme.textTheme.bodySmall),
        if (_selectedShared case final shared?)
          ExpansionTile(
            title: Text(l.auxSharedPreset),
            tilePadding: EdgeInsets.zero,
            children: [
              for (final msg in shared.messages)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(msg.role.label),
                  subtitle: SelectableText(msg.text(_showEnglish)),
                ),
            ],
          ),
        Row(
          children: [
            const Icon(Icons.shield_outlined, size: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text(l.auxSharedFormat, style: theme.textTheme.titleSmall),
            ),
            if (_translating == draft)
              RequestStop(owner: _translator.requestOwner)
            else
              IconButton(
                tooltip: l.auxTranslateButton,
                onPressed: _busy ? null : () => _translate(draft),
                icon: const Icon(Icons.translate),
              ),
          ],
        ),
        TextField(
          key: ValueKey('shared-format-$_showEnglish'),
          controller: _showEnglish ? draft.english : draft.native,
          readOnly: _busy,
          onChanged: (_) => _changed(),
          minLines: 5,
          maxLines: 15,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
      ],
    );
  }

  Widget _sharedScreen(AppLocalizations l, Widget editor) {
    final editing = widget.sharedDraft!.id != null;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || !_dirty || _busy) return;
        final discard = await CommonDialog.showConfirmation(
          context: context,
          title: l.auxUnsavedChangesTitle,
          content: l.auxUnsavedChangesContent,
          confirmText: l.auxDiscardChanges,
          isDestructive: true,
        );
        if (mounted && discard == true) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(editing ? l.auxSharedEdit : l.auxSharedCreate),
          actions: [
            if (editing)
              IconButton(
                tooltip: l.commonDelete,
                onPressed: _busy ? null : _deleteShared,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: editor,
      ),
    );
  }

  Widget _sharedHeader(AppLocalizations l) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const ValueKey('shared-name'),
        controller: _sharedName,
        readOnly: _busy,
        onChanged: (_) => _changed(),
        decoration: InputDecoration(labelText: l.auxSharedName),
      ),
      const SizedBox(height: 12),
      Text(l.auxSharedHelp),
      const SizedBox(height: 6),
      Text(
        '${SharedPrompt.slot}  ${l.auxSharedSlotHelp}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
    ],
  );

  void _moveSlot(_MessageDraft target) {
    const slot = SharedPrompt.slot;
    for (final message in _drafts) {
      final field = _showEnglish ? message.english : message.native;
      final value = field.text;
      if (message != target) {
        if (value.contains(slot)) field.text = value.replaceAll(slot, '');
        continue;
      }
      final offset =
          field.selection.isValid ? field.selection.start : value.length;
      // The cursor can be inside the marker we're removing.
      var start = offset;
      for (final match in slot.allMatches(value)) {
        if (match.start >= offset) break;
        start -= offset.clamp(match.start, match.end) - match.start;
      }
      final body = value.replaceAll(slot, '');
      field.value = TextEditingValue(
        text: body.replaceRange(start, start, slot),
        selection: TextSelection.collapsed(offset: start + slot.length),
      );
    }
    // A blank English message inherits the native slot. Moving the native
    // marker there must not leave a second copy in the English template.
    if (!_showEnglish && target.english.text.trim().isEmpty) {
      for (final draft in _drafts) {
        if (draft.english.text.contains(slot)) {
          draft.english.text = draft.english.text.replaceAll(slot, '');
        }
      }
    }
    _changed();
  }

  Future<void> _saveShared() async {
    final l = AppLocalizations.of(context);
    final value = SharedPrompt(
      id: widget.sharedDraft!.id,
      name: _sharedName.text.trim(),
      messages: _drafts.map((d) => d.toMessage()).toList(),
    );
    if (!value.valid) {
      CommonDialog.showSnackBar(context: context, message: l.auxSharedInvalid);
      return;
    }
    _refresh(() => _saving = true);
    try {
      final others = await SharedPromptService.all();
      if (!mounted) return;
      if (value.name.isEmpty ||
          others.any(
            (p) =>
                p.id != value.id &&
                p.name.toLowerCase() == value.name.toLowerCase(),
          )) {
        CommonDialog.showSnackBar(
          context: context,
          message: l.auxPresetNameError,
        );
        return;
      }
      final id = await SharedPromptService.save(value);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      _sharedError(e);
    } finally {
      if (mounted) _refresh(() => _saving = false);
    }
  }

  Future<void> _deleteShared() async {
    final l = AppLocalizations.of(context);
    final value = widget.sharedDraft!;
    if (await CommonDialog.showConfirmation(
              context: context,
              title: l.commonDeleteConfirmTitle,
              content: l.commonDeleteConfirmContent(value.name),
              isDestructive: true,
              confirmText: l.commonDelete,
            ) !=
            true ||
        !mounted) {
      return;
    }
    _refresh(() => _saving = true);
    try {
      final removed = await SharedPromptService.remove(value.id!);
      if (!mounted) return;
      if (removed) {
        Navigator.pop(context, 0);
      } else {
        CommonDialog.showSnackBar(context: context, message: l.auxSharedInUse);
      }
    } catch (e) {
      _sharedError(e);
    } finally {
      if (mounted) _refresh(() => _saving = false);
    }
  }
}
