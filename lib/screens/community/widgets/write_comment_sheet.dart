import 'package:flutter/material.dart';
import 'write_post_sheet.dart';

class WriteCommentSheet extends StatelessWidget {
  final String postTitle;
  final String initialAuthor;
  final String initialContent;
  final void Function(String author, String content)? onDraft;
  const WriteCommentSheet({
    super.key,
    required this.postTitle,
    required this.initialAuthor,
    this.initialContent = '',
    this.onDraft,
  });

  @override
  Widget build(BuildContext context) => WritePostSheet(
    initialAuthor: initialAuthor,
    initialContent: initialContent,
    postTitle: postTitle,
    onDraft: (author, _, content) => onDraft?.call(author, content),
  );
}
