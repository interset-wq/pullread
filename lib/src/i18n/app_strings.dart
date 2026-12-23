import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

part 'app_strings_en.dart';
part 'app_strings_extra_en.dart';
part 'app_strings_zh.dart';
part 'app_strings_extra_zh.dart';

const _enAllValues = <String, String>{..._enValues, ..._enValuesExtra};
const _zhAllValues = <String, String>{..._zhValues, ..._zhValuesExtra};

/// In-app localization layer.
///
/// Every user-facing string must come from this layer so the interface can be
/// shown in English or Simplified Chinese at runtime. Keys
/// must exist in both tables; `AppStrings` falls back to English if a
/// translation is missing and asserts in debug builds.
class AppStrings {
  const AppStrings._(this.locale, this._values);

  final Locale locale;
  final Map<String, String> _values;

  static const supportedLocales = <Locale>[Locale('en'), Locale('zh', 'CN')];

  static const delegate = _AppStringsDelegate();

  static const localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];

  static AppStrings forLocale(Locale? locale) =>
      locale != null && locale.languageCode == 'zh' ? zh : en;

  /// Looks up strings from a language code (safe to use in background
  /// isolates where a [Locale] or [BuildContext] is not available).
  static AppStrings forLanguageCode(String? languageCode) =>
      languageCode != null && languageCode.startsWith('zh') ? zh : en;

  /// The active strings for [context], falling back to English when no
  /// localization scope is present (for example in isolated widget tests).
  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ?? en;

  /// Allows shorthand invocation alongside [get].
  String call(String key, {Map<String, Object?>? args}) => get(key, args: args);

  /// Looks up [key] and substitutes `{name}` placeholders from [args].
  String get(String key, {Map<String, Object?>? args}) {
    final template = _values[key] ?? _enAllValues[key];
    assert(template != null, 'Missing AppStrings key: $key');
    if (template == null) return key;
    if (args == null || args.isEmpty) return template;
    var out = template;
    for (final entry in args.entries) {
      out = out.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return out;
  }

  @visibleForTesting
  static const Map<String, String> enValues = _enAllValues;

  @visibleForTesting
  static const Map<String, String> zhValues = _zhAllValues;

  static const en = AppStrings._(Locale('en'), _enAllValues);
  static const zh = AppStrings._(Locale('zh', 'CN'), _zhAllValues);
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'zh';

  @override
  Future<AppStrings> load(Locale locale) =>
      SynchronousFuture(AppStrings.forLocale(locale));

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

extension AppStringsContext on BuildContext {
  AppStrings get strings => AppStrings.of(this);

  String s(String key, {Map<String, Object?>? args}) =>
      AppStrings.of(this).get(key, args: args);
}
