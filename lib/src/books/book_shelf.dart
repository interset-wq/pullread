import '../git/repo_meta.dart';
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
  String get description => (userBook?.description.isNotEmpty ?? false)
      ? userBook!.description
      : (detected?.description ?? '');
  String? get coverPath => detected?.coverPath;
}

/// A shelf entry enriched with persisted metadata and reading progress for UI.
class ShelfBook {
  const ShelfBook({
    required this.sourceRoot,
    required this.entry,
    required this.meta,
    required this.status,
    required this.progress,
    required this.format,
    this.lastReadChapterPath,
    this.lastReadChapterTitle,
    this.chapterFractions = const {},
  });

  final String sourceRoot;
  final ShelfEntry entry;
  final BookShelfMeta meta;
  final BookReadingStatus status;
  final double progress;
  final BookFormat? format;
  final String? lastReadChapterPath;
  final String? lastReadChapterTitle;

  /// Per-chapter saved fractions (0..1) keyed by repository-relative path.
  final Map<String, double> chapterFractions;

  bool get isUser => entry.isUser;
  String get repoRoot => entry.repoRoot;
  String get rootPath => entry.rootPath;
  String get id => '$repoRoot::$rootPath';
  String get title => entry.title;

  String get repoName {
    final normalized = sourceRoot.replaceAll(RegExp(r'[\\/]+$'), '');
    final parts = normalized.split(RegExp(r'[\\/]'));
    return parts.isEmpty ? normalized : parts.last;
  }

  String get author => entry.author;
  String get description => entry.description;
  String? get coverPath => entry.coverPath;
  int get chapterCount => entry.chapterCount;
  bool get pinned => meta.pinned;
  DateTime? get lastOpenedAt => meta.lastOpenedAt;
  DateTime? get addedAt => meta.addedAt;

  static BookFormat? formatFromName(String? name) {
    if (name == null || name.isEmpty) return null;
    for (final value in BookFormat.values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Merges user books with detected candidates without duplicates and adds
/// detected books to the shelf.
class BookShelf {
  /// Collects shelf entries for [repoRoot], enriched with metadata and
  /// progress from `.meta`. User books are the shelf items; detected
  /// candidates not yet added remain discoverable entries.
  static List<ShelfBook> shelfBooks(String repoRoot) {
    final entries = entriesFor(repoRoot);
    final metaMap = RepoMeta.readAllBookShelfMeta(repoRoot);
    final fileProgress = RepoMeta.readAllProgress(repoRoot);
    final lastReadMap = RepoMeta.readAllBookProgress(repoRoot);
    return [
      for (final entry in entries)
        _decorate(
          repoRoot,
          entry,
          metaMap,
          fileProgress,
          lastReadMap[entry.rootPath],
        ),
    ];
  }

  static ShelfBook _decorate(
    String repoRoot,
    ShelfEntry entry,
    Map<String, BookShelfMeta> metaMap,
    Map<String, double> fileProgress,
    String? lastRead,
  ) {
    final root = entry.rootPath;
    final meta = metaMap[root] ?? const BookShelfMeta();
    final userChapters = entry.userBook?.chapters;
    String? lastReadTitle;
    if (lastRead != null && userChapters != null) {
      for (final chapter in userChapters) {
        if (chapter.path == lastRead) {
          lastReadTitle = chapter.title;
          break;
        }
      }
    }
    lastReadTitle ??= lastRead?.split('/').last;

    final fractions = <String, double>{};
    var derivedProgress = 0.0;
    if (userChapters != null && userChapters.isNotEmpty) {
      var sum = 0.0;
      var sawProgress = false;
      for (final chapter in userChapters) {
        final fraction = fileProgress[chapter.path];
        if (fraction == null) continue;
        sawProgress = true;
        final clamped = fraction.clamp(0.0, 1.0).toDouble();
        fractions[chapter.path] = clamped;
        sum += clamped;
      }
      if (sawProgress) {
        derivedProgress = sum / userChapters.length;
      } else if (lastRead != null) {
        final index = userChapters.indexWhere((c) => c.path == lastRead);
        if (index > 0) derivedProgress = index / userChapters.length;
      }
    } else if (lastRead != null && entry.chapterCount > 1) {
      derivedProgress = meta.progress ?? 0.0;
    }

    final hasProgress =
        lastRead != null ||
        fractions.values.any((value) => value > 0) ||
        (meta.progress ?? 0) > 0;
    final status = meta.effectiveStatus(hasProgress: hasProgress);
    var progress = derivedProgress > 0 ? derivedProgress : (meta.progress ?? 0);
    if (meta.status == BookReadingStatus.unread) {
      progress = 0;
    }
    if (status == BookReadingStatus.finished) progress = 1.0;
    progress = progress.clamp(0.0, 1.0).toDouble();
    final format =
        entry.format ??
        ShelfBook.formatFromName(meta.format) ??
        (entry.isUser ? BookFormat.inferred : null);
    return ShelfBook(
      sourceRoot: repoRoot,
      entry: entry,
      meta: meta,
      status: status,
      progress: progress,
      format: format,
      lastReadChapterPath: lastRead,
      lastReadChapterTitle: lastReadTitle,
      chapterFractions: Map.unmodifiable(fractions),
    );
  }

  /// Marks [outline] as newly added in persisted shelf metadata.
  static void _recordAdded(
    String repoRoot,
    String rootPath,
    BookOutline outline,
  ) {
    RepoMeta.updateBookShelfMeta(repoRoot, rootPath, (current) {
      return current.copyWith(
        addedAt: current.addedAt ?? DateTime.now(),
        format: outline.format?.name ?? current.format,
      );
    });
  }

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
      description: outline.description,
      chapters: [
        for (final chapter in outline.chapters)
          UserChapter(
            path: chapter.path,
            title: chapter.title,
            depth: chapter.depth,
            content: chapter.content,
          ),
      ],
    );
    books.add(book);
    if (!UserBookStore.save(repoRoot, books)) return null;
    _recordAdded(repoRoot, root, outline);
    return book;
  }
}
