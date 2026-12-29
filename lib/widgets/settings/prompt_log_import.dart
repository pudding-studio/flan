import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../database/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../models/prompt/chat_prompt.dart';
import '../../models/prompt/prompt_item.dart';
import '../../services/prompt_import_source.dart';
import '../../utils/common_dialog.dart';
import '../../utils/prompt_log_parser.dart';
import 'prompt_import_conditions.dart';

class PromptPaste {
  final PromptLog log;
  final TextEditingValue edited;
  final bool wholeField;
  const PromptPaste(this.log, this.edited, this.wholeField);
}

/// A paste can arrive via the keyboard, the context menu or a web browser.
/// Hold the original value until the user confirms the split. Single-message
/// prose and composing IME input continue through the regular editor.
class PromptPasteFormatter extends TextInputFormatter {
  final ValueChanged<PromptPaste> onPaste;
  PromptPasteFormatter(this.onPaste);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed || oldValue.text == newValue.text) {
      return newValue;
    }
    final selected = oldValue.selection;
    final start = selected.isValid ? selected.start : 0;
    final end = selected.isValid ? selected.end : oldValue.text.length;
    final length = newValue.text.length - oldValue.text.length + end - start;
    if (length < 10 || start + length > newValue.text.length) return newValue;
    final added = newValue.text.substring(start, start + length);
    if (!added.contains('\n') &&
        !added.contains('"role"') &&
        !added.contains('<|im_start|>')) {
      return newValue;
    }
    final log = PromptLog.parse(added);
    if (log.messages.isEmpty || log.messages.length == 1 && !log.structured) {
      return newValue;
    }
    scheduleMicrotask(
      () => onPaste(
        PromptPaste(log, newValue, start == 0 && end == oldValue.text.length),
      ),
    );
    return oldValue;
  }
}

class PromptImportActions extends StatelessWidget {
  final ValueChanged<bool>? onImport;
  const PromptImportActions({super.key, required this.onImport});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return OverflowBar(
      spacing: 8,
      overflowSpacing: 4,
      alignment: MainAxisAlignment.center,
      overflowAlignment: OverflowBarAlignment.center,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.content_paste_go_outlined, size: 18),
          label: Text(l.promptLogPaste),
          onPressed: onImport == null ? null : () => onImport!(false),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.library_books_outlined, size: 18),
          label: Text(l.promptCopyMain),
          onPressed: onImport == null ? null : () => onImport!(true),
        ),
      ],
    );
  }
}

class PromptLogImport {
  final List<PromptItem> messages;
  final bool overwrite;
  final bool plain;
  const PromptLogImport(
    this.messages, {
    this.overwrite = false,
    this.plain = false,
  });

  static Future<PromptLogImport?> open(
    BuildContext context, {
    required bool? english,
    PromptPaste? paste,
    bool fromMain = false,
  }) async {
    FocusScope.of(context).unfocus();
    var initial = paste?.log;
    final prompts =
        fromMain
            ? await DatabaseHelper.instance.readAllChatPrompts(
              includeItems: false,
            )
            : null;
    if (initial == null && !fromMain) {
      try {
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        if (data?.text != null) initial = PromptLog.parse(data!.text!);
      } catch (_) {
        // Browser permissions and some keyboards require a manual paste.
      }
    }
    if (!context.mounted) return null;
    return Navigator.of(context).push<PromptLogImport>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder:
            (_) => _Preview(
              initial: initial,
              prompts: prompts,
              english: english,
              inline: paste != null,
            ),
      ),
    );
  }
}

class _Preview extends StatefulWidget {
  final PromptLog? initial;
  final bool? english;
  final bool inline;
  final List<ChatPrompt>? prompts;
  const _Preview({
    required this.initial,
    required this.english,
    required this.inline,
    required this.prompts,
  });
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late PromptLog? log = widget.initial;
  bool get fromMain => widget.prompts != null;
  late final bool manual = !fromMain && (log == null || log!.messages.isEmpty);
  final selected = <int>{};
  final expanded = <int>{};
  final source = TextEditingController();
  List<PromptImportRow> entries = [];
  final previews = <int, PromptItem?>{};
  PromptItem? preview(int i) => previews.putIfAbsent(i, entries[i].resolve);
  ChatPrompt? prompt;
  bool loading = false, failed = false;

