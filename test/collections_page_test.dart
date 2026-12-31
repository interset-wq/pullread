import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/collections_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repoA;
  late Directory repoB;

  setUp(() {
    root = Directory.systemTemp.createTempSync('collections-ui-');
    repoA = Directory(p.join(root.path, 'notes-a'))
      ..createSync(recursive: true);
    repoB = Directory(p.join(root.path, 'notes-b'))
      ..createSync(recursive: true);
    File(p.join(repoA.path, 'a.md')).writeAsStringSync('# 第一篇\n正文');
    File(p.join(repoB.path, 'b.md')).writeAsStringSync('# 第二篇\n正文');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  testWidgets('groups collections across sources and removes items', (
    tester,
  ) async {
    RepoMeta.addToCollection(repoA.path, '读书会', 'a.md', title: '合集 A');
    RepoMeta.addToCollection(repoA.path, '读书会', 'missing.md', title: '缺失文件');
    RepoMeta.addToCollection(repoB.path, '读书会', 'b.md', title: '合集 B');
    RepoMeta.addToCollection(repoA.path, '研究', 'a.md', title: '研究 A');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: CollectionsPage(
          sources: [
            CollectionSource(name: 'notes-a', root: repoA),
            CollectionSource(name: 'notes-b', root: repoB),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('合集（4）'), findsOneWidget);
    expect(find.text('读书会'), findsOneWidget);
    expect(find.text('研究'), findsOneWidget);
    expect(find.text('合集 A'), findsOneWidget);
    expect(find.text('缺失文件'), findsOneWidget);
    expect(find.text('合集 B'), findsOneWidget);
    expect(find.text('研究 A'), findsOneWidget);

    await tester.tap(find.text('缺失文件'));
    await tester.pumpAndSettle();
    expect(find.text('文件已不存在，可从合集移除'), findsOneWidget);

    Future<void> removeRow(String title) async {
      final row = find.ancestor(
        of: find.text(title),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byIcon(Icons.remove_circle_outline),
        ),
      );
      await tester.pump();
    }

    await removeRow('合集 A');
    expect(find.text('合集（3）'), findsOneWidget);
    expect(find.text('合集 A'), findsNothing);
    expect(
      RepoMeta.readCollections(repoA.path)['读书会']!.single.relativePath,
      'missing.md',
    );

    await removeRow('缺失文件');
    await removeRow('合集 B');
    expect(find.text('读书会'), findsNothing);
    expect(RepoMeta.readCollections(repoA.path).containsKey('读书会'), isFalse);
    expect(RepoMeta.readCollections(repoB.path), isEmpty);

    await removeRow('研究 A');
    expect(find.text('还没有合集'), findsOneWidget);
  });
}
