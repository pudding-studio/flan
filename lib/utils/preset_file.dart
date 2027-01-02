import 'dart:convert';
import 'dart:typed_data';

import 'card_fields.dart';
import 'risu_preset_converter.dart';
import 'risup_binary_decoder.dart';
import 'silly_tavern_preset_converter.dart';

/// Decode before starting a database transaction. Unsupported templates
/// (e.g. ST context and instruct files) must never create empty presets.
class PresetFile {
  static Future<JsonMap?> read(String name, Uint8List bytes) async {
    final lower = name.toLowerCase();
    final legacy = lower.endsWith('.risupreset');
    final binary = lower.endsWith('.risup');
    final json =
        binary ||
                (legacy &&
                    !utf8
                        .decode(bytes.take(64).toList(), allowMalformed: true)
                        .trimLeft()
                        .startsWith('{'))
            ? await RisupBinaryDecoder.decode(bytes, packed: !legacy)
            : asObject(jsonDecode(utf8.decode(bytes)));
    final stem = name.replaceAll(
      RegExp(r'\.(risup|risupreset|json)$', caseSensitive: false),
      '',
    );
    final JsonMap data;
    if (SillyTavernPresetConverter.isSillyTavernPreset(json)) {
      data = SillyTavernPresetConverter.convertToNativeFormat(
        json,
        fileName: stem,
      );
    } else if (RisuPresetConverter.isRisuPreset(json)) {
      data = RisuPresetConverter.convertToNativeFormat(json, fileName: stem);
    } else {
      data = json;
    }
    bool hasItems(dynamic items) =>
        items is List &&
        items.whereType<JsonMap>().any(
          (item) =>
              item['role'] == 'chat' ||
              textValue(item['content']).trim().isNotEmpty,
        );
    final folders = data['folders'];
    final grouped = folders != null || data['standaloneItems'] != null;
    if (hasItems(data[grouped ? 'standaloneItems' : 'items']) ||
        (folders is List &&
            folders.whereType<JsonMap>().any((f) => hasItems(f['items'])))) {
      return data;
    }
    return null;
  }
}
