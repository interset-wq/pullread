import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book_index.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/books/book_cover.dart';
import 'package:pullread/src/ui/books/book_detail_sheet.dart';
import 'package:pullread/src/ui/books/books_home_page.dart';
import 'package:pullread/src/ui/books/bookshelf_widgets.dart';

void main() {
  late Directory parent;
  late Directory alphaRepo;
  late Directory betaRepo;
  late Directory gammaRepo;

  void write(Directory repo, String relative, String content) {
    final file = File(
      '${repo.path}${Platform.pathSeparator}'
      '${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  void seed() {
    parent = Directory.systemTemp.createTempSync('pullread-shelf-ui-');
    alphaRepo = Directory('${parent.path}${Platform.pathSeparator}alpha_repo')
      ..createSync();
    betaRepo = Directory('${parent.path}${Platform.pathSeparator}beta_repo')
      ..createSync();
    gammaRepo = Directory('${parent.path}${Platform.pathSeparator}gamma_repo')
      ..createSync();

    for (final repo in [alphaRepo, betaRepo]) {
      write(repo, 'one.md', '# One\n');
      write(repo, 'two.md', '# Two\n');
    }
    UserBookStore.save(alphaRepo.path, [
      UserBook(
        id: 'alpha',
        title: 'Alpha',
        chapters: const [
          UserChapter(path: 'one.md', title: 'One'),
          UserChapter(path: 'two.md', title: 'Two'),
        ],
      ),
    ]);
    RepoMeta.saveProgressInfo(alphaRepo.path, 'one.md', 1.0, null);
    RepoMeta.saveProgressInfo(alphaRepo.path, 'two.md', 1.0, null);
    RepoMeta.saveBookProgress(alphaRepo.path, '', 'two.md', fraction: 1.0);
    RepoMeta.setBookStatus(alphaRepo.path, '', BookReadingStatus.finished);
    RepoMeta.updateBookShelfMeta(
      alphaRepo.path,
      '',
      (meta) => meta.copyWith(
        format: 'docsify',
        addedAt: DateTime(2026, 1, 1),
        lastOpenedAt: DateTime(2026, 1, 1),
      ),
    );

    UserBookStore.save(betaRepo.path, [
      UserBook(
        id: 'beta',
        title: 'Beta',
        chapters: const [
          UserChapter(path: 'one.md', title: 'One'),
          UserChapter(path: 'two.md', title: 'Two'),
        ],
      ),
    ]);
    RepoMeta.saveProgressInfo(betaRepo.path, 'one.md', 1.0, null);
    RepoMeta.saveProgressInfo(betaRepo.path, 'two.md', 0.5, null);
    RepoMeta.saveBookProgress(betaRepo.path, '', 'two.md', fraction: 0.75);
    RepoMeta.updateBookShelfMeta(
      betaRepo.path,
      '',
      (meta) => meta.copyWith(
        format: 'mdbook',
        addedAt: DateTime(2026, 1, 2),
        lastOpenedAt: DateTime(2026, 6, 1),
      ),
    );

    write(gammaRepo, 'index.html', r'''
<script>window.$docsify = { name: 'Gamma Detected', loadSidebar: true };</script>
''');
    write(gammaRepo, '_sidebar.md', '- [One](one.md)\n- [Two](two.md)\n');
    write(gammaRepo, 'one.md', '# One\n');
    write(gammaRepo, 'two.md', '# Two\n');
    BookIndex.refreshFromFiles(
      gammaRepo.path,
      NoteScanner().scan(gammaRepo.path),
    );
  }

  tearDown(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  List<String> cardTitles(WidgetTester tester) => tester
      .widgetList<ShelfBookGridCard>(find.byType(ShelfBookGridCard))
      .map((card) => card.book.title)
      .toList();

  Finder cardFor(String title) => find.byWidgetPredicate(
    (widget) => widget is ShelfBookGridCard && widget.book.title == title,
  );

  Future<void> pumpShelf(
    WidgetTester tester, {
    Future<void> Function(Directory repo)? onOpenRepository,
    Future<void> Function(String repoRoot, String rootPath, String chapterPath)?
    onOpenChapter,
    List<Directory>? sources,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: BooksHomePage(
          sources: sources ?? [alphaRepo, betaRepo, gammaRepo],
          onOpenRepository: onOpenRepository,
          onOpenChapter: onOpenChapter,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shelf shows continue hero, recent row, grid and discovery', (
    tester,
  ) async {
    seed();
    await pumpShelf(tester);

    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.textContaining('Last read: Two'), findsWidgets);
    expect(find.text('75% read'), findsWidgets);
    expect(find.text('Recently read'), findsOneWidget);
    expect(find.text('On shelf (2)'), findsOneWidget);
    expect(cardTitles(tester), ['Beta', 'Alpha']);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(find.text('Detected in repositories'), findsOneWidget);
    expect(find.text('Gamma Detected'), findsWidgets);
    expect(find.text('Add to shelf'), findsOneWidget);
  });

  testWidgets('hero and recent cards resume exact saved chapters', (
    tester,
  ) async {
    seed();
    await tester.runAsync(() async {
      await NoteIndexCache.write(
        betaRepo.path,
        NoteScanner().scan(betaRepo.path),
      );
      await NoteIndexCache.write(
        alphaRepo.path,
        NoteScanner().scan(alphaRepo.path),
      );
    });
    final opened = <(String, String, String)>[];
    await pumpShelf(
      tester,
      onOpenChapter: (repoRoot, rootPath, chapterPath) async {
        opened.add((repoRoot, rootPath, chapterPath));
      },
    );

    await tester.tap(find.byType(ShelfHeroCard));
    await tester.pumpAndSettle();
    expect(opened.single.$1, betaRepo.path);
    expect(opened.single.$2, '');
    expect(opened.single.$3, 'two.md');
    expect(RepoMeta.readBookProgress(betaRepo.path, ''), 'two.md');

    await tester.tap(find.byType(ShelfRecentCard));
    await tester.pumpAndSettle();
    expect(opened.last.$1, alphaRepo.path);
    expect(opened.last.$3, 'two.md');
  });

  testWidgets('search, status/format/repo filters and clear filters work', (
    tester,
  ) async {
    seed();
    await pumpShelf(tester);

    await tester.enterText(find.byType(TextField), 'Beta');
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Beta']);
    expect(find.text('Detected in repositories'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Beta', 'Alpha']);

    await tester.tap(find.text('Status: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Finished'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Alpha']);
    expect(find.text('Status: Finished'), findsOneWidget);

    await tester.tap(find.text('Status: Finished'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Unread'));
    await tester.pumpAndSettle();
    expect(find.text('No books match your filters'), findsOneWidget);
    expect(find.byType(ShelfBookGridCard), findsNothing);

    await tester.tap(find.byTooltip('Clear filters'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Beta', 'Alpha']);

    await tester.ensureVisible(find.text('Format: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Format: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Docsify'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Alpha']);

    await tester.tap(find.byTooltip('Clear filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Repository: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repository: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'beta_repo'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Beta']);
  });

  testWidgets('sorting and long-press pinning reorder the shelf', (
    tester,
  ) async {
    seed();
    await pumpShelf(tester);
    expect(cardTitles(tester), ['Beta', 'Alpha']);

    Finder menuItem(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    );
    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Title'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Alpha', 'Beta']);

    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Recently read'));
    await tester.pumpAndSettle();
    expect(cardTitles(tester), ['Beta', 'Alpha']);

    await tester.longPress(cardFor('Alpha'));
    await tester.pumpAndSettle();
    expect(RepoMeta.readBookShelfMeta(alphaRepo.path, '').pinned, isTrue);
    expect(cardTitles(tester), ['Alpha', 'Beta']);

    await tester.longPress(cardFor('Alpha'));
    await tester.pumpAndSettle();
    expect(RepoMeta.readBookShelfMeta(alphaRepo.path, '').pinned, isFalse);
    expect(cardTitles(tester), ['Beta', 'Alpha']);
  });

  testWidgets('book detail updates status, pin and opens source repository', (
    tester,
  ) async {
    seed();
    Directory? opened;
    await pumpShelf(tester, onOpenRepository: (repo) async => opened = repo);

    await tester.tap(cardFor('Beta'));
    await tester.pumpAndSettle();
    expect(find.byType(BookDetailSheet), findsOneWidget);
    expect(find.text('Book details'), findsOneWidget);
    expect(find.text('Chapters'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);

    await tester.tap(find.text('Mark as finished'));
    await tester.pumpAndSettle();
    expect(
      RepoMeta.readBookShelfMeta(betaRepo.path, '').status,
      BookReadingStatus.finished,
    );

    await tester.tap(find.text('Mark as unread'));
    await tester.pumpAndSettle();
    expect(
      RepoMeta.readBookShelfMeta(betaRepo.path, '').status,
      BookReadingStatus.unread,
    );

    await tester.tap(find.text('Mark as reading'));
    await tester.pumpAndSettle();
    expect(
      RepoMeta.readBookShelfMeta(betaRepo.path, '').status,
      BookReadingStatus.reading,
    );

    await tester.tap(find.byTooltip('Pin to top'));
    await tester.pumpAndSettle();
    expect(RepoMeta.readBookShelfMeta(betaRepo.path, '').pinned, isTrue);

    final sheetScroll = find.descendant(
      of: find.byType(BookDetailSheet),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Export as EPUB'),
      180,
      scrollable: sheetScroll,
    );
    expect(find.text('Export as EPUB'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Export as PDF'),
      120,
      scrollable: sheetScroll,
    );
    expect(find.text('Export as PDF'), findsOneWidget);

    await tester.ensureVisible(find.text('Open repository'));
    await tester.tap(find.text('Open repository'));
    await tester.pumpAndSettle();
    expect(opened?.path, betaRepo.path);
    expect(find.byType(BookDetailSheet), findsNothing);
  });

  testWidgets('book detail can remove a book from the shelf', (tester) async {
    seed();
    await pumpShelf(tester);

    await tester.tap(cardFor('Alpha'));
    await tester.pumpAndSettle();
    final sheetScroll = find.descendant(
      of: find.byType(BookDetailSheet),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Remove from shelf'),
      220,
      scrollable: sheetScroll,
    );
    await tester.tap(find.text('Remove from shelf'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from bookshelf'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(UserBookStore.read(alphaRepo.path), isEmpty);
    expect(find.byType(BookDetailSheet), findsNothing);
    expect(cardTitles(tester), ['Beta']);
  });

  testWidgets('grid adapts columns to phone and tablet widths', (tester) async {
    seed();
    await pumpShelf(tester);
    int columns() {
      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      return delegate.crossAxisCount;
    }

    expect(columns(), 3);
    tester.view.physicalSize = const Size(320, 800);
    await tester.pumpAndSettle();
    expect(columns(), 3);
    tester.view.physicalSize = const Size(820, 900);
    await tester.pumpAndSettle();
    expect(columns(), 4);
  });

  testWidgets('shelf covers use detected-book 3:4 style', (tester) async {
    seed();
    await pumpShelf(tester);

    expect(find.byType(ShelfBookGridSliver), findsOneWidget);
    BookCover coverIn(Finder ancestor) => tester.widget<BookCover>(
      find.descendant(of: ancestor, matching: find.byType(BookCover)),
    );
    final gridCover = coverIn(cardFor('Beta'));
    expect(gridCover.borderRadius, 8);
    expect(gridCover.showShadow, isFalse);
    final gridCoverSize = tester.getSize(
      find.descendant(of: cardFor('Beta'), matching: find.byType(BookCover)),
    );
    expect(gridCoverSize.width / gridCoverSize.height, closeTo(0.75, 0.01));

    final heroCover = coverIn(find.byType(ShelfHeroCard));
    expect(heroCover.width! / heroCover.height!, closeTo(0.75, 0.001));
    expect(heroCover.borderRadius, 8);
    expect(heroCover.showShadow, isFalse);

    final recentCover = coverIn(find.byType(ShelfRecentCard));
    expect(recentCover.width! / recentCover.height!, closeTo(0.75, 0.001));
    expect(recentCover.borderRadius, 8);
    expect(recentCover.showShadow, isFalse);
  });

  testWidgets('shelf controls render localized Chinese labels', (tester) async {
    seed();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: BooksHomePage(sources: [betaRepo]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('继续阅读'), findsWidgets);
    expect(find.textContaining('状态：全部'), findsOneWidget);
    expect(find.textContaining('已读 75%'), findsWidgets);
  });
}
