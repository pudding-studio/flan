import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../database/database_helper.dart';
import '../l10n/app_localizations.dart';
import '../models/character/cover_image.dart';
import '../services/character_bundle.dart';
import '../services/flan_character_file.dart';
import 'character_card_parser.dart';
import 'card_rules.dart';
import 'card_fields.dart';
import 'character_image_storage.dart';
import 'common_dialog.dart';
import 'file_transfer.dart';
import 'lorebook_codec.dart';
import 'risu_display.dart';

class CharacterImporter {
  static Future<bool> import(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    try {
      final file = await FileTransfer.pick();
      if (file == null || !context.mounted) return false;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder:
            (_) => const PopScope(
              canPop: false,
              child: Center(child: CircularProgressIndicator()),
            ),
      );
      late CharacterBundle bundle;
      var unsupported = false;
      try {
        bundle = await read(
          file.name,
          file.bytes,
          l10n.characterCoverDefault,
        );
        final rules = CardRules(bundle.character);
        final ext = asObject(bundle.character.cardFields['extensions']);
        unsupported = rules.skipped > 0 ||
            RisuDisplay.hasUnsupportedEffects(asObject(ext['risuai'])['triggerscript']);
        if (rules.hasRules && context.mounted) {
          final approved = await CommonDialog.showConfirmation(
            context: context,
            title: l10n.compatRegexTitle,
            content: l10n.compatRegexNote,
          );
          bundle = bundle.withCharacter(CardRules.approval(bundle.character, approved == true));
        }
        await saveImport(bundle);
      } finally {
        if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      }
      if (context.mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: [
            l10n.characterImportSuccess,
            if (unsupported) l10n.compatSkippedRules,
            if (bundle.invalidEntries.isNotEmpty)
              l10n.compatSkippedEntries(bundle.invalidEntries.join(', ')),
          ].join('\n'),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: l10n.characterImportFailed(e.toString()),
        );
      }
      return false;
    }
  }

  /// Native imports use application-managed files so large images never
  /// need to fit in an Android SQLite cursor window.
  static Future<int> saveImport(CharacterBundle data) async {
    if (kIsWeb) return data.insert();
    final images = [
      ...data.images,
      for (final book in data.allCharacterBooks) ...book.images,
    ];
    final paths = images.map((image) => image.path).whereType<String>().toSet();
    try {
      for (final image in images) {
        final bytes = image.imageData;
        if (bytes == null || image.path != null) continue;
        final ext = CharacterCardParser.mimeToExt(
          CharacterCardParser.detectMimeType(bytes),
        );
        if (image.isMedia) {
          final stored = await CharacterImageStorage.saveMediaBytes(
            data.character.name, image.name, ext, bytes,
          );
          paths.add(stored.path!);
          image.path = stored.path;
          image.imageData = null;
          continue;
        }
        final path = await CharacterImageStorage.saveImage(
          data.character.name,
          image.name,
          ext,
          bytes,
        );
        paths.add(path);
        image.path = path;
        image.imageData = null;
      }
      return await data.insert();
    } catch (_) {
      await DatabaseHelper.instance.deleteUnusedImageFiles(paths);
      rethrow;
    }
  }

  static CharacterBundle _resetApproval(CharacterBundle bundle) {
    if (!bundle.character.cardFields.containsKey('_flanRulesApproved')) return bundle;
    return bundle.withCharacter(CardRules.approval(bundle.character, false));
  }

  static Future<CharacterBundle> read(
    String name,
    Uint8List bytes,
    String coverLabel,
  ) async {
    final extension = p.posix.extension(name).toLowerCase();
    final Map<String, dynamic> data;
    Uint8List? Function(String)? readArchiveFile;
    Map<String, Uint8List>? pngAssets;
    List? moduleRules, moduleTriggers, moduleLore;
    switch (extension) {
      case '.flan':
        return _resetApproval(FlanCharacterFile.decode(bytes));
      case '.json':
        data = CharacterCardParser.normalize(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
        if (data['format'] == 'flan_v1') {
          return _resetApproval(FlanCharacterFile.fromJson(data));
        }
        if (!{'chara_card_v2', 'chara_card_v3'}.contains(data['spec'])) {
          throw const FormatException('Unsupported character card');
        }
      case '.png':
        final metadata = CharacterCardParser.extractMetadataFromPng(bytes);
        if (metadata == null) {
          throw const FormatException('Missing PNG character metadata');
        }
        data = CharacterCardParser.normalize(metadata);
        pngAssets = CharacterCardParser.extractPngAssetChunks(bytes);
      case '.charx':
        final archive = FlanCharacterFile.openArchive(bytes);
        final manifest = archive.findFile('card.json');
        if (manifest == null) throw const FormatException('Missing card.json');
        data =
            jsonDecode(utf8.decode(manifest.content)) as Map<String, dynamic>;
        final module = archive.findFile('module.risum');
        if (module != null && module.size <= 4 * 1024 * 1024) {
          final parsed = await RisuDisplay.readModule(module.content);
          if (parsed?['lorebook'] is List) moduleLore = parsed!['lorebook'];
          if (parsed?['regex'] is List) moduleRules = parsed!['regex'];
          if (parsed?['trigger'] is List) moduleTriggers = parsed!['trigger'];
        }
        // Decode only the referenced entry and release its uncompressed
        // buffer as soon as the image has been saved.
        readArchiveFile = (path) {
          final entry = archive.findFile(path);
          if (entry == null || !entry.isFile) return null;
          final output = OutputMemoryStream();
          entry.writeContent(output);
          return output.getBytes();
        };
      default:
        throw const FormatException('Unsupported file format');
    }

    final character = CharacterCardParser.parseCharacterCard(
      data, moduleRules: moduleRules, moduleTriggers: moduleTriggers,
    );
    final scenarios = CharacterCardParser.parseStartScenarios(data, 0);
    final invalid=<int>[];
    final books = moduleLore?.isNotEmpty == true
        ? LorebookCodec.read(moduleLore,0,risu:true,invalid:invalid)
        : CharacterCardParser.parseCharacterBooks(data, 0,invalid:invalid);
    final images = [
      ...await CharacterCardParser.parseAssets(
        data,
        0,
        character.name,
        readArchiveFile: readArchiveFile,
        pngAssets: pngAssets,
      ),
    ];
    if (extension == '.png' &&
        !images.any((image) => image.imageType == 'cover')) {
      final stored = await CharacterImageStorage.saveImageBytes(
        character.name,
        p.posix.basenameWithoutExtension(name),
        'png',
        CharacterCardParser.cleanCardImage(bytes),
      );
      images.add(
        CoverImage(
          characterId: 0,
          name: coverLabel,
          order: 0,
          imageData: stored.bytes,
          path: stored.path,
        ),
      );
    }
    return CharacterBundle(
      character: character,
      startScenarios: scenarios,
      standaloneCharacterBooks: books,
      invalidEntries: invalid,
      images: images,
    );
  }
}
