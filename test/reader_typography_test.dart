import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/reader/reader_typography.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/reader_typography_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  test('typography defaults, normalization and clamping', () {
    const defaults = ReaderTypography.defaults;
    expect(defaults.fontFamily, ReaderFontFamily.system);
    expect(defaults.align, ReaderTextAlign.left);
    expect(defaults.paragraphSpacing, 0.9);
    expect(defaults.paragraphIndent, 0);

    final changed = defaults.copyWith(
      fontFamily: 'nope',
      align: 'nope',
      paragraphSpacing: 99,
      paragraphIndent: -3,
    );
    expect(changed.fontFamily, ReaderFontFamily.system);
    expect(changed.align, ReaderTextAlign.left);
    expect(changed.paragraphSpacing, 1.8);
    expect(changed.paragraphIndent, 0);

    expect(
      AppStrings.zh.get(ReaderFontFamily.labelKey(ReaderFontFamily.serif)),
      '衬线',
    );
    expect(
      AppStrings.en.get(ReaderFontFamily.labelKey(ReaderFontFamily.serif)),
      'Serif',
    );
    expect(
      AppStrings.zh.get(ReaderTextAlign.labelKey(ReaderTextAlign.justify)),
      '两端对齐',
    );
    expect(
      AppStrings.en.get(ReaderTextAlign.labelKey(ReaderTextAlign.justify)),
      'Justify',
    );
  });

  test('override keeps only explicitly set fields and merges over base', () {
    const override = ReaderTypographyOverride(
      fontFamily: ReaderFontFamily.serif,
      align: ReaderTextAlign.justify,
    );
    expect(override.isEmpty, isFalse);
    final applied = override.apply(ReaderTypography.defaults);
    expect(applied.fontFamily, ReaderFontFamily.serif);
    expect(applied.align, ReaderTextAlign.justify);
    expect(applied.paragraphSpacing, 0.9);
    expect(applied.paragraphIndent, 0);

    final parsed = ReaderTypographyOverride.fromJson({
      'fontFamily': 'serif',
      'align': 'bad',
      'paragraphSpacing': 2.5,
      'paragraphIndent': 'bad',
    });
    expect(parsed, isNotNull);
    expect(parsed!.fontFamily, ReaderFontFamily.serif);
    expect(parsed.align, isNull);
    expect(parsed.paragraphSpacing, 1.8);
    expect(parsed.paragraphIndent, isNull);

    expect(ReaderTypographyOverride.fromJson({'fontFamily': 'bad'}), isNull);
    expect(ReaderTypographyOverride.fromJson('bad'), isNull);
  });

  test('typography store persists repo and per-book overrides', () async {
    final parent = await Directory.systemTemp.createTemp('pullread-typo-');
    final repoRoot = p.join(parent.path, 'my-repo');
    await Directory(repoRoot).create();
    try {
      var typography = ReaderTypographyStore.resolve(
        global: ReaderTypography.defaults,
        repoRoot: repoRoot,
        bookKey: 'root:book-a',
      );
      expect(typography.fontFamily, ReaderFontFamily.system);

      ReaderTypographyStore.writeRepo(
        repoRoot,
        const ReaderTypographyOverride(
          fontFamily: ReaderFontFamily.serif,
          paragraphIndent: 2,
        ),
      );
      final stored = File(
        p.join(parent.path, '.meta', 'typography', 'my-repo.json'),
      );
      expect(stored.existsSync(), isTrue);

      typography = ReaderTypographyStore.resolve(
        global: ReaderTypography.defaults,
        repoRoot: repoRoot,
      );
      expect(typography.fontFamily, ReaderFontFamily.serif);
      expect(typography.paragraphIndent, 2);
      expect(typography.paragraphSpacing, 0.9);

      ReaderTypographyStore.writeBook(
        repoRoot,
        'root:book-a',
        const ReaderTypographyOverride(
          align: ReaderTextAlign.justify,
          paragraphSpacing: 1.2,
        ),
      );
      typography = ReaderTypographyStore.resolve(
        global: ReaderTypography.defaults,
        repoRoot: repoRoot,
        bookKey: 'root:book-a',
      );
      expect(typography.fontFamily, ReaderFontFamily.serif);
      expect(typography.align, ReaderTextAlign.justify);
      expect(typography.paragraphSpacing, 1.2);
      expect(typography.paragraphIndent, 2);

      final otherBook = ReaderTypographyStore.resolve(
        global: ReaderTypography.defaults,
        repoRoot: repoRoot,
        bookKey: 'root:book-b',
      );
      expect(otherBook.align, ReaderTextAlign.left);
      expect(otherBook.paragraphSpacing, 0.9);

      // 清空局部覆盖后回到全局默认。
      ReaderTypographyStore.writeBook(
        repoRoot,
        'root:book-a',
        const ReaderTypographyOverride(),
      );
      expect(
        ReaderTypographyStore.readBook(repoRoot, 'root:book-a').isEmpty,
        isTrue,
      );
      ReaderTypographyStore.writeRepo(
        repoRoot,
        const ReaderTypographyOverride(),
      );
      expect(ReaderTypographyStore.readRepo(repoRoot).isEmpty, isTrue);

      // 损坏文件静默降级。
      stored.writeAsStringSync('{not-json');
      expect(ReaderTypographyStore.readRepo(repoRoot).isEmpty, isTrue);
    } finally {
      await parent.delete(recursive: true);
    }
  });

  testWidgets('typography sheet updates global, repo and book scopes', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    final parent = await tester.runAsync(
      () => Directory.systemTemp.createTemp('pullread-typo-sheet-'),
    );
    final repoRoot = p.join(parent!.path, 'repo');
    await tester.runAsync(() => Directory(repoRoot).create());
    addTearDown(() => tester.runAsync(() => parent.delete(recursive: true)));
    var changed = 0;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showReaderTypographySheet(
                  context,
                  repoRoot: repoRoot,
                  bookKey: 'root:book',
                  onChanged: () => changed++,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('排版'), findsOneWidget);
    expect(find.text('正文字体'), findsOneWidget);

    // 全局字体。
    await tester.tap(find.text('衬线'));
    await tester.pumpAndSettle();
    expect(prefs.bodyFont, ReaderFontFamily.serif);

    // 本仓库对齐：只覆盖对齐，字体继续跟随全局。
    await tester.tap(find.text('本仓库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('两端对齐'));
    await tester.pumpAndSettle();
    final repo = ReaderTypographyStore.readRepo(repoRoot);
    expect(repo.align, ReaderTextAlign.justify);
    expect(repo.fontFamily, isNull);
    expect(prefs.readerTextAlign, ReaderTextAlign.left);

    // 本书字体覆盖，然后恢复默认清空。
    await tester.tap(find.text('本书'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('无衬线'));
    await tester.pumpAndSettle();
    expect(
      ReaderTypographyStore.readBook(repoRoot, 'root:book').fontFamily,
      ReaderFontFamily.sans,
    );
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(
      ReaderTypographyStore.readBook(repoRoot, 'root:book').isEmpty,
      isTrue,
    );
    expect(changed, greaterThan(0));
  });
}
