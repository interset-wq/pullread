import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../books/book_formats.dart';
import '../books/book_outline.dart';
import '../utils/natural_sort.dart';

/// Bounds for the repository exploration tools used by the ebook index builder.
const int kAiEbookMaxListEntries = 100;
const int kAiEbookMaxReadChars = 6000;

/// Read-only view of the repository documents that the AI ebook index builder
/// can inspect while planning a docsify-style `_sidebar.md` index.
///
/// The source is deliberately limited to documents discovered by the normal
/// note scanner: hidden paths, ignored dependency/build directories and
/// non-document artifacts never reach the model.
class AiEbookSource {
  AiEbookSource._(this.repoRoot, this._documents)
    : _documentSet = Set<String>.unmodifiable(_documents);

  factory AiEbookSource.fromPaths(
    String repoRoot,
    Iterable<String> relativePaths,
  ) {
    final cleaned = <String>{};
    for (final raw in relativePaths) {
      var path = raw.trim().replaceAll('\\', '/');
      while (path.startsWith('./')) {
        path = path.substring(2);
      }
      while (path.startsWith('/')) {
        path = path.substring(1);
      }
      if (path.isEmpty) continue;
      final parts = path.split('/');
      if (parts.any(
        (part) => part.isEmpty || part == '..' || part.startsWith('.'),
      )) {
        continue;
      }
      if (!BookOutlineReader.isBookDocument(path)) continue;
      if (isIgnoredBookPath(path)) continue;
      cleaned.add(path);
    }
    final sorted = cleaned.toList()
      ..sort((a, b) => compareNatural(a.toLowerCase(), b.toLowerCase()));
    return AiEbookSource._(repoRoot.replaceAll(RegExp(r'[\\/]+$'), ''), sorted);
  }

  /// Absolute source/repository root on disk.
  final String repoRoot;
  final List<String> _documents;
  final Set<String> _documentSet;

  /// Repository-relative Markdown/Notebook documents, sorted naturally.
  List<String> get documents => _documents;

  /// All valid chapter paths for index validation.
  Set<String> get documentPaths => _documentSet;

  /// Lists immediate subdirectories and documents under [rawPath].
  ///
  /// Paths in the result are repository-relative so the model can copy them
  /// directly into the generated index.
  ({String content, bool ok}) listDirectory(
    String rawPath, {
    int maxEntries = kAiEbookMaxListEntries,
  }) {
    final path = _normalizeDirectory(rawPath);
    if (path == null) {
      return (
        content:
            'error: invalid directory path. Use "" for the repository root or '
            'a path returned by list_dir.',
        ok: false,
      );
    }
    if (_documentSet.contains(path)) {
      return (
        content:
            'error: "$path" is a file, not a directory. Use read_md to read it.',
        ok: false,
      );
    }
    final prefix = path.isEmpty ? '' : '$path/';
    final directories = <String, int>{};
    final files = <String>[];
    for (final doc in _documents) {
      if (path.isNotEmpty && !doc.startsWith(prefix)) continue;
      final rest = doc.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash < 0) {
        files.add(doc);
      } else {
        final dir = rest.substring(0, slash);
        directories[dir] = (directories[dir] ?? 0) + 1;
      }
    }
    if (path.isNotEmpty && directories.isEmpty && files.isEmpty) {
      return (
        content:
            'error: directory "$path" was not found. Use list_dir with "" '
            'to inspect the repository root.',
        ok: false,
      );
    }
    final dirNames = directories.keys.toList()
      ..sort((a, b) => compareNatural(a.toLowerCase(), b.toLowerCase()));
    files.sort((a, b) => compareNatural(a.toLowerCase(), b.toLowerCase()));

