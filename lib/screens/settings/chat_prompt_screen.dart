import 'dart:convert';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../database/database_helper.dart';
import '../../models/prompt/chat_prompt.dart';
import '../../utils/common_dialog.dart';
import '../../utils/file_transfer.dart';
import '../../services/default_seeder_service.dart';
import '../../utils/silly_tavern_preset_converter.dart';
import '../../utils/risu_preset_converter.dart';
import '../../utils/risup_binary_decoder.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/common_fab.dart';
import '../../widgets/settings/settings_prompt_list_item.dart';
import 'prompt_edit_screen.dart';

class ChatPromptScreen extends StatefulWidget {
  const ChatPromptScreen({super.key});

  @override
  State<ChatPromptScreen> createState() => _ChatPromptScreenState();
}

class _ChatPromptScreenState extends State<ChatPromptScreen> {
  final DatabaseHelper _db = DatabaseHelper.instance;
  List<ChatPrompt> _prompts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPrompts();
  }

  Future<void> _loadPrompts() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final prompts = await _db.readAllChatPrompts();
      if (mounted) setState(() => _prompts = prompts);
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptListLoadFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _selectPrompt(int id) async {
    try {
      await _db.setSelectedChatPrompt(id);
      await _loadPrompts();
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptSelectFailed(e.toString()),
        );
      }
    }
  }

  Future<void> _deletePrompt(int id, String name) async {
    final confirm = await CommonDialog.showDeleteConfirmation(
      context: context,
      itemName: name,
    );

    if (confirm) {
      try {
        await _db.deleteChatPrompt(id);
        await _loadPrompts();
        if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: AppLocalizations.of(context).chatPromptDeleted,
          );
        }
      } catch (e) {
        if (mounted) {
          CommonDialog.showSnackBar(
            context: context,
            message: AppLocalizations.of(context).chatPromptDeleteFailed(e.toString()),
          );
        }
      }
    }
  }

  Future<void> _navigateToEdit(ChatPrompt? prompt, {ChatPrompt? template}) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => PromptEditScreen(prompt: prompt, template: template),
      ),
    );
    if (result == true) {
      _loadPrompts();
    }
  }

  Future<void> _createNewPrompt() async {
    final defaults = _prompts.where((p) => p.isDefault).toList();

    if (defaults.isEmpty) {
      _navigateToEdit(null);
      return;
    }

    if (defaults.length == 1) {
      await _navigateToEdit(null, template: defaults.first);
      return;
    }

    // Multiple defaults: show selection dialog
    final l10n = AppLocalizations.of(context);
    final selected = await showDialog<({ChatPrompt? template})>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n.chatPromptDefaultSelect),
        children: [
          ...defaults.map((prompt) =>
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, (template: prompt,)),
              child: ListTile(
                leading: Icon(
                  Icons.description_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(prompt.name),
                subtitle: prompt.description != null
                    ? Text(
                        prompt.description!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
              ),
            ),
          ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, (template: null,)),
            child: ListTile(
              leading: const Icon(Icons.add),
              title: Text(l10n.chatPromptEmpty),
            ),
          ),
        ],
      ),
    );

    if (!mounted || selected == null) return;
    await _navigateToEdit(null, template: selected.template);
  }

  Future<void> _duplicatePrompt(ChatPrompt sourcePrompt) async {
    try {
      final name = AppLocalizations.of(context).characterCopyName(sourcePrompt.name);
      final json = await _promptJson(sourcePrompt);
      await _db.insertChatPromptFromJson(
        ChatPrompt.fromJson(json).copyWith(name: name),
        json,
      );
      await _loadPrompts();
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptCopied,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptCopyFailed(e.toString()),
        );
      }
    }
  }

  Future<void> _resetDefaultPrompts() async {
    final l10n = AppLocalizations.of(context);
    final confirm = await CommonDialog.showConfirmation(
      context: context,
      title: l10n.chatPromptResetTitle,
      content: l10n.chatPromptResetContent,
      confirmText: l10n.chatPromptResetTitle,
      isDestructive: true,
    );
    if (confirm != true) return;

    try {
      await DefaultSeederService().seedDefaultChatPrompts(resetEdits: true);

      await _loadPrompts();
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatPromptResetSuccess,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatPromptResetFailed(e.toString()),
        );
      }
    }
  }

  Future<Map<String, dynamic>> _promptJson(ChatPrompt prompt) async {
    final folders = await _db.readPromptItemFolders(prompt.id!);
    for (final folder in folders) {
      folder.items.addAll(await _db.readPromptItemsByFolder(folder.id!));
    }
    final standaloneItems = await _db.readStandalonePromptItems(prompt.id!);
    final regexRules = await _db.readPromptRegexRules(prompt.id!);

    final conditions = await _db.readPromptConditions(prompt.id!);
    for (final condition in conditions) {
      final options = await _db.readPromptConditionOptions(condition.id!);
      condition.options.addAll(options);
    }
    final conditionPresets = await _db.readPromptConditionPresets(prompt.id!);
    for (final preset in conditionPresets) {
      final values = await _db.readPromptConditionPresetValues(preset.id!);
      preset.values.addAll(values);
    }

    return prompt.toJson(
      folders: folders,
      standaloneItems: standaloneItems,
      regexRules: regexRules,
      conditions: conditions,
      conditionPresets: conditionPresets,
    );
  }

  Future<void> _exportPrompt(ChatPrompt prompt) async {
    try {
      final jsonString = const JsonEncoder.withIndent('  ').convert(
        await _promptJson(prompt),
      );
      final fileName = '${prompt.name}.json';

      final target = await FileTransfer.save(fileName, utf8.encode(jsonString));
      if (mounted && target != null) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).characterExportSuccessIos(target),
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptExportFailed(e.toString()),
        );
      }
    }
  }

  Future<void> _importPrompt() async {
    try {
      final file = await FileTransfer.pick();
      if (!mounted || file == null) return;
      final originalName = file.name;
      final lowerName = originalName.toLowerCase();
      final bytes = file.bytes;

      Map<String, dynamic> jsonData;
      if (lowerName.endsWith('.risup')) {
        jsonData = await RisupBinaryDecoder.decode(bytes);
      } else {
        jsonData =
            jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      }

      final Map<String, dynamic> normalizedData;
      final fileName = originalName
          .replaceAll(RegExp(r'\.(risup|risupreset|json)$', caseSensitive: false), '');
      if (SillyTavernPresetConverter.isSillyTavernPreset(jsonData)) {
        normalizedData = SillyTavernPresetConverter.convertToNativeFormat(
          jsonData,
          fileName: fileName,
        );
      } else if (RisuPresetConverter.isRisuPreset(jsonData)) {
        normalizedData = RisuPresetConverter.convertToNativeFormat(
          jsonData,
          fileName: fileName,
        );
      } else {
        normalizedData = jsonData;
      }

      final prompt = ChatPrompt.fromJson(normalizedData);
      await _db.insertChatPromptFromJson(prompt, normalizedData);

      await _loadPrompts();

      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptImportSuccess,
        );
      }
    } catch (e) {
      if (mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).chatPromptImportFailed(e.toString()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPadding = screenWidth * 0.05;

    return Scaffold(
      appBar: CommonAppBar(
        title: l10n.settingsChatPrompt,
        actions: [
          CommonAppBarPopupMenuButton<String>(
            tooltip: l10n.commonMore,
            onSelected: (value) {
              if (value == 'import') {
                _importPrompt();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'import',
                child: Row(
                  children: [
                    const Icon(Icons.download_outlined, size: 20),
                    const SizedBox(width: 12),
                    Text(l10n.characterImport),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _prompts.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        size: 80,
                        color: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.color
                            ?.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.chatPromptListEmpty,
                        style: TextStyle(
                          fontSize: 16,
                          color: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.color
                              ?.withValues(alpha: 0.5),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppLocalizations.of(context).chatPromptEmptyHint,
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.color
                              ?.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 16.0,
                  ),
                  itemCount: _prompts.length,
                  itemBuilder: (context, index) {
                    final prompt = _prompts[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16.0),
                      child: SettingsPromptListItem(
                        title: prompt.name,
                        description: prompt.description ?? AppLocalizations.of(context).chatPromptItemCount(prompt.items.length),
                        isSelected: prompt.isSelected,
                        isDefault: prompt.isDefault,
                        onRadioTap: () => _selectPrompt(prompt.id!),
                        onTap: () => _navigateToEdit(prompt),
                        onEdit: () => _navigateToEdit(prompt),
                        onCopy: () => _duplicatePrompt(prompt),
                        onReset: prompt.isDefault ? () => _resetDefaultPrompts() : null,
                        onExport: () => _exportPrompt(prompt),
                        onDelete: prompt.isDefault
                            ? null
                            : () => _deletePrompt(prompt.id!, prompt.name),
                      ),
                    );
                  },
                ),
      floatingActionButton: CommonFab(
        onPressed: () => _createNewPrompt(),
      ),
    );
  }
}
