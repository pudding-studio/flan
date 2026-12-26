import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalizationProvider extends ChangeNotifier {
  static const String _appLocaleKey = 'app_locale';
  static const String _aiResponseLocaleKey = 'ai_response_locale';

  static const List<Locale> supportedLocales = [
    Locale('ko'),
    Locale('en'),
    Locale('ja'),
  ];

  static const Locale _fallbackLocale = Locale('en');

  Locale? _appLocale;
  String? _aiResponseLocale;

  LocalizationProvider() {
    _loadSettings();
  }

  /// User-selected app locale. `null` means follow system.
  Locale? get appLocale => _appLocale;

  /// User-selected AI response language code (`ko`/`en`/`ja`).
  /// `null` means auto = use [effectiveLocale].
  String? get aiResponseLocale => _aiResponseLocale;

  /// Locale that should drive the UI. Resolves system locale when not set.
  Locale get effectiveLocale {
    if (_appLocale != null) return _appLocale!;
    return _resolveSystemLocale();
  }

  /// Language code that AI responses should use.
  String get effectiveAiLanguage {
    return _aiResponseLocale ?? effectiveLocale.languageCode;
  }

  /// Human-readable language name for {{output_language}} substitution in prompts.
  String get effectiveAiLanguageName {
    return aiLanguageName(effectiveAiLanguage);
  }

  /// Maps a language code (ko/en/ja or custom string) to a human-readable name.
  static String aiLanguageName(String code) {
    switch (code) {
      case 'ko': return 'Korean';
      case 'en': return 'English';
      case 'ja': return 'Japanese';
      default: return code; // custom value entered by user (e.g. "French")
    }
  }

  static Locale? _savedLocale(SharedPreferences prefs) {
    final code = prefs.get(_appLocaleKey);
    return code is String && _isSupportedCode(code) ? Locale(code) : null;
  }

  /// Use the same app language for services that run without a widget tree.
  static Future<Locale> loadEffectiveLocale() async {
    final prefs = await SharedPreferences.getInstance();
    return _savedLocale(prefs) ?? _resolveSystemLocale();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _appLocale = _savedLocale(prefs);

    final aiCode = prefs.getString(_aiResponseLocaleKey);
    if (aiCode != null && aiCode.isNotEmpty) {
      _aiResponseLocale = aiCode; // accepts any string, including custom languages
    }

    notifyListeners();
  }

  Future<void> setAppLocale(Locale? locale) async {
    _appLocale = locale;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove(_appLocaleKey);
    } else {
      await prefs.setString(_appLocaleKey, locale.languageCode);
    }
  }

  Future<void> setAiResponseLocale(String? code) async {
    _aiResponseLocale = code;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    if (code == null) {
      await prefs.remove(_aiResponseLocaleKey);
    } else {
      await prefs.setString(_aiResponseLocaleKey, code);
    }
  }

  static Locale _resolveSystemLocale() {
    final systemLocales =
        WidgetsBinding.instance.platformDispatcher.locales;
    for (final sysLocale in systemLocales) {
      for (final supported in supportedLocales) {
        if (supported.languageCode == sysLocale.languageCode) {
          return supported;
        }
      }
    }
    return _fallbackLocale;
  }

  static bool _isSupportedCode(String code) {
    return supportedLocales.any((l) => l.languageCode == code);
  }
}
