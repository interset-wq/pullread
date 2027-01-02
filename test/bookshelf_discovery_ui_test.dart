import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book_index.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/books/books_home_page.dart';

void main() {
  late Directory parent;
  late Directory repo;

  setUp(() {
    parent = Directory.systemTemp.createTempSync('pullread-bookshelf-ui-');
    repo = Directory('${parent.path}${Platform.pathSeparator}repo')
      ..createSync();

    void write(String relative, String content) {
      final file = File(
        '${repo.path}${Platform.pathSeparator}'
        '${relative.replaceAll('/', Platform.pathSeparator)}',
      );
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    write('index.html', r'''
<script>window.$docsify = { name: 'Shelf Book', loadSidebar: true };</script>
''');
    write('_sidebar.md', '- [One](one.md)\n- [Two](two.md)\n');
    write('one.md', '# One\n');
    write('two.md', '# Two\n');
    BookIndex.refreshFromFiles(repo.path, NoteScanner().scan(repo.path));
  });

  tearDown(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  testWidgets('bookshelf lists detected books and adds them in one tap', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: BooksHomePage(sources: [repo])));
    await tester.pump();

    expect(find.text('Detected in repositories'), findsOneWidget);
    expect(find.text('Shelf Book'), findsWidgets);
    expect(find.textContaining('Docsify'), findsOneWidget);
    expect(find.text('Add to shelf'), findsOneWidget);

    await tester.tap(find.text('Add to shelf'));
    await tester.pumpAndSettle();

    final books = UserBookStore.read(repo.path);
    expect(books, hasLength(1));
    expect(books.single.title, 'Shelf Book');
    expect(books.single.chapters, hasLength(2));
    expect(find.text('Shelf Book'), findsWidgets);
    expect(find.text('Add to shelf'), findsNothing);
    expect(find.text('Detected in repositories'), findsNothing);
  });

  testWidgets('AI index action hands the selected source to Lumi', (
    tester,
  ) async {
    Directory? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: BooksHomePage(
          sources: [repo],
          onEbookIndexWithLumi: (source) async => chosen = source,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('books-ai-ebook')));
    await tester.pumpAndSettle();
    expect(chosen?.path, repo.path);
  });

  testWidgets('detected book cards avoid overflow on narrow screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: BooksHomePage(sources: [repo])));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Add to shelf'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });
}
