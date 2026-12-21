import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_shelf.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/git/repo_meta.dart';

void main() {
  late Directory parent;
  late Directory repo;

  setUp(() {
    parent = Directory.systemTemp.createTempSync('pullread-shelf-meta-');
    repo = Directory('${parent.path}${Platform.pathSeparator}notes')
      ..createSync();
  });

  tearDown(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  void write(String relative, String content) {
    final file = File(
      '${repo.path}${Platform.pathSeparator}'
      '${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  test('shelf metadata persists status, pin, progress and format', () {
    RepoMeta.saveBookProgress(
      repo.path,
      'books/a',
      'books/a/ch1.md',
      fraction: 0.4,
    );
    var meta = RepoMeta.readBookShelfMeta(repo.path, 'books/a');
    expect(meta.status, BookReadingStatus.reading);
    expect(meta.lastOpenedAt, isNotNull);
    expect(meta.progress, closeTo(0.4, 0.001));

    expect(RepoMeta.toggleBookPinned(repo.path, 'books/a'), isTrue);
    RepoMeta.setBookStatus(repo.path, 'books/a', BookReadingStatus.finished);
    meta = RepoMeta.readBookShelfMeta(repo.path, 'books\\a\\');
    expect(meta.status, BookReadingStatus.finished);
    expect(meta.pinned, isTrue);
    expect(meta.progress, 1.0);

    RepoMeta.updateBookShelfMeta(
      repo.path,
      'books/a',
      (current) => current.copyWith(format: 'docsify'),
    );
    meta = RepoMeta.readBookShelfMeta(repo.path, 'books/a');
    expect(meta.format, 'docsify');

    RepoMeta.setBookStatus(repo.path, 'books/a', BookReadingStatus.unread);
    meta = RepoMeta.readBookShelfMeta(repo.path, 'books/a');
    expect(meta.status, BookReadingStatus.unread);
    expect(meta.progress, 0.0);

    final metaFile = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}notes.json',
    );
    final raw = metaFile.readAsStringSync();
    expect(raw, contains('"bookShelf"'));
    expect(raw, contains('"status":"unread"'));
  });

  test('shelfBooks derives progress and last chapter from meta state', () {
    write('one.md', '# One\n');
    write('two.md', '# Two\n');
    UserBookStore.save(repo.path, [
      UserBook(
        id: 'book-1',
        title: 'Notes Book',
        chapters: const [
          UserChapter(path: 'one.md', title: 'One'),
          UserChapter(path: 'two.md', title: 'Two'),
        ],
      ),
    ]);
    RepoMeta.saveProgressInfo(repo.path, 'one.md', 1.0, null);
    RepoMeta.saveProgressInfo(repo.path, 'two.md', 0.5, null);
    RepoMeta.saveBookProgress(repo.path, '', 'two.md', fraction: 0.75);
    RepoMeta.updateBookShelfMeta(
      repo.path,
      '',
      (current) => current.copyWith(format: 'docsify'),
    );

    final items = BookShelf.shelfBooks(repo.path);
    expect(items, hasLength(1));
    final shelfBook = items.single;
    expect(shelfBook.isUser, isTrue);
    expect(shelfBook.title, 'Notes Book');
    expect(shelfBook.status, BookReadingStatus.reading);
    expect(shelfBook.progress, closeTo(0.75, 0.001));
    expect(shelfBook.lastReadChapterPath, 'two.md');
    expect(shelfBook.lastReadChapterTitle, 'Two');
    expect(shelfBook.format, BookFormat.docsify);
    expect(shelfBook.chapterFractions['one.md'], 1.0);
    expect(shelfBook.chapterFractions['two.md'], 0.5);
  });

  test('addOutline records added time and detected format', () {
    final book = BookShelf.addOutline(
      repo.path,
      const BookOutline(
        rootPath: '',
        title: 'Added Book',
        chapters: [BookChapter(title: 'One', path: 'one.md')],
        source: BookOutlineSource.user,
        format: BookFormat.docsify,
      ),
    );
    expect(book, isNotNull);
    final meta = RepoMeta.readBookShelfMeta(repo.path, '');
    expect(meta.addedAt, isNotNull);
    expect(meta.format, 'docsify');
    final item = BookShelf.shelfBooks(repo.path).single;
    expect(item.format, BookFormat.docsify);
    expect(item.addedAt, isNotNull);
    expect(item.status, BookReadingStatus.unread);
  });

  test('finished and unread transitions drive effective status', () {
    write('one.md', '# One\n');
    UserBookStore.save(repo.path, [
      UserBook(
        id: 'book-1',
        title: 'Status Book',
        chapters: const [UserChapter(path: 'one.md', title: 'One')],
      ),
    ]);
    RepoMeta.saveProgressInfo(repo.path, 'one.md', 0.6, null);
    expect(
      BookShelf.shelfBooks(repo.path).single.status,
      BookReadingStatus.reading,
    );

    RepoMeta.setBookStatus(repo.path, '', BookReadingStatus.finished);
    final finished = BookShelf.shelfBooks(repo.path).single;
    expect(finished.status, BookReadingStatus.finished);
    expect(finished.progress, 1.0);

    RepoMeta.setBookStatus(repo.path, '', BookReadingStatus.unread);
    final unread = BookShelf.shelfBooks(repo.path).single;
    expect(unread.status, BookReadingStatus.unread);
    expect(unread.progress, 0.0);
  });
}
