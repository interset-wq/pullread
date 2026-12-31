import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/reading_queue_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repoA;
  late Directory repoB;

  setUp(() {
    root = Directory.systemTemp.createTempSync('reading-queue-ui-');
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

  testWidgets('groups queue entries by source and removes them', (
    tester,
  ) async {
    RepoMeta.toggleReadingQueue(repoA.path, 'a.md', title: '稍后读 A');
    RepoMeta.toggleReadingQueue(repoA.path, 'missing.md', title: '缺失文件');
    RepoMeta.toggleReadingQueue(repoB.path, 'b.md', title: '稍后读 B');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: ReadingQueuePage(
          sources: [
            ReadingQueueSource(name: 'notes-a', root: repoA),
            ReadingQueueSource(name: 'notes-b', root: repoB),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('阅读队列（3）'), findsOneWidget);
    expect(find.text('notes-a'), findsOneWidget);
    expect(find.text('notes-b'), findsOneWidget);
    expect(find.text('稍后读 A'), findsOneWidget);
    expect(find.text('缺失文件'), findsOneWidget);
    expect(find.text('稍后读 B'), findsOneWidget);

    await tester.tap(find.text('缺失文件'));
    await tester.pumpAndSettle();
    expect(find.text('文件已不存在，可从队列移除'), findsOneWidget);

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

    await removeRow('稍后读 A');
    expect(find.text('阅读队列（2）'), findsOneWidget);
    expect(find.text('稍后读 A'), findsNothing);
    expect(RepoMeta.readReadingQueue(repoA.path).map((e) => e.relativePath), [
      'missing.md',
    ]);

    await removeRow('缺失文件');
    await removeRow('稍后读 B');
    expect(find.text('阅读队列为空'), findsOneWidget);
    expect(RepoMeta.readReadingQueue(repoA.path), isEmpty);
    expect(RepoMeta.readReadingQueue(repoB.path), isEmpty);
  });
}