  @override
  void initState() {
    super.initState();
    _readLog();
  }

  void _readLog() {
    entries = PromptImportRow.log(log?.messages ?? [], widget.english == true);
    previews.clear();
    expanded.clear();
    selected
      ..clear()
      ..addAll(List.generate(entries.length, (i) => i));
  }

  Future<void> _choose(ChatPrompt? choice) async {
    if (choice == null || loading) return;
    setState(() {
      prompt = choice;
      loading = true;
      failed = false;
      entries = [];
      previews.clear();
      expanded.clear();
      selected.clear();
    });
    try {
      final rows = await PromptImportRow.main(
        choice,
        Localizations.localeOf(context).languageCode,
        summary: widget.english == null,
      );
      if (mounted) setState(() => entries = rows);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget _picker(AppLocalizations l) {
    if (widget.prompts!.isEmpty) return Text(l.chatPromptListEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<ChatPrompt>(
          key: const ValueKey('prompt-main-source'),
          isExpanded: true,
          hint: Text(l.promptCopyPick),
          value: prompt,
          items: [
            for (final p in widget.prompts!)
              DropdownMenuItem(
                value: p,
                child: Text(p.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: loading ? null : _choose,
        ),
        if (loading)
          const LinearProgressIndicator()
        else if (failed) ...[
          Text(l.promptLogFailed),
          TextButton(
            onPressed: () => _choose(prompt),
            child: Text(l.commonRetry),
          ),
        ] else if (prompt != null && entries.isEmpty)
          Text(l.promptCopyEmpty)
        else
          Text(
            widget.english == null ? l.promptCopySummaryHelp : l.promptCopyHelp,
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  Future<void> _apply(bool overwrite) async {
    final l = AppLocalizations.of(context);
    if (overwrite &&
        await CommonDialog.showConfirmation(
              context: context,
              title: l.promptLogOverwrite,
              content:
                  widget.english == null
                      ? l.promptLogSummaryConfirm
                      : l.promptLogConfirm,
              confirmText: l.promptLogOverwrite,
              isDestructive: true,
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      PromptLogImport([
        for (final i in selected.toList()..sort())
          if (preview(i) case final item?) item,
      ], overwrite: overwrite),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hasMessages = entries.isNotEmpty;
    final count = selected.where((i) => preview(i) != null).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(fromMain ? l.promptCopyMain : l.promptLogPaste),
        actions: [
          if (widget.inline)
            IconButton(
              tooltip: l.promptLogPlain,
              icon: const Icon(Icons.paste_outlined),
              onPressed:
                  () => Navigator.pop(
                    context,
                    const PromptLogImport([], plain: true),
                  ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: entries.length + 1,
                    itemBuilder: (context, index) {
                      if (index > 0) return _message(index - 1);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (fromMain) _picker(l),
                          if (manual) ...[
                            TextField(
                              key: const ValueKey('prompt-log-source'),
                              controller: source,
                              minLines: 3,
                              maxLines: 6,
                              keyboardType: TextInputType.multiline,
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(),
                                hintText: l.promptLogHint,
                                hintMaxLines: 4,
                                errorMaxLines: 3,
                                errorText:
                                    !hasMessages && log != null
                                        ? l.promptLogInvalid
                                        : null,
                              ),
                              onChanged:
                                  (value) => setState(() {
                                    log =
                                        value.trim().isEmpty
                                            ? null
                                            : PromptLog.parse(value);
                                    _readLog();
                                  }),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Text(
                            l.promptLogKeep,
                            style: theme.textTheme.bodyMedium,
                          ),
                          if (log?.skipped == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                l.promptLogSkipped,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          if (hasMessages)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(l.promptLogCount(count)),
                              subtitle:
                                  fromMain
                                      ? null
                                      : switch (widget.english) {
                                        true => Text(l.auxLanguageEnglish),
                                        false => Text(l.auxLanguageNative),
                                        null => null,
                                      },
                              tristate: true,
                              value:
                                  selected.isEmpty
                                      ? false
                                      : selected.length == entries.length
                                      ? true
                                      : null,
                              onChanged:
                                  (_) => setState(() {
                                    if (selected.length == entries.length) {
                                      selected.clear();
                                    } else {
                                      selected.addAll(
                                        List.generate(entries.length, (i) => i),
                                      );
                                    }
                                  }),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (hasMessages) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: count == 0 ? null : () => _apply(true),
                          child: Text(l.promptLogOverwrite),
                        ),
                        FilledButton(
                          onPressed: count == 0 ? null : () => _apply(false),
                          child: Text(
                            widget.inline
                                ? l.promptLogInsert
                                : l.promptLogAppend,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(int i) {
    final row = entries[i];
    final l = AppLocalizations.of(context);
    final msg = preview(i);
    final included = selected.contains(i);
    final original = row.active ?? row.variants.first;
    final name = row.condition?.name ?? original.name;
    final title = [
      row.folder,
      name,
    ].whereType<String>().where((e) => e.trim().isNotEmpty).join(' › ');
    final native = msg?.content ?? '';
    final english = msg?.contentEnglish ?? '';
    final showEnglish =
        (widget.english == true || native.isEmpty) && english.isNotEmpty;
    void update() => setState(() => previews.remove(i));
    final open = expanded.contains(i);
    void toggle() => setState(() {
      if (!expanded.remove(i)) expanded.add(i);
    });
    final shownText = showEnglish ? english : native;
    final summary =
        !open && shownText.contains('{{#')
            ? PromptImportConditions.pendingSummary(l, row, included: included)
            : null;
    return Card(
      key: ObjectKey(row),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: included,
                  onChanged:
                      (v) => setState(() {
                        if (v == true) {
                          selected.add(i);
                        } else {
                          selected.remove(i);
                        }
                      }),
                ),
                Text('${i + 1}. '),
                Expanded(
                  child: DropdownButton<AuxiliaryPromptRole>(
                    value: AuxiliaryPromptRole.parse(
                      (row.role ?? original.role).name,
                    ),
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final r in AuxiliaryPromptRole.values)
                        DropdownMenuItem(
                          value: r,
                          child: Text(r.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (role) {
                      if (role != null) {
                        row.role = PromptRole.values.byName(role.name);
                        update();
                      }
                    },
                  ),
                ),
                IconButton(
                  onPressed: toggle,
                  tooltip:
                      open
                          ? AppLocalizations.of(context).commonClose
                          : AppLocalizations.of(context).auxPreview,
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 14, right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title.isNotEmpty)
                    Text(title, style: Theme.of(context).textTheme.titleSmall),
                  if (included)
                    PromptImportConditions(
                      row: row,
                      onChanged: update,
                      english: showEnglish,
                    ),
                  if (original.enableMode == EnableMode.disabled)
                    Text(
                      l.promptItemsConditionDisabled,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  if (row.condition != null &&
                      original.name != null &&
                      msg != null)
                    Text(
                      original.name!,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  const SizedBox(height: 4),
                  if (msg == null)
                    Text(
                      l.promptCopyNoBody,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    )
                  else
                    InkWell(
                      onTap: toggle,
                      child: Text(
                        summary ?? shownText,
                        maxLines: open ? null : 3,
                        overflow:
                            open ? TextOverflow.clip : TextOverflow.ellipsis,
                      ),
                    ),
                  if (open && native.isNotEmpty && english.isNotEmpty) ...[
                    const Divider(),
                    Text(
                      showEnglish ? l.auxLanguageNative : l.auxLanguageEnglish,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    Text(showEnglish ? native : english),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
