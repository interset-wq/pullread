import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/global_search_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 跨仓库搜索：结果按仓库分组；改仓库过滤后立即重跑。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repoA;
  late Directory repoB;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    root = Directory.systemTemp.createTempSync('global-search');
    repoA = Directory('${root.path}${Platform.pathSeparator}a')..createSync();
    repoB = Directory('${root.path}${Platform.pathSeparator}b')..createSync();
    File('${repoA.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('flutter state 在 a');
    File('${repoB.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('flutter state 在 b');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // 忽略
    }
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: GlobalSearchPage(repos: [repoA, repoB]),
      ),
    );
    await tester.pump();
  }

  Future<void> settleSearch(WidgetTester tester, int debounceMs) async {
    await tester.pump(Duration(milliseconds: debounceMs));
    // 检索在 isolate 里逐仓库读盘：多给几轮真实异步时间，每轮后渲染一次
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
    }
  }

  testWidgets('groups hits by repo and re-runs when the filter changes', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), 'flutter');
    await settleSearch(tester, 450);

    expect(find.byType(ListTile), findsNWidgets(2), reason: '两个仓库各命中一条');

    // 只选仓库 a：过滤条件变化的当下就应重跑，不需要再改查询
    await tester.tap(find.widgetWithText(FilterChip, 'a'));
    await settleSearch(tester, 250);
    expect(find.byType(ListTile), findsOneWidget);
  });

  testWidgets('loads more hits per source beyond the first page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 20000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (var i = 0; i < 65; i++) {
      File('${repoA.path}${Platform.pathSeparator}extra-$i.md')
          .writeAsStringSync('flutter extra $i');
    }

    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), 'flutter');
    await settleSearch(tester, 450);

    // repoA 共 66 个命中（含 setUp 的 note.md），首页 60 个 + repoB 1 个
    expect(find.byType(ListTile), findsNWidgets(61));
    expect(find.textContaining('已显示 60 / 66'), findsOneWidget);

    await tester.tap(find.textContaining('加载更多'));
    await tester.pump();
    await settleSearch(tester, 50);

    expect(find.byType(ListTile), findsNWidgets(67));
    expect(find.textContaining('加载更多'), findsNothing);
  });

  testWidgets('shows syntax help and reports invalid query syntax', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byTooltip('搜索语法'));
    await tester.pumpAndSettle();
    expect(find.text('搜索语法'), findsWidgets);
    final examples = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(examples.data, contains('"flutter state" path:docs'));
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '/(/');
    await settleSearch(tester, 450);
    expect(find.textContaining('搜索语法有误'), findsOneWidget);
  });

  testWidgets('saves a search with mode/sources and re-applies it', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), 'flutter');
    await settleSearch(tester, 450);

    await tester.tap(find.widgetWithText(FilterChip, 'a'));
    await settleSearch(tester, 250);
    expect(find.byType(ListTile), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('save-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('saved-search-name')),
      '只在 A',
    );
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(prefs.savedSearches, hasLength(1));
    expect(prefs.savedSearches.single.name, '只在 A');
    expect(prefs.savedSearches.single.query, 'flutter');
    expect(prefs.savedSearches.single.sources, ['a']);

    // Clear the query, then run the saved search from the empty state.
    await tester.tap(find.byTooltip('清空'));
    await tester.pump();
    expect(find.text('已保存的搜索'), findsOneWidget);
    expect(find.text('只在 A'), findsOneWidget);
    expect(find.text('flutter'), findsOneWidget);

    await tester.tap(find.text('只在 A'));
    await tester.pump();
    await settleSearch(tester, 450);
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('只在 A'), findsNothing, reason: '运行后显示结果而非空态');

    // Removing the saved search from the empty state clears persisted data.
    await tester.tap(find.byTooltip('清空'));
    await tester.pump();
    final chip = tester.widget<InputChip>(
      find.byWidgetPredicate((widget) => widget is InputChip),
    );
    chip.onDeleted?.call();
    await tester.pump();
    expect(prefs.savedSearches, isEmpty);
    expect(find.text('已保存的搜索'), findsNothing);
  });

  testWidgets('searches local mirrors and labels them apart from repos', (
    tester,
  ) async {
    final localRoot = Directory('${root.path}${Platform.pathSeparator}local')
      ..createSync();
    final mirror = Directory('${localRoot.path}${Platform.pathSeparator}a')
      ..createSync();
    File('${mirror.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('flutter local');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: GlobalSearchPage(repos: [repoA], locals: [mirror]),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'flutter');
    await settleSearch(tester, 450);

    expect(find.byType(ListTile), findsNWidgets(2), reason: '仓库与本地镜像各命中一条');
    // 同名来源用「本地 · 」前缀区分（分组标题与过滤标签都会出现）
    expect(find.text('本地 · a'), findsWidgets);
  });
}
