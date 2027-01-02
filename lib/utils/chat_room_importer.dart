import 'dart:convert';
import 'card_fields.dart';
import 'external_chat.dart';
import 'file_transfer.dart';
import 'package:flutter/material.dart';
import '../database/database_helper.dart';
import '../l10n/app_localizations.dart';
import '../models/character/character.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_message_metadata.dart';
import '../models/chat/chat_room.dart';
import 'chat_room_exporter.dart';
import 'common_dialog.dart';

/// Imports a chat room JSON file (produced by [ChatRoomExporter]) into a
/// target character.
class ChatRoomImporter {
  ChatRoomImporter._();

  /// Imports into a specific character. Returns true on success.
  static Future<bool> importToCharacter(
    BuildContext context,
    DatabaseHelper db,
    int characterId,
  ) async {
    return _import(context, db, characterId);
  }

  /// Prompts the user to pick a character first, then imports. Returns true on
  /// success.
  static Future<bool> importWithCharacterPicker(
    BuildContext context,
    DatabaseHelper db,
  ) async {
    final characters = await db.readAllCharacters();
    final selectable = characters.where((c) => !c.isDraft).toList();
    if (!context.mounted) return false;

    if (selectable.isEmpty) {
      CommonDialog.showSnackBar(
        context: context,
        message: AppLocalizations.of(context).chatRoomImportNoCharacters,
      );
      return false;
    }

    final selected = await _showCharacterPicker(context, selectable);
    if (selected == null || !context.mounted) return false;
    return _import(context, db, selected.id!);
  }

  static Future<Character?> _showCharacterPicker(
    BuildContext context,
    List<Character> characters,
  ) async {
    final l10n = AppLocalizations.of(context);
    return showDialog<Character>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(l10n.chatRoomImportSelectCharacter),
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: characters.length,
                itemBuilder:
                    (_, i) => ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(characters[i].name),
                      onTap: () => Navigator.pop(ctx, characters[i]),
                    ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.commonCancel),
              ),
            ],
          ),
    );
  }

  static Future<bool> _import(
    BuildContext context,
    DatabaseHelper db,
    int characterId,
  ) async {
    bool loadingShown = false;
    try {
      final file = await FileTransfer.pick();
      if (file == null || !context.mounted) return false;
      final l10n = AppLocalizations.of(context);
      final text = utf8.decode(file.bytes);
      final parsed = read(file.name, text, characterId);
      if (parsed.external) {
        final first = parsed.messages.first;
        final names = <String>{};
        final selections = <String>[];
        var count = 0;
        for (final (i, m) in parsed.messages.indexed) {
          final name = m.speakerName;
          names.add(
            m.isSystem
                ? l10n.promptTemplateSystem
                : name.isNotEmpty
                ? name
                : m.role == MessageRole.user
                ? l10n.promptTemplateUser
                : l10n.promptTemplateCharacter,
          );
          if (m.versionCount > 1) {
            count += m.versionCount - 1;
            selections.add(
              '#${i + 1} (${m.versionIndex + 1}/${m.versionCount})',
            );
          }
        }
        final preview = first.content.characters.take(120).toString();
        final approved = await CommonDialog.showConfirmation(
          context: context,
          title: l10n.chatRoomImport,
          content: [
            l10n.compatChatImport(parsed.messages.length, count),
            names.take(8).join(' · '),
            '${first.createdAt.toLocal()}',
            preview,
            if (selections.isNotEmpty) selections.take(6).join(', '),
          ].join('\n'),
          confirmText: l10n.chatRoomImport,
        );
        if (approved != true || !context.mounted) return false;
      }
      showDialog(
        context: context,
        barrierDismissible: false,
        builder:
            (_) => const PopScope(
              canPop: false,
              child: Center(child: CircularProgressIndicator()),
            ),
      );
      loadingShown = true;

      await parsed.save(db);

      if (context.mounted) {
        Navigator.pop(context);
        loadingShown = false;
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.chatRoomImportSuccess,
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        if (loadingShown) Navigator.pop(context);
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).chatRoomImportFailed(e.toString()),
        );
      }
      return false;
    }
  }

  static ChatImport read(String name, String text, int characterId) {
    final data = readSource(text);
    if (data['format'] != ChatRoomExporter.formatVersion) {
      final chat = ExternalChat.read(name, text, characterId);
      return ChatImport(chat.room, chat.messages, {}, external: true);
    }
    final room = ChatRoom.fromMap({
      ...asObject(data['chatRoom']),
      'character_id': characterId,
      'id': null,
      'branch_parent_id': null,
      'branch_message_id': null,
      'branch_position': null,
      'selected_chat_prompt_id': null,
      'selected_persona_id': null,
      'selected_start_scenario_id': null,
      'selected_condition_preset_id': null,
    });
    final messages = <ChatMessage>[];
    final metadata = <int, JsonMap>{};
    for (final raw in data['messages'] as List? ?? const []) {
      final row = asObject(raw);
      if (row['metadata'] is JsonMap) {
        metadata[messages.length] = row['metadata'];
      }
      messages.add(
        ChatMessage.fromMap({...row, 'id': null, 'chat_room_id': 0}),
      );
    }
    return ChatImport(room, messages, metadata);
  }
}

class ChatImport {
  final ChatRoom room;
  final List<ChatMessage> messages;
  final Map<int, JsonMap> metadata;
  final bool external;
  ChatImport(this.room, this.messages, this.metadata, {this.external = false});

  Future<int> save(DatabaseHelper db) async {
    return (await db.database).transaction((tx) async {
      final id = await tx.insert('chat_rooms', room.toMap()..remove('id'));
      for (final (i, message) in messages.indexed) {
        final mid = await tx.insert(
          'chat_messages',
          message.toMap()
            ..remove('id')
            ..['chat_room_id'] = id,
        );
        if (metadata[i] case final value?) {
          final md = ChatMessageMetadata.fromMap({
            ...value,
            'chat_message_id': mid,
            'chat_room_id': id,
            'id': null,
          });
          await tx.insert('chat_message_metadata', md.toMap()..remove('id'));
        }
      }
      return id;
    });
  }
}
