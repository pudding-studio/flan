import 'package:flutter/material.dart';
import '../../../l10n/app_localizations.dart';

class WritePostSheet extends StatefulWidget {
  final String initialAuthor;
  final String initialTitle;
  final String initialContent;
  final String? postTitle;
  final void Function(String author, String title, String content)? onDraft;

  const WritePostSheet({
    super.key,
    required this.initialAuthor,
    this.initialTitle = '',
    this.initialContent = '',
    this.postTitle,
    this.onDraft,
  });

  @override
  State<WritePostSheet> createState() => _WritePostSheetState();
}

class _WritePostSheetState extends State<WritePostSheet> {
  late String author = widget.initialAuthor;
  late String title = widget.initialTitle;
  late String content = widget.initialContent;
  bool get comment => widget.postTitle != null;

  Widget _field(
    String hint,
    String value,
    ValueChanged<String> change, {
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      initialValue: value,
      autofocus: comment && lines > 1,
      maxLines: lines,
      decoration: InputDecoration(
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (v) {
        setState(() => change(v));
        widget.onDraft?.call(author, title, content);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          20,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              comment ? l.communityWriteComment : l.communityWritePost,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (comment)
              Text(
                widget.postTitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            _field(l.communityNicknameAiHint, author, (v) => author = v),
            if (!comment) _field(l.communityTitle, title, (v) => title = v),
            _field(
              comment ? l.communityCommentContent : l.communityContent,
              content,
              (v) => content = v,
              lines: comment ? 3 : 4,
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed:
                  content.trim().isEmpty || (!comment && title.trim().isEmpty)
                      ? null
                      : () {
                        if (comment) {
                          Navigator.pop(context, (
                            author: author.trim(),
                            content: content.trim(),
                          ));
                        } else {
                          Navigator.pop(context, (
                            author: author.trim(),
                            title: title.trim(),
                            content: content.trim(),
                          ));
                        }
                      },
              child: Text(l.communityRegister),
            ),
          ],
        ),
      ),
    );
  }
}
