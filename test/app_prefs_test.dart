import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/platforms/git_platform.dart';
import 'package:pullread/src/reader/reader_typography.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 偏好设置：默认值、越界收敛、持久化与搜索历史。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  test('defaults', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.mode, ThemeMode.system);
    expect(prefs.platform, GitPlatform.gitcode);
    expect(prefs.defaultOwner, '');
    expect(prefs.lineHeight, 1.75);
    expect(prefs.pageMargin, 16);
    expect(prefs.keepScreenOn, isTrue);
    expect(prefs.treeMode, isFalse);
    expect(prefs.showRepoBooks, isFalse);
    expect(prefs.dirTags, isTrue);
    expect(prefs.searchHistory, isEmpty);
    expect(prefs.tapFeedback, isTrue);
  });

  test('clamps persisted values into safe ranges', () async {
    SharedPreferences.setMockInitialValues({
      'lineHeight': 9.0,
      'pageMargin': 2.0,
      'appIcon': 'nope',
      // 旧版本曾用字符串存布尔：'0' 应被识别为 false
      'codeLineNumbers': '0',
    });
    final prefs = await AppPrefs.load();
    expect(prefs.lineHeight, 2.2);
    expect(prefs.pageMargin, 8.0);
    expect(prefs.appIcon, 'book', reason: '非法图标回退默认');
    expect(prefs.codeLineNumbers, isFalse);
  });

  test('setters persist across a reload', () async {
    final prefs = await AppPrefs.load();
    await prefs.setMode(ThemeMode.dark);
    await prefs.setPlatform(GitPlatform.github);
    await prefs.setDefaultOwner('me');
    await prefs.setTreeMode(true);
    await prefs.setShowRepoBooks(true);
    await prefs.setLineHeight(1.9);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.mode, ThemeMode.dark);
    expect(reloaded.platform, GitPlatform.github);
    expect(reloaded.defaultOwner, 'me');
    expect(reloaded.treeMode, isTrue);
    expect(reloaded.showRepoBooks, isTrue);
    expect(reloaded.lineHeight, 1.9);
  });

  test('search history dedupes, caps at 12 and can be removed', () async {
    final prefs = await AppPrefs.load();
    for (var i = 0; i < 15; i++) {
      await prefs.addSearchHistory('q$i');
    }
    expect(prefs.searchHistory.length, 12);
    expect(prefs.searchHistory.first, 'q14');

    await prefs.addSearchHistory('q5');
    expect(prefs.searchHistory.first, 'q5');
    expect(
      prefs.searchHistory.where((e) => e == 'q5').length,
      1,
      reason: '重复查询应去重并移到最前',
    );

    await prefs.removeSearchHistory('q5');
    expect(prefs.searchHistory.contains('q5'), isFalse);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.searchHistory, prefs.searchHistory);
  });

  test('search history can be cleared', () async {
    final prefs = await AppPrefs.load();
    await prefs.addSearchHistory('one');
    await prefs.addSearchHistory('two');
    await prefs.clearSearchHistory();
    expect(prefs.searchHistory, isEmpty);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.searchHistory, isEmpty);
  });

  test('loading with corrupt values keeps startup safe', () async {
    SharedPreferences.setMockInitialValues({'lineHeight': 'not-a-double'});
    final prefs = await AppPrefs.load();
    // getDouble/getInt 抛类型异常后整体回退默认值，但不影响启动
    expect(prefs.lineHeight, 1.75);
  });

  test('typography prefs default, persist and clamp', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.bodyFont, ReaderFontFamily.system);
    expect(prefs.readerTextAlign, ReaderTextAlign.left);
    expect(prefs.paragraphSpacing, 0.9);
    expect(prefs.paragraphIndent, 0);
    expect(prefs.textScaleMultiplier, 1.0);

    await prefs.setBodyFont(ReaderFontFamily.serif);
    await prefs.setReaderTextAlign(ReaderTextAlign.justify);
    await prefs.setParagraphSpacing(1.3);
    await prefs.setParagraphIndent(2);
    await prefs.setTextScaleMultiplier(1.4);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.bodyFont, ReaderFontFamily.serif);
    expect(reloaded.readerTextAlign, ReaderTextAlign.justify);
    expect(reloaded.paragraphSpacing, 1.3);
    expect(reloaded.paragraphIndent, 2);
    expect(reloaded.textScaleMultiplier, 1.4);

    await reloaded.setBodyFont('bad');
    expect(reloaded.bodyFont, ReaderFontFamily.serif);
    await reloaded.setReaderTextAlign('bad');
    expect(reloaded.readerTextAlign, ReaderTextAlign.justify);
    await reloaded.setParagraphSpacing(99);
    expect(reloaded.paragraphSpacing, 1.8);
    await reloaded.setParagraphIndent(-3);
    expect(reloaded.paragraphIndent, 0);
    await reloaded.setTextScaleMultiplier(9);
    expect(reloaded.textScaleMultiplier, 1.6);
  });

  test('invalid persisted typography values fall back safely', () async {
    SharedPreferences.setMockInitialValues({
      'bodyFont': 'nope',
      'readerTextAlign': 'nope',
      'paragraphSpacing': 99.0,
      'paragraphIndent': -1.0,
      'textScaleMultiplier': 0.1,
    });
    final prefs = await AppPrefs.load();
    expect(prefs.bodyFont, ReaderFontFamily.system);
    expect(prefs.readerTextAlign, ReaderTextAlign.left);
    expect(prefs.paragraphSpacing, 1.8);
    expect(prefs.paragraphIndent, 0);
    expect(prefs.textScaleMultiplier, 0.8);
  });

  test('reader engine defaults to web and persists both values', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.readerEngine, AppPrefs.kReaderEngineWeb);

    await prefs.setReaderEngine(AppPrefs.kReaderEngineNative);
    expect(prefs.readerEngine, AppPrefs.kReaderEngineNative);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.readerEngine, AppPrefs.kReaderEngineNative);

    // 非法值被忽略，不写坏设置
    await reloaded.setReaderEngine('nope');
    expect(reloaded.readerEngine, AppPrefs.kReaderEngineNative);
  });

  test('unknown persisted reader engine falls back to web', () async {
    SharedPreferences.setMockInitialValues({'readerEngine': 'nope'});
    final prefs = await AppPrefs.load();
    expect(prefs.readerEngine, AppPrefs.kReaderEngineWeb);
  });

  test('tap feedback defaults on, persists and migrates old key', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.tapFeedback, isTrue);

    await prefs.setTapFeedback(false);
    expect(prefs.tapFeedback, isFalse);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.tapFeedback, isFalse);

    await reloaded.setTapFeedback(true);
    expect(reloaded.tapFeedback, isTrue);

    // 旧版本写入的 hapticFeedback 键仍然生效，新键优先
    SharedPreferences.setMockInitialValues({
      'hapticFeedback': false,
      'tapFeedback': true,
    });
    AppPrefs.resetForTest();
    expect((await AppPrefs.load()).tapFeedback, isTrue);
    SharedPreferences.setMockInitialValues({'hapticFeedback': false});
    AppPrefs.resetForTest();
    expect((await AppPrefs.load()).tapFeedback, isFalse);
  });

  test('obsidian compat defaults off and persists', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.obsidianCompat, isFalse);

    await prefs.setObsidianCompat(true);
    expect(prefs.obsidianCompat, isTrue);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.obsidianCompat, isTrue);

    await reloaded.setObsidianCompat(false);
    expect(reloaded.obsidianCompat, isFalse);
  });
}
