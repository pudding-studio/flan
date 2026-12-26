import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../constants/reply_notification_keys.dart';
import '../../models/chat/custom_model.dart';
import '../../models/chat/custom_provider.dart';
import '../../utils/log_redaction.dart';

/// The native format historically includes credentials. Web backups never do.
class BackupPreferences {
  static const _strings = {
    'theme_mode',
    'theme_color',
    'app_locale',
    'ai_response_locale',
    'agent_model_preset',
    'agent_selected_model_id',
    'chat_model_provider',
    'chat_model',
    'chat_model_custom_provider_id',
    'sub_model_provider',
    'sub_model',
    'sub_model_custom_provider_id',
    'character_sort_method',
    'custom_models',
    'custom_providers',
    'diary_selected_provider',
    'diary_selected_model_id',
    'diary_model_preset',
    'community_selected_provider',
    'community_selected_model_id',
    'community_model_preset',
  };
  static const _booleans = {
    'character_is_grid_view',
    'chat_background_enabled',
    'diary_auto_generate',
    'gemini_context_pdf_enabled',
    'message_send_on_enter',
    'message_send_on_shift_enter',
    ReplyNotificationKeys.soundEnabled,
    ReplyNotificationKeys.vibrationEnabled,
  };
  static const _percentages = {
    ReplyNotificationKeys.volume,
    ReplyNotificationKeys.strength,
  };
  static const _integers = {
    'retry_count_google',
    'retry_count_openai',
    'retry_count_anthropic',
    'retry_count_vertex_ai',
    'default_auto_pin_by_message_count',
  };
  static const _credentials = {
    'api_key',
    'api_key_google',
    'api_key_openai',
    'api_key_anthropic',
    'api_keys_google',
    'api_keys_openai',
    'api_keys_anthropic',
  };
  static const _indices = {
    'api_key_active_google',
    'api_key_active_openai',
    'api_key_active_anthropic',
  };

  static Future<Map<String, Object>> snapshot({required bool native}) async {
    final prefs = await SharedPreferences.getInstance();
    return validate({
      for (final key in prefs.getKeys()) key: prefs.get(key),
    }, native: native);
  }

  static Map<String, Object> validate(Object? source, {required bool native}) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup preferences');
    }
    final values = <String, Object>{};
    for (final entry in source.entries) {
      final key = entry.key;
      final value = entry.value;
      if (_strings.contains(key) || (native && _credentials.contains(key))) {
        if (value is! String) throw FormatException('Invalid $key');
        if (key == 'custom_models' || key == 'custom_providers') {
          final items = jsonDecode(value);
          if (items is! List) throw FormatException('Invalid $key');
          final sanitized = <Map<String, dynamic>>[];
          for (final item in items) {
            if (item is! Map<String, dynamic>) {
              throw FormatException('Invalid $key');
            }
            if (key == 'custom_models') {
              CustomModel.fromJson(item);
            } else {
              CustomProvider.fromJson(item);
            }
            if (!native) {
              final secret = item.remove('apiKey') as String? ?? '';
              if (item['baseUrl'] is String) {
                item['baseUrl'] = LogRedaction.publicEndpoint(
                  item['baseUrl'] as String,
                  secret,
                );
              }
            }
            sanitized.add(item);
          }
          values[key] = jsonEncode(sanitized);
        } else {
          if (key.startsWith('api_keys_')) {
            final keys = jsonDecode(value);
            if (keys is! List || keys.any((key) => key is! String)) {
              throw FormatException('Invalid $key');
            }
          }
          values[key] = value;
        }
      } else if (_booleans.contains(key)) {
        if (value is! bool) throw FormatException('Invalid $key');
        values[key] = value;
      } else if (_percentages.contains(key)) {
        if (value is! int || value < 0 || value > 100) {
          throw FormatException('Invalid $key');
        }
        values[key] = value;
      } else if (_integers.contains(key) ||
          (native && _indices.contains(key))) {
        if (value is! int) throw FormatException('Invalid $key');
        values[key] = value;
      }
    }
    return values;
  }

  /// Apply inside the database transaction and undo even partial preference
  /// writes if the transaction or its commit fails.
  static Future<void> restore(
    Map<String, Object> values,
    Future<void> Function(Future<void> Function() apply) transaction,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = <String, Object?>{};
    Future<bool> write(String key, Object? value) => switch (value) {
      String v => prefs.setString(key, v),
      bool v => prefs.setBool(key, v),
      int v => prefs.setInt(key, v),
      double v => prefs.setDouble(key, v),
      List<String> v => prefs.setStringList(key, v),
      _ => prefs.remove(key),
    };

    try {
      await transaction(() async {
        for (final entry in values.entries) {
          previous[entry.key] = prefs.get(entry.key);
          if (!await write(entry.key, entry.value)) {
            throw StateError('Could not restore ${entry.key}');
          }
        }
      });
    } catch (_) {
      for (final entry in previous.entries) {
        await write(entry.key, entry.value);
      }
      rethrow;
    }
  }
}
