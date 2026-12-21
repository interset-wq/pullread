import 'dart:convert';
import 'dart:io';

import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import 'book.dart';
import 'book_outline.dart';

/// Persisted index of detected book candidates for one repository or mirror.
///
/// Stored at `<parent>/.meta/book_index/<sourceName>.json`, outside the
/// repository content. Refreshing replaces the whole list, so deleted or
/// renamed books disappear without touching repository files.
class BookIndex {
  static const int version = 1;

  static String encode(List<BookRoot> books) => jsonEncode({
    'version': version,
    'books': [for (final book in books) book.toJson()],
  });

  /// Decodes an index, returning null for malformed or unsupported content.
  static List<BookRoot>? decode(String text) {
    if (text.trim().isEmpty) return null;
    try {
      final raw = jsonDecode(text);
      if (raw is! Map) return null;
      final rawBooks = raw['books'];
      if (rawBooks is! List) return null;
      final seen = <String>{};
      final out = <BookRoot>[];
      for (final item in rawBooks) {
        final book = BookRoot.fromJson(item);
        if (book == null) continue;
        if (!seen.add(book.path)) continue;
        out.add(book);
      }
      return out;
    } on Object {
      return null;
    }
  }

  /// Reads the cached candidates; returns an empty list when unavailable.
  static List<BookRoot> read(String repoRoot) {
    try {
      final file = _file(repoRoot);
      if (!file.existsSync()) return const [];
      return decode(file.readAsStringSync()) ?? const [];
    } on Object {
      return const [];
    }
  }

  /// Scans the source when [files] is omitted and refreshes the persisted index.
  ///
  /// Used after clone, pull, local re-mirror, and other background refreshes.
  static Future<List<BookRoot>> refresh(
    String repoRoot, {
    List<NoteFile>? files,
  }) async {
    List<NoteFile> effective;
    if (files != null) {
      effective = files;
    } else {
      try {
        effective = await scanNotesInBackground(repoRoot);
        await NoteIndexCache.write(repoRoot, effective);
      } on Object {
        return read(repoRoot);
      }
    }
    return refreshFromFiles(repoRoot, effective);
  }

  /// Synchronously refreshes the index using an already scanned file list.
  static List<BookRoot> refreshFromFiles(
    String repoRoot,
    List<NoteFile> files,
  ) {
    final books = BookOutlineReader.discover(repoRoot, files);
    _writeIfChanged(repoRoot, books);
    return books;
  }

  static void _writeIfChanged(String repoRoot, List<BookRoot> books) {
    try {
      final text = encode(books);
      final file = _file(repoRoot);
      if (file.existsSync() && file.readAsStringSync() == text) return;
      file.parent.createSync(recursive: true);
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(text, flush: true);
      if (file.existsSync()) file.deleteSync();
      temp.renameSync(file.path);
    } on Object {
      // The index is a cache; failure must not affect reading.
    }
  }

  /// Removes the cached index when a repository or mirror is deleted.
  static void remove(String repoRoot) {
    try {
      final file = _file(repoRoot);
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // Ignore cleanup failures.
    }
  }

  static File _file(String repoRoot) {
    final normalized = repoRoot.replaceAll(RegExp(r'[\\/]+$'), '');
    final name = normalized.split(RegExp(r'[\\/]')).last;
    final parent = Directory(normalized).parent.path;
    return File(
      '$parent${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}book_index'
      '${Platform.pathSeparator}$name.json',
    );
  }
}
