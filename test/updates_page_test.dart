import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/ui/updates_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 更新收件箱：跨仓库聚合 recentChanges，打开即清除，可全部已读。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  late Directory root;
  late Directory repoA;

  setUp(() {
    root = Directory.systemTemp.createTempSync('updates-repo');
    repoA = Directory('${root.path}${Platform.pathSeparator}a')..createSync();
    File('${repoA.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# 笔记\n\n正文内容足够长，让阅读页能正常渲染。\n');
  });

  tearDown(() {
    // Windows 上后台扫描 isolate 可能还短暂持有句柄，清理失败不影响断言
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // 忽略
    }
  });

  testWidgets('lists grouped changes and clears one on open', (tester) async {
    RepoMeta.setRecentChanges(repoA.path, const [
      RepoChange(path: 'note.md', added: true),
      RepoChange(path: 'sub/old.md', added: false),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: UpdatesPage(sources: [(name: 'notes', root: repoA)]),
      ),
    );
    await tester.pump();

    expect(find.text('更新收件箱'), findsOneWidget);
    expect(find.text('notes'), findsOneWidget);
    expect(find.text('note.md'), findsOneWidget);
    expect(find.text('old.md'), findsOneWidget);
    expect(find.text('新增文件'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('sub'), findsOneWidget);

    await tester.tap(find.text('note.md'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 打开阅读页后标记已清除
    expect(
      RepoMeta.readRecentChanges(repoA.path).containsKey('note.md'),
      false,
    );

    // 返回收件箱：note.md 从列表消失，另一条还在
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();
    expect(find.text('note.md'), findsNothing);
    expect(find.text('old.md'), findsOneWidget);
  });

  testWidgets('mark all read empties the inbox', (tester) async {
    RepoMeta.setRecentChanges(repoA.path, const [
      RepoChange(path: 'note.md', added: false),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: UpdatesPage(sources: [(name: 'notes', root: repoA)]),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('全部已读'));
    await tester.pump();

    expect(find.text('没有未读的更新'), findsOneWidget);
    expect(RepoMeta.readRecentChanges(repoA.path), isEmpty);
  });

  testWidgets('filters by search and change type and clears filters', (
    tester,
  ) async {
    RepoMeta.setRecentChanges(repoA.path, const [
      RepoChange(path: 'note.md', added: true),
      RepoChange(path: 'sub/old.md', added: false),
      RepoChange(path: 'gone.md', added: false, deleted: true),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: UpdatesPage(sources: [(name: 'notes', root: repoA)]),
      ),
    );
    await tester.pump();

    expect(find.text('note.md'), findsOneWidget);
    expect(find.text('old.md'), findsOneWidget);
    expect(find.text('gone.md'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('updates-search')), 'old');
    await tester.pump();
    expect(find.text('note.md'), findsNothing);
    expect(find.text('old.md'), findsOneWidget);
    expect(find.text('gone.md'), findsNothing);

    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('updates-filter-deleted')));
    await tester.pump();
    expect(find.text('gone.md'), findsOneWidget);
    expect(find.text('note.md'), findsNothing);
    expect(find.text('old.md'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('updates-filter-added')));
    await tester.pump();
    expect(find.text('note.md'), findsOneWidget);
    expect(find.text('gone.md'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('updates-search')),
      'missing',
    );
    await tester.pump();
    expect(find.text('没有匹配的更新'), findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pump();
    expect(find.text('note.md'), findsOneWidget);
    expect(find.text('old.md'), findsOneWidget);
    expect(find.text('gone.md'), findsOneWidget);
  });

  testWidgets('dismisses one item and shows review progress', (tester) async {
    RepoMeta.setRecentChanges(repoA.path, const [
      RepoChange(path: 'note.md', added: true),
      RepoChange(path: 'sub/old.md', added: false),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: UpdatesPage(sources: [(name: 'notes', root: repoA)]),
      ),
    );
    await tester.pump();

    expect(find.text('已查看 0/2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('updates-dismiss-note.md')));
    await tester.pump();

    expect(find.text('note.md'), findsNothing);
    expect(find.text('old.md'), findsOneWidget);
    expect(find.text('已查看 1/2'), findsOneWidget);
    expect(RepoMeta.readRecentChanges(repoA.path), {'sub/old.md': 'm'});
    expect(RepoMeta.readReview(repoA.path)?.isReviewed('note.md'), isTrue);
  });
}
