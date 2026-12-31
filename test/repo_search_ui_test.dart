import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 仓库页搜索框：文件名过滤与「文件名 / 正文」切换。
Widget _zhApp(Widget home) => MaterialApp(
  locale: const Locale('zh', 'CN'),
  supportedLocales: AppStrings.supportedLocales,
  localizationsDelegates: AppStrings.localizationsDelegates,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('search filters by file name and toggles content mode', (
    tester,
  ) async {
    final repo = Directory.systemTemp.createTempSync('repo-search-ui');
    addTearDown(() {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    });
    File('${repo.path}${Platform.pathSeparator}alpha.md')
        .writeAsStringSync('# alpha\n\n正文里有 Flutter 关键字');
    File('${repo.path}${Platform.pathSeparator}beta.md')
        .writeAsStringSync('# beta\n\n别的正文');

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    // 后台 isolate 扫描需要真实异步时间
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    expect(find.text('alpha.md'), findsWidgets);
    expect(find.text('beta.md'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, 'alp');
    await tester.pump();
    expect(find.text('alpha.md'), findsWidgets);
    expect(find.text('beta.md'), findsNothing);

    // 切到正文模式：输入不变，结果改为正文命中
    await tester.tap(find.byTooltip('搜索正文'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump();
    expect(find.text('alpha.md'), findsWidgets);
    expect(find.text('beta.md'), findsNothing);

    // 清空后回到普通目录列表
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.text('beta.md'), findsWidgets);
  });

  testWidgets('content search pages beyond 60 hits with load more', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 20000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = Directory.systemTemp.createTempSync('repo-search-paging');
    addTearDown(() {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    });
    for (var i = 0; i < 65; i++) {
      final name = 'page-${i.toString().padLeft(2, '0')}.md';
      File('${repo.path}${Platform.pathSeparator}$name')
          .writeAsStringSync('# $name\n\nneedle content');
    }

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.pump();
    await tester.tap(find.byTooltip('搜索正文'));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
    }

    expect(find.textContaining('共 65 个命中文件'), findsOneWidget);
    expect(find.textContaining('已显示 60 / 65'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(60));

    await tester.tap(find.textContaining('加载更多'));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
    }

    expect(find.text('共 65 个命中文件'), findsOneWidget);
    expect(find.textContaining('加载更多'), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(65));
  });

  testWidgets('Ctrl+F focuses search and Esc clears it', (tester) async {
    final repo = Directory.systemTemp.createTempSync('repo-search-shortcut');
    addTearDown(() {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    });
    File('${repo.path}${Platform.pathSeparator}alpha.md')
        .writeAsStringSync('# alpha\n');
    File('${repo.path}${Platform.pathSeparator}beta.md')
        .writeAsStringSync('# beta\n');

    await tester.pumpWidget(_zhApp(RepoPage(repoDir: repo)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final searchBar = tester.widget<SearchBar>(find.byType(SearchBar));
    expect(searchBar.focusNode?.hasFocus, isTrue);

    await tester.enterText(find.byType(TextField).first, 'alp');
    await tester.pump();
    expect(find.text('beta.md'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('beta.md'), findsWidgets);
  });
}
