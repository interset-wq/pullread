import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_site.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/reader/web_reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory parent;
  late Directory repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    parent = await Directory.systemTemp.createTemp('pullread-book-chrome-');
    repo = Directory(p.join(parent.path, 'book'))..createSync();
    File(p.join(repo.path, 'README.md'))
        .writeAsStringSync('# Home\n\n## Intro\n');
    File(p.join(repo.path, 'ch1.md'))
        .writeAsStringSync('# One\n\n## Section\n');
  });

  tearDown(() async {
    if (parent.existsSync()) await parent.delete(recursive: true);
  });

  testWidgets('book chrome keeps header concise and exposes page TOC in menu', (
    tester,
  ) async {
    final site = BookSite.fromOutline(
      outline: const BookOutline(
        rootPath: '',
        title: 'Deep Book',
        chapters: [BookChapter(title: 'Chapter One', path: 'ch1.md')],
        source: BookOutlineSource.summary,
      ),
      homePath: 'README.md',
    );
    final file = File(p.join(repo.path, site.initialPath));
    final note = NoteFile(
      relativePath: site.initialPath,
      absolutePath: file.path,
      modified: file.statSync().modified,
      sizeBytes: file.lengthSync(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: WebReaderPage(repoRoot: repo.path, note: note, book: site),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Book contents'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);
    expect(find.byIcon(Icons.manage_search), findsNothing);
    expect(find.byIcon(Icons.format_size), findsNothing);
    expect(find.byIcon(Icons.toc), findsNothing);

    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Page contents'), findsOneWidget);
    expect(find.text('Read aloud'), findsOneWidget);
    expect(find.text('Reading appearance'), findsOneWidget);
    final values = [
      for (final item in tester.widgetList<PopupMenuItem<String>>(
        find.byType(PopupMenuItem<String>),
      ))
        item.value,
    ];
    expect(values, isNot(contains('bookToc')));
    expect(values, isNot(contains('font')));
    expect(values, isNot(contains('typography')));
    expect(values, isNot(contains('close')));

    // Dispose the page and let the loopback server start/close settle.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });
}
