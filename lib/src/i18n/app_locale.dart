import 'package:flutter/widgets.dart';

/// User-selectable interface language.
///
/// The app follows the system language by default; English and Simplified
/// Chinese remain explicit first-class choices.
enum AppLanguage { system, english, simplifiedChinese }

/// Default used when the preference is absent, unreadable or unknown.
const defaultAppLanguage = AppLanguage.system;

/// Parses the persisted preference value; unknown values follow the system.
AppLanguage parseAppLanguage(Object? raw) {
  if (raw is String) {
    for (final value in AppLanguage.values) {
      if (value.name == raw) return value;
    }
  }
  return defaultAppLanguage;
}

extension AppLanguageX on AppLanguage {
  /// Locale handed to `MaterialApp.locale`; `null` follows the system.
  Locale? get locale => switch (this) {
    AppLanguage.system => null,
    AppLanguage.english => const Locale('en'),
    AppLanguage.simplifiedChinese => const Locale('zh', 'CN'),
  };

  /// `AppStrings` key for the option label.
  String get labelKey => switch (this) {
    AppLanguage.system => 'language.system',
    AppLanguage.english => 'language.english',
    AppLanguage.simplifiedChinese => 'language.simplifiedChinese',
  };
}