    final entries = <({String text, bool isDir})>[
      for (final name in dirNames)
        (
          text:
              '${path.isEmpty ? '' : '$path/'}$name/ '
              '(${directories[name]} documents)',
          isDir: true,
        ),
      for (final file in files) (text: file, isDir: false),
    ];
    final limited = maxEntries < 1 ? 1 : maxEntries;
    final shown = entries.take(limited).toList();
    final hidden = entries.length - shown.length;
    final buffer = StringBuffer()
      ..writeln(
        'directory: ${path.isEmpty ? '.' : path} '
        '(${dirNames.length} subdirectories, ${files.length} documents)',
      );
    if (shown.isEmpty) {
      buffer.writeln('(no documents)');
      return (content: buffer.toString().trimRight(), ok: true);
    }
    final dirsShown = shown.where((entry) => entry.isDir).toList();
    final filesShown = shown.where((entry) => !entry.isDir).toList();
    if (dirsShown.isNotEmpty) {
      buffer.writeln('subdirectories:');
      for (final entry in dirsShown) {
        buffer.writeln('- ${entry.text}');
      }
    }
    if (filesShown.isNotEmpty) {
      buffer.writeln('files:');
      for (final entry in filesShown) {
        buffer.writeln('- ${entry.text}');
      }
    }
    if (hidden > 0) {
      buffer.writeln(
        '... ($hidden more entries omitted; list a subdirectory to narrow '
        'the result)',
      );
    }
    return (content: buffer.toString().trimRight(), ok: true);
  }

  /// Reads the beginning of one existing repository document.
  ({String content, bool ok}) readDocument(
    String rawPath, {
    int maxChars = kAiEbookMaxReadChars,
  }) {
    final path = _normalizeFilePath(rawPath);
    if (path == null) {
      return (
        content:
            'error: invalid document path. Pass a repository-relative path '
            'returned by list_dir.',
        ok: false,
      );
    }
    if (!_documentSet.contains(path)) {
      return (
        content:
            'error: "$path" is not a document in this repository. Use list_dir '
            'to get exact paths.',
        ok: false,
      );
    }
    final sep = Platform.pathSeparator;
    final file = File('$repoRoot$sep${path.replaceAll('/', sep)}');
    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      final totalBytes = raf.lengthSync();
      final limit = math.max(1, maxChars);
      final maxBytes = math.min(totalBytes, limit * 4 + 16);
      final bytes = raf.readSync(maxBytes);
      var text = utf8.decode(bytes, allowMalformed: true);
      if (text.startsWith('\ufeff')) text = text.substring(1);
      var clipped = maxBytes < totalBytes;
      if (text.length > limit) {
        text = _clipSafe(text, limit);
        clipped = true;
      }
      final header =
          'file: $path ($totalBytes bytes'
          '${clipped ? ', showing first ${text.length} chars' : ''})';
      return (content: '$header\n$text', ok: true);
    } on Object {
      return (content: 'error: could not read "$path".', ok: false);
    } finally {
      try {
        raf?.closeSync();
      } on Object {
        // Best-effort close; the read result is already captured.
      }
    }
  }

  static String? _normalizeDirectory(String raw) {
    var path = raw.trim().replaceAll('\\', '/');
    if (path == '.' || path == './' || path == '/') return '';
    while (path.startsWith('./')) {
      path = path.substring(2);
    }
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path.isEmpty) return '';
    final parts = path.split('/');
    if (parts.any(
      (part) => part.isEmpty || part == '..' || part.startsWith('.'),
    )) {
      return null;
    }
    return parts.join('/');
  }

  static String? _normalizeFilePath(String raw) {
    var path = raw.trim().replaceAll('\\', '/');
    if (path.isEmpty) return null;
    while (path.startsWith('./')) {
      path = path.substring(2);
    }
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    if (path.isEmpty) return null;
    final parts = path.split('/');
    if (parts.any(
      (part) => part.isEmpty || part == '..' || part.startsWith('.'),
    )) {
      return null;
    }
    return parts.join('/');
  }

  static String _clipSafe(String text, int limit) {
    var end = limit;
    if (end > 0) {
      final unit = text.codeUnitAt(end - 1);
      if (unit >= 0xD800 && unit <= 0xDBFF) end -= 1;
    }
    return '${text.substring(0, end)}\n…[truncated]';
  }
}
