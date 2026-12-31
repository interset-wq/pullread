import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/ui/bookmarks_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 书签页交互：按仓库分组列出书签并删除。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('bookmarks-ui');
    repo = Directory('${root.path}${Platform.pathSeparator}notes')
      ..createSync();
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  testWidgets('bookmarks page lists groups and deletes a row', (tester) async {
    RepoMeta.addBookmark(
      repo.path,
      Bookmark(
        relativePath: 'long.md',
        fraction: 0.4,
        title: '第一章',
        excerpt: '书签附近的一小段正文摘录',
        createdAt: DateTime(2026, 10, 1, 9),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: BookmarksPage(
          sources: [BookmarkSource(name: 'notes', root: repo)],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('书签（1）'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('书签附近的一小段正文摘录'), findsOneWidget);
    expect(find.textContaining('long.md · 40%'), findsOneWidget);

    await tester.tap(find.byTooltip('删除书签'));
    await tester.pumpAndSettle();
    expect(find.text('还没有书签'), findsOneWidget);
    expect(RepoMeta.readBookmarks(repo.path), isEmpty);
  });
}
