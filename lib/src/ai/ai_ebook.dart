import 'dart:convert';

import '../books/book_outline.dart';
import '../books/user_books.dart';
import '../utils/uri_text.dart';

export 'ai_ebook_source.dart';

/// Maximum number of chapters accepted in a generated ebook index.
const int kAiEbookMaxIndexChapters = 200;

const _specialIndexFiles = <String>{
  '_sidebar.md',
  '_navbar.md',
  '_coverpage.md',
  'sidebar.md',
  'navbar.md',
  'coverpage.md',
  'summary.md',
};

bool _isSpecialIndexFile(String path) {
  final name = path.split('/').last.toLowerCase();
  return _specialIndexFiles.contains(name);
}

String? _resolveExistingPath(String path, Set<String> existingPaths) {
  if (existingPaths.contains(path)) return path;
  if (path.contains('%')) {
    final decoded = decodeUriPathLenient(path);
    if (existingPaths.contains(decoded)) return decoded;
  }
  return null;
}

/// Extracts and validates a docsify-style index from a model reply.
///
/// Only links resolving to real documents in [existingPaths] are kept in
/// order; duplicates, missing files and special docsify files are dropped.
List<UserChapter> parseAiEbookIndex(
  String text, {
  required Set<String> existingPaths,
  int maxChapters = kAiEbookMaxIndexChapters,
}) {
  if (existingPaths.isEmpty || text.trim().isEmpty) return const [];
  final limit = maxChapters < 1 ? 1 : maxChapters;
  final body = _extractIndexMarkdown(text);
  final markdown = BookOutlineReader.parseOutlineMarkdown(
    body,
    rootPath: '',
    existing: existingPaths,
  );
  final out = <UserChapter>[];
  for (final chapter in markdown) {
    if (out.length >= limit) break;
    final path = _resolveExistingPath(chapter.path, existingPaths);
    if (path == null || _isSpecialIndexFile(path)) continue;
    out.add(
      UserChapter(path: path, title: chapter.title, depth: chapter.depth),
    );
  }
  if (out.isNotEmpty) return out;
  return _parseJsonIndex(body, existingPaths: existingPaths, limit: limit);
}

String _extractIndexMarkdown(String raw) {
  var body = raw.trim();
  if (body.startsWith('\ufeff')) body = body.substring(1).trim();
  if (body.isEmpty) return '';
  final fence = RegExp(
    r'```(?:markdown|md|docsify)?[ \t]*\n([\s\S]*?)```',
    caseSensitive: false,
  );
  for (final match in fence.allMatches(body)) {
    final content = (match.group(1) ?? '').trim();
    if (content.contains('](')) return content;
  }
  return body;
}

List<UserChapter> _parseJsonIndex(
  String body, {
  required Set<String> existingPaths,
  required int limit,
}) {
  final fence = RegExp(
    r'```(?:json)?[ \t]*\n([\s\S]*?)```',
    caseSensitive: false,
  );
  var candidate = body;
  final fenced = fence.firstMatch(body);
  if (fenced != null) candidate = (fenced.group(1) ?? '').trim();
  final start = candidate.indexOf('[');
  final end = candidate.lastIndexOf(']');
  if (start < 0 || end <= start) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(candidate.substring(start, end + 1));
  } on Object {
    return const [];
  }
  if (decoded is! List) return const [];
  final out = <UserChapter>[];
  final seen = <String>{};
  for (final entry in decoded) {
    if (out.length >= limit) break;
    if (entry is! Map) continue;
    final rawPath = entry['path'] ?? entry['file'] ?? entry['href'];
    if (rawPath is! String) continue;
    final normalized = BookOutlineReader.normalizeChapterPath(
      rawPath,
      basePath: '',
      existing: existingPaths,
    );
    if (normalized == null) continue;
    final path = _resolveExistingPath(normalized, existingPaths);
    if (path == null) continue;
    if (!seen.add(path)) continue;
    if (_isSpecialIndexFile(path)) continue;
    final rawTitle = entry['title'] ?? entry['name'] ?? entry['chapter'];
    final rawDepth = entry['depth'];
    final depth = rawDepth is num
        ? rawDepth.toInt().clamp(0, 8)
        : int.tryParse('${rawDepth ?? ''}')?.clamp(0, 8) ?? 0;
    final title = rawTitle is String && rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : path.split('/').last;
    out.add(UserChapter(path: path, title: title, depth: depth));
  }
  return out;
}
