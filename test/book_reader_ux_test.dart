import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/annotations/annotation.dart';
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/book_reader_sheets.dart';
import 'package:pullread/src/ui/reader/reader_appearance_sheet.dart';
import 'package:pullread/src/ui/reader/reader_book_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory parent;
  late Directory repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    parent = await Directory.systemTemp.createTemp('pullread-book-ux-');
    repo = Directory(p.join(parent.path, 'notes'))..createSync();
  });

  tearDown(() async {
    if (parent.existsSync()) await parent.delete(recursive: true);
  });

  Annotation annotation({
    required String id,
    required String path,
    required String quote,
    String note = '',
    DateTime? createdAt,
  }) {
    final stamp = createdAt ?? DateTime(2026, 12, 20, 10);
    return Annotation(
      id: id,
      relativePath: path,
      quote: quote,
      blockPath: const [1, 0],
      startOffset: 0,
      endOffset: quote.length,
      endBlockPath: const [1, 0],
      endBlockOffset: quote.length,
      fraction: 0.25,
      note: note,
      color: AnnotationColor.yellow,
      createdAt: stamp,
      updatedAt: stamp,
    );
  }

  testWidgets(
    'book header shows title, chapter position and overall progress',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ReaderBookHeader(
              bookTitle: 'Deep Book',
              chapterTitle: 'Chapter Two',
              currentIndex: 2,
              pageCount: 4,
              overallProgress: 0.625,
            ),
          ),
        ),
      );
      expect(find.text('Deep Book'), findsOneWidget);
      expect(find.textContaining('Chapter Two'), findsOneWidget);
      expect(find.textContaining('3/4'), findsOneWidget);
      expect(find.textContaining('63%'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: const Scaffold(
            body: ReaderBookHeader(
              bookTitle: '深入理解',
              chapterTitle: '第二章',
              currentIndex: 1,
              pageCount: 3,
              overallProgress: 0.5,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('深入理解'), findsOneWidget);
      expect(find.textContaining('第二章'), findsOneWidget);
      expect(find.textContaining('2/3'), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
    },
  );

  testWidgets(
    'appearance sheet updates theme, typography and calls callbacks',
    (tester) async {
      final prefs = await AppPrefs.load();
      var changed = 0;
      var openedTypography = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReaderAppearanceSheet(
                  context,
                  onChanged: () => changed++,
                  onOpenTypography: () => openedTypography++,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Reading appearance'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('Line height'), findsOneWidget);
      expect(find.text('Page margin'), findsOneWidget);

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(prefs.mode, ThemeMode.light);
      expect(changed, greaterThan(0));

      final before = prefs.lineHeight;
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));
      await tester.drag(sliders.at(1), const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(prefs.lineHeight, isNot(before));

      await tester.tap(find.text('Typography & layout'));
      await tester.pumpAndSettle();
      expect(openedTypography, 1);
      expect(find.text('Reading appearance'), findsNothing);
    },
  );

  testWidgets('book bookmarks sheet is scoped to the book and jumps', (
    tester,
  ) async {
    RepoMeta.addBookmark(
      repo.path,
      Bookmark(
        relativePath: 'ch1.md',
        fraction: 0.2,
        title: 'Bookmark A',
        excerpt: 'First excerpt',
        createdAt: DateTime(2026, 12, 20, 9),
      ),
    );
    RepoMeta.addBookmark(
      repo.path,
      Bookmark(
        relativePath: 'ch2.md',
        fraction: 0.7,
        title: 'Bookmark B',
        createdAt: DateTime(2026, 12, 20, 10),
      ),
    );
    RepoMeta.addBookmark(
      repo.path,
      Bookmark(
        relativePath: 'other.md',
        fraction: 0.5,
        title: 'Outside Bookmark',
        createdAt: DateTime(2026, 12, 20, 11),
      ),
    );
    Bookmark? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showBookBookmarksSheet(
                context,
                repoRoot: repo.path,
                chapterPaths: const {'ch1.md', 'ch2.md'},
                chapterTitles: const {
                  'ch1.md': 'Chapter One',
                  'ch2.md': 'Chapter Two',
                },
                onGo: (bookmark) => picked = bookmark,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Bookmarks · 2'), findsOneWidget);
    expect(find.text('Bookmark A'), findsOneWidget);
    expect(find.text('Bookmark B'), findsOneWidget);
    expect(find.text('Outside Bookmark'), findsNothing);
    expect(find.textContaining('Chapter Two'), findsOneWidget);

    await tester.tap(find.text('Bookmark B'));
    await tester.pumpAndSettle();
    expect(picked?.title, 'Bookmark B');
    expect(find.text('Bookmark B'), findsNothing);
  });

  testWidgets('book annotations sheet lists chapters, deletes and jumps', (
    tester,
  ) async {
    AnnotationStore.add(
      repo.path,
      annotation(
        id: 'a1',
        path: 'ch1.md',
        quote: 'Quote One',
        note: 'Note one',
      ),
    );
    AnnotationStore.add(
      repo.path,
      annotation(
        id: 'a2',
        path: 'ch2.md',
        quote: 'Quote Two',
        createdAt: DateTime(2026, 12, 20, 11),
      ),
    );
    AnnotationStore.add(
      repo.path,
      annotation(id: 'a3', path: 'other.md', quote: 'Outside Quote'),
    );
    Annotation? picked;
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showBookAnnotationsSheet(
                context,
                repoRoot: repo.path,
                chapterPaths: const {'ch1.md', 'ch2.md'},
                chapterTitles: const {
                  'ch1.md': 'Chapter One',
                  'ch2.md': 'Chapter Two',
                },
                onGo: (value) => picked = value,
                onChanged: () => changed++,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Annotations · 2'), findsOneWidget);
    expect(find.text('Quote One'), findsOneWidget);
    expect(find.text('Quote Two'), findsOneWidget);
    expect(find.text('Outside Quote'), findsNothing);
    expect(find.textContaining('Note one'), findsOneWidget);

    await tester.tap(find.text('Quote Two'));
    await tester.pumpAndSettle();
    expect(picked?.id, 'a2');

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete annotation').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete annotation'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(changed, greaterThan(0));
    expect(find.text('Annotations · 1'), findsOneWidget);
    expect(AnnotationStore.read(repo.path), hasLength(2));
  });
}
