import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/viewer_settings_provider.dart';

/// Keep the caret out of the reversed conversation viewport. Only the text
/// scrolls, so both actions stay reachable when the keyboard takes up space.
class ChatMessageEditSheet extends StatefulWidget {
  final String content;
  final Future<void> Function(String) onSave;

  const ChatMessageEditSheet({
    super.key,
    required this.content,
    required this.onSave,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String content,
    required Future<void> Function(String) onSave,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      isDismissible: false,
      builder: (_) => ChatMessageEditSheet(content: content, onSave: onSave),
    );
  }

  @override
  State<ChatMessageEditSheet> createState() => _ChatMessageEditSheetState();
}

class _ChatMessageEditSheetState extends State<ChatMessageEditSheet> {
  late final _text = TextEditingController(text: widget.content)
    ..selection = const TextSelection.collapsed(offset: 0);
  bool _saving = false;
  bool _failed = false;
  double _viewportHeight = 0;

  // A rotation can shrink the field even though the keyboard inset decreases.
  // Flutter only reveals the caret automatically when that inset increases.
  bool _onResize(ScrollMetricsNotification notification) {
    final previous = _viewportHeight;
    _viewportHeight = notification.metrics.viewportDimension;
    if (_viewportHeight < previous && _text.selection.isValid) {
      final field =
          notification.context.findAncestorStateOfType<EditableTextState>();
      if (field != null && field.widget.focusNode.hasFocus) {
        field.bringIntoView(_text.selection.extent);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final content = _text.text.trim();
    if (_saving || content.isEmpty) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.onSave(content);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      debugPrint('Error editing message: ${error.runtimeType}');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final viewer = context.watch<ViewerSettingsProvider>();
    final styles = Theme.of(context).textTheme;
    return PopScope<bool>(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .75,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l.commonCancel,
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                    Expanded(
                      child: Text(
                        l.chatRoomEditMessage,
                        style: styles.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _text,
                      builder:
                          (_, value, _) => FilledButton(
                            onPressed:
                                _saving || value.text.trim().isEmpty
                                    ? null
                                    : _save,
                            child:
                                _saving
                                    ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                    : Text(l.commonSave),
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: _onResize,
                    child: TextField(
                      controller: _text,
                      autofocus: true,
                      readOnly: _saving,
                      minLines: 3,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      style: styles.bodyMedium?.copyWith(
                        fontSize: viewer.fontSize,
                        height: viewer.lineHeight,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        errorText: _failed ? l.chatRoomMessageEditFailed : null,
                        errorMaxLines: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
