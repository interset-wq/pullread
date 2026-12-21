import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import 'book.dart';
import 'book_index.dart';
import 'book_outline.dart';
import 'user_books.dart';

/// One entry on the bookshelf: either a user book or a detected candidate.
class ShelfEntry {
  const ShelfEntry({required this.repoRoot, this.userBook, this.detected});

  final String repoRoot;
  final UserBook? userBook;
  final BookRoot? detected;

  bool get isUser => userBook != null;
  String get title => userBook?.title ?? detected?.title ?? '';
  String get rootPath => BookOutlineReader.normalizeRoot(
    userBook?.rootPath ?? detected?.path ?? '',
  );
  int get chapterCount =>
      userBook?.chapters.length ?? detected?.chapterCount ?? 0;
  BookOutlineSource get source =>
      userBook != null ? BookOutlineSource.user : detected!.source;
  BookFormat? get format => detected?.format;
  String get author => detected?.author ?? '';
  String get description => detected?.description ?? '';
  String? get coverPath => detected?.coverPath;
}

/// Merges user books with detected candidates without duplicates and adds
/// detected books to the shelf.
class BookShelf {
  static List<ShelfEntry> entriesFor(String repoRoot) {
    final userBooks = UserBookStore.read(repoRoot);
    final candidates = BookIndex.read(repoRoot);
    final candidateByRoot = <String, BookRoot>{
      for (final candidate in candidates)
        BookOutlineReader.normalizeRoot(candidate.path): candidate,
    };
    final userRoots = <String>{};
    final out = <ShelfEntry>[];
    for (final book in userBooks) {
      final root = BookOutlineReader.normalizeRoot(book.rootPath);
      userRoots.add(root);
      out.add(
        ShelfEntry(
          repoRoot: repoRoot,
          userBook: book,
          detected: candidateByRoot[root],
        ),
      );
    }
    for (final candidate in candidates) {
      final root = BookOutlineReader.normalizeRoot(candidate.path);
      if (userRoots.contains(root)) continue;
      out.add(ShelfEntry(repoRoot: repoRoot, detected: candidate));
    }
    return out;
  }

  /// Adds a detected candidate as a user book; returns the existing user book
  /// when the same root is already on the shelf.
  static UserBook? addDetected(
    String repoRoot,
    BookRoot candidate, {
    List<NoteFile>? files,
  }) {
    final root = BookOutlineReader.normalizeRoot(candidate.path);
    for (final book in UserBookStore.read(repoRoot)) {
      if (BookOutlineReader.normalizeRoot(book.rootPath) == root) return book;
    }
    var effective = files;
    if (effective == null) {
      effective = NoteIndexCache.read(repoRoot);
      if (effective == null) {
        try {
          effective = NoteScanner().scan(repoRoot);
        } on Object {
          effective = const <NoteFile>[];
        }
      }
    }
    final outline = BookOutlineReader.read(repoRoot, root, effective);
    if (outline == null || outline.chapters.isEmpty) return null;
    return addOutline(repoRoot, outline);
  }

  /// Materializes [outline] into a user book and saves it, reusing an existing
  /// user book on the same root path to avoid duplicates.
  static UserBook? addOutline(String repoRoot, BookOutline outline) {
    final root = BookOutlineReader.normalizeRoot(outline.rootPath);
    final books = [...UserBookStore.read(repoRoot)];
    for (final book in books) {
      if (BookOutlineReader.normalizeRoot(book.rootPath) == root) return book;
    }
    final ids = {for (final book in books) book.id};
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    var suffix = 1;
    while (ids.contains(id)) {
      id = '${DateTime.now().microsecondsSinceEpoch}-${suffix++}';
    }
    final book = UserBook(
      id: id,
      title: outline.title,
      rootPath: root,
      chapters: [
        for (final chapter in outline.chapters)
          UserChapter(
            path: chapter.path,
            title: chapter.title,
            depth: chapter.depth,
          ),
      ],
    );
    books.add(book);
    return UserBookStore.save(repoRoot, books) ? book : null;
  }
}
