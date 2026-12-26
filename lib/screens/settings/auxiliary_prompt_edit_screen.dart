import 'package:flutter/material.dart';
import '../../models/prompt/auxiliary_prompt.dart';
import 'auxiliary_multi_prompt_edit_screen.dart';

class AuxiliaryPromptEditScreen extends StatelessWidget {
  final AuxiliaryPromptKey promptKey;
  final String title;

  const AuxiliaryPromptEditScreen({
    super.key,
    required this.promptKey,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return AuxiliaryMultiPromptEditScreen(
      title: title,
      tabs: [MultiAuxTab(label: title, key: promptKey)],
    );
  }
}
