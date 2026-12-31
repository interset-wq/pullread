import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/settings/data_settings_page.dart';
import 'package:pullread/src/ui/settings/settings_page.dart';
import 'package:pullread/src/ui/settings/settings_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  Future<AppPrefs> pumpSettings(WidgetTester tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(prefs: prefs)));
    await tester.pump(const Duration(seconds: 4));
    return prefs;
  }

  testWidgets('root shows only navigation rows and current values', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);

    for (final title in [
      'Reading & Display',
      'Recent Reading',
      'Appearance & Icons',
      'Repositories & Sync',
      'Language',
      'File Display',
      'Storage & Data',
      'About PullRead',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('1.75 / 16 dp'), findsOneWidget);
    expect(find.text(prefs.platform.displayName), findsOneWidget);
    expect(find.text('清空收藏'), findsNothing);
    expect(find.text('检查更新'), findsNothing);
  });

  testWidgets('reading page exposes full-width sliders and reset action', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Reading & Display'));
    await tester.pumpAndSettle();

    expect(find.text('Body line height'), findsOneWidget);
    expect(find.byType(Slider), findsAtLeastNWidgets(2));
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Body rendering'), findsNothing);
    expect(find.text('Native'), findsNothing);

    await tester.scrollUntilVisible(find.text('Extra text scaling'), 400);
    await tester.pumpAndSettle();
    for (final label in [
      'Body font',
      'Body alignment',
      'Paragraph spacing',
      'First-line indent',
      'Extra text scaling',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    await prefs.setLineHeight(2.1);
    await prefs.setBodyFont('serif');
    await tester.scrollUntilVisible(find.text('Reset'), -400);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(prefs.lineHeight, 1.75);
    expect(prefs.bodyFont, 'system');
  });

  testWidgets('appearance hides desktop icon settings off Android', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.tap(find.text('Appearance & Icons'));
    await tester.pumpAndSettle();

    expect(find.text('Theme'), findsWidgets);
    expect(find.text('App icon'), findsNothing);
    expect(find.text('Tap feedback'), findsOneWidget);
    expect(find.text('Bookshelf tab'), findsOneWidget);
  });

  testWidgets('appearance can hide the bookshelf tab and reset restores it', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Appearance & Icons'));
    await tester.pumpAndSettle();

    expect(prefs.showBooksTab, isTrue);
    await tester.ensureVisible(find.text('Bookshelf tab'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookshelf tab'));
    await tester.pumpAndSettle();
    expect(prefs.showBooksTab, isFalse);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(prefs.showBooksTab, isTrue);
  });

  testWidgets('tap feedback switch updates preference and reset restores it', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Appearance & Icons'));
    await tester.pumpAndSettle();

    expect(prefs.tapFeedback, isTrue);
    await tester.ensureVisible(find.text('Tap feedback'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tap feedback'));
    await tester.pumpAndSettle();
    expect(prefs.tapFeedback, isFalse);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(prefs.tapFeedback, isTrue);
  });

  testWidgets('sliders persist only after the drag ends', (tester) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Reading & Display'));
    await tester.pumpAndSettle();

    // 排版组第一个滑杆是阅读字号（5 档分档滑杆），拖动跨档才改变值
    final slider = find.byType(Slider).first;
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(prefs.readingFontIndex, 1);

    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(prefs.readingFontIndex, 1, reason: '拖动中不写盘');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(prefs.readingFontIndex, isNot(1));
  });

  testWidgets('username is saved on focus loss, not per keystroke', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Repositories & Sync'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'new-owner');
    await tester.pump();
    expect(prefs.defaultOwner, isEmpty);

    await tester.tap(find.text('Repositories & Sync'));
    await tester.pumpAndSettle();
    expect(prefs.defaultOwner, 'new-owner');
  });

  testWidgets('background sync schedule appears and persists', (tester) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Repositories & Sync'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Background sync'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-frequency-dropdown')), findsNothing);

    await tester.tap(find.text('Background sync'));
    await tester.pumpAndSettle();
    expect(prefs.silentPull, isTrue);
    expect(find.byKey(const ValueKey('sync-frequency-dropdown')), findsOne);

    await tester.ensureVisible(
      find.byKey(const ValueKey('sync-frequency-dropdown')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sync-frequency-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hourly').last);
    await tester.pumpAndSettle();
    expect(prefs.syncFrequency.storageKey, 'hourly');
  });

  testWidgets('auto-hide reader header switch updates preference', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Reading & Display'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Auto-hide reader header'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(prefs.autoHideChrome, isTrue);
    await tester.tap(find.text('Auto-hide reader header'));
    await tester.pumpAndSettle();
    expect(prefs.autoHideChrome, isFalse);
  });

  test('settings search entries reference localized keys', () {
    for (final entry in kSettingsEntries) {
      expect(AppStrings.enValues.containsKey(entry.titleKey), isTrue);
      expect(AppStrings.zhValues.containsKey(entry.titleKey), isTrue);
      expect(AppStrings.enValues.containsKey(entry.sectionKey), isTrue);
      expect(AppStrings.zhValues.containsKey(entry.sectionKey), isTrue);
      expect(AppStrings.enValues.containsKey(entry.pageTitleKey), isTrue);
      expect(AppStrings.zhValues.containsKey(entry.pageTitleKey), isTrue);
    }
  });

  test('settings search no longer exposes the legacy renderer choice', () {
    expect(
      kSettingsEntries.any((entry) => entry.anchor == 'readerEngine'),
      isFalse,
    );
    expect(searchSettings('rendering engine'), isEmpty);
  });

  test('settings search matches titles and aliases with AND terms', () {
    List<String> titles(String query, AppStrings strings) =>
        searchSettings(query).map((e) => e.displayTitle(strings)).toList();
    final zh = AppStrings.zh;
    expect(titles('行距', zh), contains('正文行距'));
    expect(titles('深色', zh), contains('主题'));
    expect(titles('待写回', zh), contains('未写回的修改'));
    expect(titles('最近阅读', zh), contains('最近阅读'));
    expect(titles('振动', zh), contains('点击反馈'));
    expect(titles('触感', zh), contains('点击反馈'));
    expect(titles('提示音', zh), contains('点击反馈'));
    expect(titles('字体', zh), contains('正文字体'));
    expect(titles('两端对齐', zh), contains('正文对齐'));
    expect(titles('段落', zh), contains('段落间距'));
    expect(titles('首行缩进', zh), contains('首行缩进'));
    expect(titles('动态字体', zh), contains('字号额外缩放'));
    expect(titles('顶栏', zh), contains('滚动隐藏阅读顶栏'));
    expect(titles('章节编号', zh), contains('目录章节编号'));
    expect(titles('纸色', zh), contains('阅读纸色'));
    expect(titles('oled', zh), contains('阅读纸色'));
    expect(titles('中文', zh), contains('语言'));
    expect(titles('同步频率', zh), contains('同步频率'));
    expect(
      titles('immersive', AppStrings.en),
      contains('Auto-hide reader header'),
    );
    expect(
      titles('chapter numbering', AppStrings.en),
      contains('TOC chapter numbering'),
    );
    expect(titles('paper color', AppStrings.en), contains('Reading paper'));
    expect(titles('language', AppStrings.en), contains('Language'));
    expect(titles('sync schedule', AppStrings.en), contains('Sync schedule'));
    expect(titles('诊断', zh), contains('诊断日志'));
    expect(titles('日志', zh), contains('诊断日志'));
    expect(titles('书籍', zh), contains('仓库页书籍区'));
    expect(titles('detected', zh), contains('仓库页书籍区'));
    expect(titles('行距 深色', zh), isEmpty);
    expect(titles('   ', zh), isEmpty);
    expect(titles('不存在的设置项', zh), isEmpty);
    expect(titles('书签', zh), contains('导出备份'));
    final en = AppStrings.en;
    expect(titles('line height', en), contains('Body line height'));
    expect(titles('dark', en), contains('Theme'));
    expect(titles('diagnostics', en), contains('Diagnostics log'));
    expect(titles('detected', en), contains('Books in repositories'));
    expect(titles('底部导航', zh), contains('书架标签页'));
    expect(titles('bookshelf tab', en), contains('Bookshelf tab'));
    expect(titles('行距', en), contains('Body line height'));
  });

  testWidgets('search result jumps to the matching setting', (tester) async {
    await pumpSettings(tester);
    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();

    expect(
      find.text('Search setting names or aliases, for example:'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), '阈值');
    await tester.pumpAndSettle();
    expect(find.text('Code fold threshold'), findsOneWidget);
    expect(find.text('Reading & Display · Code blocks'), findsOneWidget);

    await tester.tap(find.text('Code fold threshold'));
    await tester.pumpAndSettle();
    expect(find.text('Reading & Display'), findsOneWidget);
    expect(find.text('Code fold threshold'), findsOneWidget);
    // 目标行在首屏之外，锚点应在进入后把它滚进可视区。
    final dy = tester.getTopLeft(find.text('Code fold threshold')).dy;
    expect(dy, greaterThanOrEqualTo(0));
    expect(dy, lessThan(600));
  });

  testWidgets('settings search jumps to the language page', (tester) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '简体中文');
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Language · Interface'), findsOneWidget);

    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    expect(prefs.appLanguage.name, 'system');
    expect(find.text('Follow system'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(prefs.appLanguage.name, 'english');
  });

  testWidgets('settings search UI follows the Chinese locale', (tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: SettingsPage(prefs: prefs),
      ),
    );
    await tester.pump(const Duration(seconds: 4));

    await tester.tap(find.byTooltip('搜索设置'));
    await tester.pumpAndSettle();
    expect(find.text('可直接搜索设置名或别名，例如：'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'line height');
    await tester.pumpAndSettle();
    expect(find.text('正文行距'), findsOneWidget);
    expect(find.text('阅读与显示 · 排版'), findsOneWidget);
  });

  testWidgets('settings fit 320 dp at 2.0 text scale in dark mode', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: SettingsPage(prefs: prefs),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Reading & Display'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('data page separates dangerous operations', (tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: DataSettingsPage(prefs: prefs)));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Danger zone'), findsOneWidget);
    expect(find.text('Clear reading history'), findsOneWidget);
    expect(find.text('Clear favorites'), findsOneWidget);
    expect(find.text('Storage usage'), findsOneWidget);
    expect(find.text('Pending write-backs'), findsOneWidget);
    expect(find.text('Diagnostics log'), findsOneWidget);
    expect(find.text('Clear search history'), findsOneWidget);
  });

  testWidgets('clearing search history requires confirmation and empties it', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    await prefs.addSearchHistory('flutter');
    await prefs.addSearchHistory('dart');
    await tester.pumpWidget(MaterialApp(home: DataSettingsPage(prefs: prefs)));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('2 search history entries'), findsOneWidget);

    await tester.tap(find.text('Clear search history'));
    await tester.pumpAndSettle();
    // 确认弹窗出现，取消不清空
    expect(
      find.textContaining('Delete all 2 search history entries'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(prefs.searchHistory, hasLength(2));

    await tester.tap(find.text('Clear search history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear').last);
    await tester.pumpAndSettle();
    expect(prefs.searchHistory, isEmpty);
    expect(find.text('No search history'), findsOneWidget);
  });

  testWidgets('data page opens the cross-device backup guide', (tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: DataSettingsPage(prefs: prefs)));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.scrollUntilVisible(
      find.text('Move to another device'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to another device'));
    await tester.pumpAndSettle();

    expect(find.textContaining('save or share the .zip'), findsOneWidget);
    expect(find.textContaining('Git credentials'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Git credentials'), findsNothing);
  });

  testWidgets('data page follows the Chinese locale', (tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: DataSettingsPage(prefs: prefs),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('危险操作'), findsOneWidget);
    expect(find.text('清空收藏'), findsOneWidget);
    expect(find.text('存储占用'), findsOneWidget);
    expect(find.text('诊断日志'), findsOneWidget);
  });
}
