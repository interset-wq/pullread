import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/reader/book_reader_page.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-book-ui-');
    File('${temp.path}${Platform.pathSeparator}SUMMARY.md')
        .writeAsStringSync('# 测试书\n\n- [第一章](a.md)\n- [第二章](b.md)\n');
    File('${temp.path}${Platform.pathSeparator}a.md')
        .writeAsStringSync('# 第一章\n\n正文 A');
    File('${temp.path}${Platform.pathSeparator}b.md')
        .writeAsStringSync('# 第二章\n\n正文 B');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final files = NoteScanner().scan(temp.path);
    await tester.pumpWidget(
      MaterialApp(
        home: BookReaderPage(repoRoot: temp.path, files: files),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('展示书单并从上次章节继续', (tester) async {
    RepoMeta.saveBookProgress(temp.path, '', 'b.md');
    await pumpPage(tester);

    expect(find.text('测试书'), findsWidgets);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('第二章'), findsOneWidget);
    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.textContaining('Last read: 第二章'), findsOneWidget);
  });

  testWidgets('上次章节文件缺失时继续读下一个可用章节', (tester) async {
    RepoMeta.saveBookProgress(temp.path, '', 'a.md');
    File('${temp.path}${Platform.pathSeparator}a.md').deleteSync();
    await pumpPage(tester);

    expect(
      find.textContaining('Last chapter is missing, continue with 第二章'),
      findsOneWidget,
    );
    expect(find.text('Missing file'), findsOneWidget);
    expect(find.text('1 chapter file is missing'), findsOneWidget);
  });

  testWidgets('目录编号只显示在序号位，不重复拼进标题', (tester) async {
    RepoMeta.saveBookNumbering(temp.path, '', true);
    await pumpPage(tester);

    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('1  第一章'), findsNothing);
  });

  testWidgets('书根 README 在书单里作为首页且不占章节编号', (tester) async {
    File('${temp.path}${Platform.pathSeparator}README.md')
        .writeAsStringSync('# 总览\n');
    File('${temp.path}${Platform.pathSeparator}SUMMARY.md').writeAsStringSync(
      '# 测试书\n\n- [总览](README.md)\n- [第一章](a.md)\n- [第二章](b.md)\n',
    );
    RepoMeta.saveBookNumbering(temp.path, '', true);
    await pumpPage(tester);

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('detected book can be added to the shelf in one tap', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('Add to shelf'), findsOneWidget);

    await tester.tap(find.text('Add to shelf'));
    await tester.pumpAndSettle();

    final books = UserBookStore.read(temp.path);
    expect(books, hasLength(1));
    expect(books.single.title, '测试书');
    expect(books.single.chapters, hasLength(2));
    expect(find.textContaining('User list'), findsOneWidget);
    expect(find.text('Add to shelf'), findsNothing);
  });

  testWidgets('missing chapters banner can remove missing entries', (
    tester,
  ) async {
    File('${temp.path}${Platform.pathSeparator}a.md').deleteSync();
    await pumpPage(tester);

    expect(find.text('1 chapter file is missing'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Remove missing'), findsOneWidget);

    await tester.tap(find.text('Remove missing'));
    await tester.pumpAndSettle();

    final books = UserBookStore.read(temp.path);
    expect(books, hasLength(1));
    expect(books.single.chapters.map((c) => c.path), ['b.md']);
    expect(find.text('1 chapter file is missing'), findsNothing);
    expect(find.text('Missing file'), findsNothing);
    expect(find.text('第一章'), findsNothing);
    expect(find.text('第二章'), findsOneWidget);
  });
}
