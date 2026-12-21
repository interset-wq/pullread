import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_locale.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/settings/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  test('English and Simplified Chinese tables have identical keys', () {
    expect(
      AppStrings.zhValues.keys.toSet(),
      AppStrings.enValues.keys.toSet(),
      reason:
          'every English key must have a Chinese translation and vice versa',
    );
  });

  test('all literal string keys used in lib exist in the tables', () {
    final keys = <String>{};
    final pattern = RegExp(r"""\.s\(\s*'([^']+)'""");
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match in pattern.allMatches(source)) {
        keys.add(match.group(1)!);
      }
    }
    final missing = keys
        .where((key) => !AppStrings.enValues.containsKey(key))
        .toList();
    expect(keys, isNotEmpty);
    expect(missing, isEmpty);
  });

  test('placeholders are substituted per locale', () {
    expect(
      AppStrings.en.get('books.chapterCount', args: {'count': 3}),
      '3 chapters',
    );
    expect(AppStrings.zh.get('books.chapterCount', args: {'count': 3}), '3 章');
    expect(
      AppStrings.en.get('tabs.allTitle', args: {'count': 2}),
      'All tabs (2)',
    );
  });

  test('locale resolution defaults to English', () {
    expect(AppStrings.forLocale(null), same(AppStrings.en));
    expect(AppStrings.forLocale(const Locale('fr')), same(AppStrings.en));
    expect(AppStrings.forLocale(const Locale('zh')), same(AppStrings.zh));
    expect(AppStrings.forLocale(const Locale('zh', 'CN')), same(AppStrings.zh));
  });

  test('interface language defaults to English and persists', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.appLanguage, AppLanguage.english);
    expect(prefs.appLanguage.locale, const Locale('en'));

    await prefs.setAppLanguage(AppLanguage.simplifiedChinese);
    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.appLanguage, AppLanguage.simplifiedChinese);
    expect(reloaded.appLanguage.locale, const Locale('zh', 'CN'));
    expect(AppPrefs.kBackupPreferenceKeys, contains('appLanguage'));
  });

  test('unknown persisted language falls back to English', () async {
    SharedPreferences.setMockInitialValues({'appLanguage': 'klingon'});
    final prefs = await AppPrefs.load();
    expect(prefs.appLanguage, AppLanguage.english);
  });

  testWidgets('MaterialApp renders English by default and switches live', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => MaterialApp(
          locale: prefs.appLanguage.locale,
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(body: Text(context.s('nav.books'))),
          ),
        ),
      ),
    );
    expect(find.text('Bookshelf'), findsOneWidget);
    expect(find.text('书架'), findsNothing);

    await prefs.setAppLanguage(AppLanguage.simplifiedChinese);
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('Bookshelf'), findsNothing);

    await prefs.setAppLanguage(AppLanguage.english);
    await tester.pumpAndSettle();
    expect(find.text('Bookshelf'), findsOneWidget);
  });

  testWidgets('language settings switches the interface immediately', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => MaterialApp(
          locale: prefs.appLanguage.locale,
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: SettingsPage(prefs: prefs),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Language'), findsOneWidget);

    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    expect(find.text('简体中文'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);

    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(prefs.appLanguage, AppLanguage.simplifiedChinese);
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);
  });
}
