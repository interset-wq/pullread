import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

    expect(find.text('正文行距'), findsOneWidget);
    expect(find.byType(Slider), findsAtLeastNWidgets(2));
    expect(find.text('恢复默认'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('字号额外缩放'), 400);
    await tester.pumpAndSettle();
    for (final label in ['正文字体', '正文对齐', '段落间距', '首行缩进', '字号额外缩放']) {
      expect(find.text(label), findsOneWidget);
    }

    await prefs.setLineHeight(2.1);
    await prefs.setBodyFont('serif');
    await tester.scrollUntilVisible(find.text('恢复默认'), -400);
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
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

    expect(find.text('主题'), findsWidgets);
    expect(find.text('桌面图标'), findsNothing);
    expect(find.text('点击反馈'), findsOneWidget);
  });

  testWidgets('tap feedback switch updates preference and reset restores it', (
    tester,
  ) async {
    final prefs = await pumpSettings(tester);
    await tester.tap(find.text('Appearance & Icons'));
    await tester.pumpAndSettle();

    expect(prefs.tapFeedback, isTrue);
    await tester.ensureVisible(find.text('点击反馈'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点击反馈'));
    await tester.pumpAndSettle();
    expect(prefs.tapFeedback, isFalse);

    await tester.tap(find.text('恢复默认'));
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

    await tester.tap(find.text('仓库与同步'));
    await tester.pumpAndSettle();
    expect(prefs.defaultOwner, 'new-owner');
  });

  test('settings search matches titles and aliases with AND terms', () {
    expect(searchSettings('行距').map((e) => e.title), contains('正文行距'));
    expect(searchSettings('深色').map((e) => e.title), contains('主题'));
    expect(searchSettings('待写回').map((e) => e.title), contains('未写回的修改'));
    expect(searchSettings('最近阅读').map((e) => e.title), contains('最近阅读'));
    expect(searchSettings('振动').map((e) => e.title), contains('点击反馈'));
    expect(searchSettings('触感').map((e) => e.title), contains('点击反馈'));
    expect(searchSettings('提示音').map((e) => e.title), contains('点击反馈'));
    expect(searchSettings('字体').map((e) => e.title), contains('正文字体'));
    expect(searchSettings('两端对齐').map((e) => e.title), contains('正文对齐'));
    expect(searchSettings('段落').map((e) => e.title), contains('段落间距'));
    expect(searchSettings('首行缩进').map((e) => e.title), contains('首行缩进'));
    expect(searchSettings('动态字体').map((e) => e.title), contains('字号额外缩放'));
    expect(searchSettings('诊断').map((e) => e.title), contains('诊断日志'));
    expect(searchSettings('日志').map((e) => e.title), contains('诊断日志'));
    expect(searchSettings('书籍').map((e) => e.title), contains('仓库页书籍区'));
    expect(searchSettings('detected').map((e) => e.title), contains('仓库页书籍区'));
    expect(searchSettings('行距 深色'), isEmpty);
    expect(searchSettings('   '), isEmpty);
    expect(searchSettings('不存在的设置项'), isEmpty);
  });

  testWidgets('search result jumps to the matching setting', (tester) async {
    await pumpSettings(tester);
    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();

    expect(find.text('可直接搜索设置名或别名，例如：'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '阈值');
    await tester.pumpAndSettle();
    expect(find.text('代码折叠阈值'), findsOneWidget);
    expect(find.text('阅读与显示 · 代码块'), findsOneWidget);

    await tester.tap(find.text('代码折叠阈值'));
    await tester.pumpAndSettle();
    expect(find.text('阅读与显示'), findsOneWidget);
    expect(find.text('代码折叠阈值'), findsOneWidget);
    // 目标行在首屏之外，锚点应在进入后把它滚进可视区。
    final dy = tester.getTopLeft(find.text('代码折叠阈值')).dy;
    expect(dy, greaterThanOrEqualTo(0));
    expect(dy, lessThan(600));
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

    expect(find.text('危险操作'), findsOneWidget);
    expect(find.text('清空阅读历史'), findsOneWidget);
    expect(find.text('清空收藏'), findsOneWidget);
    expect(find.text('存储占用'), findsOneWidget);
    expect(find.text('未写回的修改'), findsOneWidget);
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('清空搜索历史'), findsOneWidget);
  });

  testWidgets('clearing search history requires confirmation and empties it', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    await prefs.addSearchHistory('flutter');
    await prefs.addSearchHistory('dart');
    await tester.pumpWidget(MaterialApp(home: DataSettingsPage(prefs: prefs)));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('2 条搜索历史'), findsOneWidget);

    await tester.tap(find.text('清空搜索历史'));
    await tester.pumpAndSettle();
    // 确认弹窗出现，取消不清空
    expect(find.textContaining('将删除 2 条搜索历史'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(prefs.searchHistory, hasLength(2));

    await tester.tap(find.text('清空搜索历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();
    expect(prefs.searchHistory, isEmpty);
    expect(find.text('暂无搜索历史'), findsOneWidget);
  });
}
