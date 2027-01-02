import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:universal_io/io.dart';

import '../l10n/app_localizations.dart';
import '../models/character/cover_image.dart';
import '../services/character_bundle.dart';
import '../services/flan_character_file.dart';
import 'common_dialog.dart';
import 'character_card_parser.dart';
import 'file_transfer.dart';
import 'streaming_zip_writer.dart';

/// Handles character export in multiple formats (Flan, V2 PNG, V3 JSON/PNG/charx).
class CharacterExporter {
  CharacterExporter._();

  // ─── Public API ─────────────────────────────────────────────────────────────

  /// Full export flow: shows format dialog, loads data, exports to file.
  static Future<void> export(BuildContext context, int characterId) async {
    final format = await showFormatDialog(context);
    if (format == null || !context.mounted) return;

    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => const PopScope(
            canPop: false,
            child: Center(child: CircularProgressIndicator()),
          ),
    );

    try {
      final data = await CharacterBundle.load(characterId);
      if (!context.mounted) return;
      final target = await _runExport(data, format);
      if (target != null && context.mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(
            context,
          ).characterExportSuccessIos(target),
        );
      }
    } catch (_) {
      if (context.mounted) {
        CommonDialog.showSnackBar(
          context: context,
          message: AppLocalizations.of(context).characterExportSaveFailed,
        );
      }
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// Returns a format string or null if cancelled.
  /// Formats: 'flan' | 'v2_png' | 'v3_charx' | 'v3_charx_jpeg' | 'v3_png' | 'v3_json'
  static Future<String?> showFormatDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    return showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            scrollable: true,
            title: Text(l10n.characterExportFormatTitle),
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(l10n.characterExportFlanFormat),
                  subtitle: Text(l10n.characterExportFlanSubtitle),
                  onTap: () => Navigator.pop(ctx, 'flan'),
                ),
                ListTile(
                  title: Text(l10n.characterExportV2Card),
                  subtitle: Text(l10n.characterExportV2Subtitle),
                  onTap: () => Navigator.pop(ctx, 'v2_png'),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      l10n.characterExportV3Card,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                ListTile(
                  leading: const SizedBox(width: 16),
                  title: const Text('charx'),
                  onTap: () => Navigator.pop(ctx, 'v3_charx'),
                ),
                ListTile(
                  leading: const SizedBox(width: 16),
                  title: const Text('charx-JPEG'),
                  onTap: () => Navigator.pop(ctx, 'v3_charx_jpeg'),
                ),
                ListTile(
                  leading: const SizedBox(width: 16),
                  title: const Text('PNG'),
                  onTap: () => Navigator.pop(ctx, 'v3_png'),
                ),
                ListTile(
                  leading: const SizedBox(width: 16),
                  title: const Text('JSON'),
                  onTap: () => Navigator.pop(ctx, 'v3_json'),
                ),
              ],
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

  static Future<String?> _runExport(CharacterBundle data, String format) async {
    final name = data.character.name;
    if (format == 'flan' && !kIsWeb) {
      // Native files stream each attachment separately to limit memory use.
      final scratch = await (await getTemporaryDirectory()).createTemp(
        'flan-card-',
      );
      try {
        final file = await writeFlanFile(data, scratch);
        return await FileTransfer.saveExisting('$name.flan', file);
      } finally {
        await scratch.delete(recursive: true);
      }
    }
    final extension = switch (format) {
      'flan' => 'flan',
      'v3_json' => 'json',
      'v3_charx' || 'v3_charx_jpeg' => 'charx',
      _ => 'png',
    };
    return FileTransfer.save(
      '$name.$extension',
      await encodeCard(data, format),
    );
  }

  static Future<File> writeFlanFile(
    CharacterBundle data,
    Directory scratch,
  ) async {
    final zip = File(p.join(scratch.path, 'assets.zip'));
    final writer = await StreamingZipWriter.open(zip.path);
    try {
      await FlanCharacterFile.writeEntries(data, writer.addFile);
    } finally {
      await writer.close();
    }
    final file = File(p.join(scratch.path, 'character.flan'));
    final output = file.openWrite();
    try {
      output.add(await _resolveCoverPng(data));
      await output.addStream(zip.openRead());
    } finally {
      await output.close();
    }
    return file;
  }

  static Future<Uint8List> encodeCard(
    CharacterBundle data,
    String format,
  ) async {
    return switch (format) {
      'flan' => FlanCharacterFile.encode(data, await _resolveCoverPng(data)),
      'v2_png' => _exportV2Png(data),
      'v3_json' => _exportV3Json(data),
      'v3_png' => _exportV3Png(data),
      'v3_charx' => _exportV3Charx(data),
      'v3_charx_jpeg' => _exportV3CharxJpeg(data),
      _ => throw ArgumentError.value(format),
    };
  }

  // ─── Character Card V2 PNG ─────────────────────────────────────────────────

  static Future<Uint8List> _exportV2Png(CharacterBundle data) async {
    final cardJson = CharacterCardParser.toCharacterCardV2(
      character: data.character,
      personas: data.personas,
      startScenarios: data.startScenarios,
      characterBooks: data.allCharacterBooks,
    );

    final risu=<String,dynamic>{};
    for(final image in _cardImages(data)) {
      if(image.imageType=='cover'||image.imageType=='background') continue;
      final bytes=await image.resolveImageData();
      if(bytes==null) continue;
      final key=image.imageType=='emotion'?'emotions':'additionalAssets';
      final ext=CharacterCardParser.mimeToExt(CharacterCardParser.detectMimeType(bytes));
      (risu.putIfAbsent(key,()=>[]) as List).add([
        image.name, base64Encode(CharacterCardParser.cleanCardImage(bytes)), if(key=='additionalAssets') ext,
      ]);
    }
    if(risu.isNotEmpty) {
      final extensions=cardJson['data']['extensions'] as Map;
      (extensions.putIfAbsent('risuai',()=> <String,dynamic>{}) as Map).addAll(risu);
    }
    final coverBytes = await _resolveCoverPng(data);
    final pngBytes = CharacterCardParser.embedMetadataInPng(
      coverBytes,
      cardJson,
    );
    if (pngBytes == null) throw Exception('PNG metadata embedding failed');

    return pngBytes;
  }

  // ─── Character Card V3 JSON ────────────────────────────────────────────────

  static Future<Uint8List> _exportV3Json(CharacterBundle data) async {
    final imageAssets = await _buildDataUriAssets(data);

    final cardJson = CharacterCardParser.toCharacterCardV3WithDataAssets(
      character: data.character,
      personas: data.personas,
      startScenarios: data.startScenarios,
      characterBooks: data.allCharacterBooks,
      imageAssets: imageAssets,
    );

    return utf8.encode(const JsonEncoder.withIndent('  ').convert(cardJson));
  }

  // ─── Character Card V3 PNG ─────────────────────────────────────────────────

  static Future<Uint8List> _exportV3Png(CharacterBundle data) async {
    final imageAssets = await _buildDataUriAssets(data);

    final cardJson = CharacterCardParser.toCharacterCardV3WithDataAssets(
      character: data.character,
      personas: data.personas,
      startScenarios: data.startScenarios,
      characterBooks: data.allCharacterBooks,
      imageAssets: imageAssets,
    );

    final coverBytes = await _resolveCoverPng(data);
    final pngBytes = CharacterCardParser.embedMetadataInPng(
      coverBytes,
      cardJson,
    );
    if (pngBytes == null) throw Exception('PNG metadata embedding failed');

    return pngBytes;
  }

  // ─── Character Card V3 charx ───────────────────────────────────────────────

  static Future<Uint8List> _exportV3Charx(CharacterBundle data) async {
    final assetFiles = await _buildCharxAssets(data, asJpeg: false);

    final charxBytes = CharacterCardParser.buildCharxBytes(
      character: data.character,
      personas: data.personas,
      startScenarios: data.startScenarios,
      characterBooks: data.allCharacterBooks,
      assetFiles: assetFiles,
    );

    return charxBytes;
  }

  // ─── Character Card V3 charx-JPEG ──────────────────────────────────────────

  static Future<Uint8List> _exportV3CharxJpeg(CharacterBundle data) async {
    final assetFiles = await _buildCharxAssets(data, asJpeg: true);

    final charxBytes = CharacterCardParser.buildCharxBytes(
      character: data.character,
      personas: data.personas,
      startScenarios: data.startScenarios,
      characterBooks: data.allCharacterBooks,
      assetFiles: assetFiles,
    );

    // Polyglot: JPEG cover + ZIP concatenated. Use BytesBuilder to avoid the
    // List<int> boxing blow-up that [...a, ...b] would cause with large buffers.
    final Uint8List polyglot;
    if (assetFiles.isNotEmpty && assetFiles.first.imageType == 'cover') {
      final bb = BytesBuilder(copy: false);
      bb.add(assetFiles.first.bytes);
      bb.add(charxBytes);
      polyglot = bb.takeBytes();
    } else {
      polyglot = charxBytes;
    }

    return polyglot;
  }

  // ─── Image helpers ──────────────────────────────────────────────────────────

  /// Returns PNG bytes for the cover image (or a 1x1 white placeholder).
  static Future<Uint8List> _resolveCoverPng(CharacterBundle data) async {
    final covers =
        data.images.where((i) => i.imageType == 'cover').toList()
          ..sort((CoverImage a, CoverImage b) => a.order.compareTo(b.order));

    final selected =
        covers.isEmpty
            ? null
            : (data.character.selectedCoverImageId != null
                ? covers.firstWhere(
                  (i) => i.id == data.character.selectedCoverImageId,
                  orElse: () => covers.first,
                )
                : covers.first);

    if (selected != null) {
      final bytes = await selected.resolveImageData();
      if (bytes != null) {
        final png = CharacterCardParser.convertToPng(bytes);
        if (png != null) return png;
      }
    }

    // 1x1 white PNG placeholder
    return _minimalPng();
  }

  static List<CoverImage> _cardImages(CharacterBundle data) {
    final selected = data.character.selectedCoverImageId;
    int rank(CoverImage image) =>
        image.imageType != 'cover'
            ? 2
            : image.id == selected
            ? 0
            : 1;
    return data.images
        .where((image) => image.imageType != 'background' || image.sourceData == 'background')
        .toList()
      ..sort((a, b) {
        final byType = rank(a).compareTo(rank(b));
        return byType == 0 ? a.order.compareTo(b.order) : byType;
      });
  }

  /// Builds assets list with data: URIs (for JSON/PNG exports).
  /// Uses raw bytes without re-encoding to avoid OOM.
  static Future<
    List<({String name, String mimeType, Uint8List bytes, String imageType})>
  >
  _buildDataUriAssets(CharacterBundle data) async {
    final result =
        <({String name, String mimeType, Uint8List bytes, String imageType})>[];
    final sorted = _cardImages(data);

    for (final image in sorted) {
      final bytes = await image.resolveImageData();
      if (bytes == null) continue;
      final mime = CharacterCardParser.detectMimeType(bytes);
      result.add((
        name: image.name,
        mimeType: mime,
        bytes: CharacterCardParser.cleanCardImage(bytes),
        imageType: image.imageType=='additional' ? image.sourceData??'additional' : image.imageType,
      ));
    }

    return result;
  }

  /// Builds asset file list for CHARX archive.
  /// Only converts the first cover image to JPEG when [asJpeg] is true; others pass through.
  static Future<
    List<
      ({String filename, String mimeType, Uint8List bytes, String imageType})
    >
  >
  _buildCharxAssets(CharacterBundle data, {required bool asJpeg}) async {
    final result =
        <
          ({
            String filename,
            String mimeType,
            Uint8List bytes,
            String imageType,
          })
        >[];
    final sorted = _cardImages(data);

    bool firstCoverDone = false;
    for (final image in sorted) {
      final raw = await image.resolveImageData();
      if (raw == null) continue;

      final Uint8List bytes;
      final String ext;
      final String mime;
      final bool isCover = image.imageType == 'cover';

      if (asJpeg && isCover && !firstCoverDone) {
        final jpeg = CharacterCardParser.convertToJpeg(raw);
        if (jpeg == null) continue;
        bytes = jpeg;
        ext = 'jpg';
        mime = 'image/jpeg';
      } else {
        bytes = CharacterCardParser.cleanCardImage(raw);
        final detected = CharacterCardParser.detectMimeType(raw);
        ext = CharacterCardParser.mimeToExt(detected);
        mime = detected;
      }

      // RisuAI keeps emotions in their own folder; a name shared with
      // another image must not overwrite it.
      final base = FileTransfer.safeName('${image.name}.$ext');
      final prefix = image.imageType == 'emotion' ? 'emotion/' : '';
      var filename = '$prefix$base';
      for (int n = 1; result.any((entry) => entry.filename == filename); n++) {
        filename = '$prefix${p.posix.withoutExtension(base)}_$n.$ext';
      }
      result.add((
        filename: filename,
        mimeType: mime,
        bytes: CharacterCardParser.cleanCardImage(bytes),
        imageType: image.imageType=='additional' ? image.sourceData??'additional' : image.imageType,
      ));
      if (isCover) firstCoverDone = true;
    }

    return result;
  }

  /// Returns a minimal 1x1 white PNG as a fallback cover.
  static Uint8List _minimalPng() {
    // Pre-built 1x1 white PNG bytes
    return Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR length + type
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // width=1, height=1
      0x08,
      0x02,
      0x00,
      0x00,
      0x00,
      0x90,
      0x77,
      0x53, // bit depth, color type, crc
      0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, // IDAT length + type
      0x54, 0x08, 0xD7, 0x63, 0xF8, 0xFF, 0xFF, 0x3F, // deflate stream
      0x00, 0x05, 0xFE, 0x02, 0xFE, 0xDC, 0xCC, 0x59, // data + crc
      0xE7, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, // IEND length + type
      0x44, 0xAE, 0x42, 0x60, 0x82, // IEND crc
    ]);
  }
}
