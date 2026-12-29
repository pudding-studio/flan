import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import '../../utils/common_dialog.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/settings/auxiliary_prompt_editor.dart';

class MultiAuxTab {
  final String label;
  final AuxiliaryPromptKey key;

  const MultiAuxTab({required this.label, required this.key});

  static List<MultiAuxTab> sns(AppLocalizations l) => [
    MultiAuxTab(
      label: l.auxTabSnsGenerate,
      key: AuxiliaryPromptKey.snsGenerate,
    ),
    MultiAuxTab(
      label: l.auxTabSnsPostReplies,
      key: AuxiliaryPromptKey.snsPostReplies,
    ),
    MultiAuxTab(
      label: l.auxTabSnsCommentReplies,
      key: AuxiliaryPromptKey.snsCommentReplies,
    ),
  ];
}

class AuxiliaryMultiPromptEditScreen extends StatefulWidget {
  final String title;
  final List<MultiAuxTab> tabs;

  const AuxiliaryMultiPromptEditScreen({
    super.key,
    required this.title,
    required this.tabs,
  });

  @override
  State<AuxiliaryMultiPromptEditScreen> createState() =>
      _AuxiliaryMultiPromptEditScreenState();
}

class _AuxiliaryMultiPromptEditScreenState
    extends State<AuxiliaryMultiPromptEditScreen> {
  final _dirty = <AuxiliaryPromptKey>{};
  bool _asking = false;

  void _setDirty(AuxiliaryPromptKey key, bool dirty) {
    if (_dirty.contains(key) == dirty) return;
    setState(() {
      if (dirty) {
        _dirty.add(key);
      } else {
        _dirty.remove(key);
      }
    });
  }

  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop || _asking || _dirty.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    _asking = true;
    final discard = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.auxUnsavedChangesTitle,
      content: l10n.auxUnsavedChangesContent,
      confirmText: l10n.auxDiscardChanges,
      isDestructive: true,
    );
    _asking = false;
    if (mounted && discard == true) Navigator.of(context).pop();
  }

  Widget _editor(MultiAuxTab tab) {
    return AuxiliaryPromptEditor(
      key: ValueKey(tab.key),
      promptKey: tab.key,
      onDirtyChanged: (dirty) => _setDirty(tab.key, dirty),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multiple = widget.tabs.length > 1;
    return PopScope(
      canPop: _dirty.isEmpty,
      onPopInvokedWithResult: _onPop,
      child: DefaultTabController(
        length: widget.tabs.length,
        child: Scaffold(
          appBar: CommonAppBar(
            title: widget.title,
            onBackPressed: () => Navigator.maybePop(context),
            bottom:
                multiple
                    ? TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [
                        for (final tab in widget.tabs) Tab(text: tab.label),
                      ],
                    )
                    : null,
          ),
          body:
              multiple
                  ? TabBarView(children: widget.tabs.map(_editor).toList())
                  : _editor(widget.tabs.single),
        ),
      ),
    );
  }
}
