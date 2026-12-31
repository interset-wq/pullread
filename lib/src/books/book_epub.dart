import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

import 'book.dart';

/// Thrown when an EPUB export cannot produce a readable book.
class EpubExportException implements Exception {
  const EpubExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Result of building a self-contained EPUB 3 archive in memory.
class EpubExportResult {
  const EpubExportResult({
    required this.bytes,
    required this.fileName,
    required this.chapterCount,
    required this.imageCount,
  });

  final Uint8List bytes;
  final String fileName;
  final int chapterCount;
  final int imageCount;
}

/// Builds a self-contained EPUB 3 file from Markdown chapters in a repository.
///
/// The exporter never writes to the repository. Local images referenced by
/// chapters and an optional cover are embedded, chapter-to-chapter Markdown
/// links are rewritten to EPUB spine documents, and raw HTML is escaped so the
/// generated XHTML stays well-formed.
class BookEpubExporter {
  static const maxImageBytes = 8 * 1024 * 1024;
  static const maxTotalImageBytes = 48 * 1024 * 1024;
  static const maxChapterBytes = 8 * 1024 * 1024;
  static const maxTotalTextBytes = 32 * 1024 * 1024;
  static const maxChapters = 500;

  static Future<EpubExportResult> build({
    required String repoRoot,
    required List<BookChapter> chapters,
    required String title,
    String rootPath = '',
    String author = '',
    String description = '',
    String? coverPath,
    String language = 'en',
    String contentsLabel = 'Contents',
    String firstChapterLabel = 'First chapter',
    DateTime? modified,
  }) async {
    final rootDir = Directory(repoRoot);
    if (!rootDir.existsSync()) {
      throw const EpubExportException('Repository folder is unavailable');
    }
    final builder = _EpubBuilder(
      repoRoot: rootDir.resolveSymbolicLinksSync(),
      rootPath: _normalizeRelativePath(rootPath),
      title: title.trim().isEmpty ? 'Untitled' : title.trim(),
      author: author.trim(),
      description: description.trim(),
      language: language.trim().isEmpty ? 'en' : language.trim(),
      contentsLabel: contentsLabel.trim().isEmpty
          ? 'Contents'
          : contentsLabel.trim(),
      firstChapterLabel: firstChapterLabel.trim().isEmpty
          ? 'First chapter'
          : firstChapterLabel.trim(),
      modified: (modified ?? DateTime.now()).toUtc(),
    );
    return builder.build(chapters: chapters, coverPath: coverPath?.trim());
  }

  /// User-facing safe file name for the exported book.
  static String fileNameFor(String title) {
    var cleaned = title
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    while (cleaned.startsWith('.')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.isEmpty) cleaned = 'book';
    final runes = cleaned.runes.toList();
    if (runes.length > 80) {
      cleaned = String.fromCharCodes(runes.take(80)).trim();
    }
    if (cleaned.isEmpty) cleaned = 'book';
    return '$cleaned.epub';
  }
}

class _ChapterDoc {
  _ChapterDoc({
    required this.title,
    required this.path,
    required this.depth,
    required this.markdown,
  });

  final String title;
  final String path;
  final int depth;
  final String markdown;
  int index = 0;

  String get href => 'chapter-${index + 1}.xhtml';
}

class _TocNode {
  _TocNode(this.title, this.href);

  final String title;
  final String href;
  final List<_TocNode> children = [];
}

class _Asset {
  _Asset({
    required this.id,
    required this.href,
    required this.mediaType,
    required this.bytes,
    required this.sourcePath,
    this.isCover = false,
  });

  final String id;
  final String href;
  final String mediaType;
  final Uint8List bytes;
  final String sourcePath;
  bool isCover;
}

class _EpubBuilder {
  _EpubBuilder({
    required this.repoRoot,
    required this.rootPath,
    required this.title,
    required this.author,
    required this.description,
    required this.language,
    required this.contentsLabel,
    required this.firstChapterLabel,
    required this.modified,
  });

  final String repoRoot;
  final String rootPath;
  final String title;
  final String author;
  final String description;
  final String language;
  final String contentsLabel;
  final String firstChapterLabel;
  final DateTime modified;

  final Map<String, _Asset> _assetsBySource = {};
  final List<_Asset> _assets = [];
  int _totalImageBytes = 0;
  int _nextAsset = 1;

  String get _identifier => _buildIdentifier();

  Future<EpubExportResult> build({
    required List<BookChapter> chapters,
    String? coverPath,
  }) async {
    final docs = await _loadChapters(chapters);
    if (docs.isEmpty) {
      throw const EpubExportException('No readable chapters to export');
    }

    final byPath = <String, int>{for (final doc in docs) doc.path: doc.index};

    _Asset? coverAsset;
    if (coverPath != null && coverPath.isNotEmpty) {
      final file = _resolveExistingFile(_normalizeRelativePath(coverPath));
      if (file != null) {
        final asset = await _includeImage(file, cover: true);
        if (asset != null) coverAsset = asset;
      }
    }

    var totalTextBytes = 0;
    final chapterFiles = <String, String>{};
    final fragments = <String>[];
    for (final doc in docs) {
      totalTextBytes += utf8.encode(doc.markdown).length;
      if (totalTextBytes > BookEpubExporter.maxTotalTextBytes) {
        throw const EpubExportException('Book text is too large to export');
      }
      final fragment = await _renderChapter(doc, byPath);
      fragments.add(fragment);
    }
    for (var i = 0; i < docs.length; i++) {
      final doc = docs[i];
      chapterFiles['OEBPS/${doc.href}'] = _chapterXhtml(doc, fragments[i]);
    }

    if (coverAsset != null) {
      chapterFiles['OEBPS/cover.xhtml'] = _coverXhtml(coverAsset);
    }

    final files = <String, List<int>>{
      'META-INF/container.xml': utf8.encode(_containerXml()),
      'OEBPS/content.opf': utf8.encode(_contentOpf(docs, coverAsset)),
      'OEBPS/nav.xhtml': utf8.encode(_navXhtml(docs, coverAsset)),
      'OEBPS/toc.ncx': utf8.encode(_tocNcx(docs)),
      'OEBPS/style.css': utf8.encode(_styleCss),
      for (final entry in chapterFiles.entries)
        entry.key: utf8.encode(entry.value),
      for (final asset in _assets) 'OEBPS/${asset.href}': asset.bytes,
    };

    final archive = Archive();
    final mime = utf8.encode('application/epub+zip');
    archive.add(ArchiveFile.noCompress('mimetype', mime.length, mime));
    for (final entry in files.entries) {
      if (entry.key.startsWith('OEBPS/images/')) {
        archive.add(
          ArchiveFile.noCompress(entry.key, entry.value.length, entry.value),
        );
      } else {
        archive.add(ArchiveFile.bytes(entry.key, entry.value));
      }
    }
    final bytes = ZipEncoder().encodeBytes(archive);
    return EpubExportResult(
      bytes: bytes,
      fileName: BookEpubExporter.fileNameFor(title),
      chapterCount: docs.length,
      imageCount: _assets.length,
    );
  }

  Future<List<_ChapterDoc>> _loadChapters(List<BookChapter> chapters) async {
    final docs = <_ChapterDoc>[];
    final seen = <String>{};
    for (final chapter in chapters) {
      if (docs.length >= BookEpubExporter.maxChapters) break;
      final normalized = _normalizeRelativePath(chapter.path);
      if (normalized.isEmpty || !seen.add(normalized)) continue;
      String raw;
      if (chapter.isGenerated) {
        raw = chapter.content!;
        if (utf8.encode(raw).length > BookEpubExporter.maxChapterBytes) {
          throw EpubExportException(
            'Chapter is too large to export: $normalized',
          );
        }
      } else {
        final file = _resolveExistingFile(normalized);
        if (file == null) continue;
        final length = await file.length();
        if (length > BookEpubExporter.maxChapterBytes) {
          throw EpubExportException(
            'Chapter is too large to export: $normalized',
          );
        }
        raw = utf8.decode(await file.readAsBytes(), allowMalformed: true);
      }
      final titleFallback = normalized.split('/').last;
      final doc = _ChapterDoc(
        title: chapter.title.trim().isEmpty
            ? titleFallback
            : chapter.title.trim(),
        path: normalized,
        depth: chapter.depth,
        markdown: _prepareMarkdown(_stripFrontMatter(raw)),
      );
      doc.index = docs.length;
      docs.add(doc);
    }
    return docs;
  }

  Future<String> _renderChapter(
    _ChapterDoc doc,
    Map<String, int> byPath,
  ) async {
    var html = md.markdownToHtml(
      doc.markdown,
      extensionSet: _epubMarkdownExtensions,
    );
    html = await _rewriteImages(html, doc.path);
    html = _rewriteLinks(html, doc.path, byPath);
    return _finalizeFragment(html);
  }

  Future<String> _rewriteImages(String html, String chapterPath) async {
    final matches = _imgTagRegExp.allMatches(html).toList();
    if (matches.isEmpty) return html;
    final replacements = <String, String>{};
    for (final match in matches) {
      final tag = match.group(0)!;
      if (replacements.containsKey(tag)) continue;
      replacements[tag] = await _rewriteImageTag(tag, chapterPath);
    }
    return html.replaceAllMapped(
      _imgTagRegExp,
      (match) => replacements[match.group(0)!] ?? match.group(0)!,
    );
  }

  Future<String> _rewriteImageTag(String tag, String chapterPath) async {
    final srcRaw = _rawAttr(tag, 'src');
    final alt = _decodeBasicEntities(_rawAttr(tag, 'alt') ?? '');
    if (srcRaw == null || srcRaw.trim().isEmpty) {
      return alt.isEmpty
          ? ''
          : '<span class="missing-image">${_esc(alt)}</span>';
    }
    final src = _decodeBasicEntities(srcRaw).trim();
    if (_isExternalUrl(src)) {
      return '<img src="${_esc(src)}" alt="${_esc(alt)}" />';
    }
    final file = _resolveAssetFile(src, chapterPath);
    if (file == null) {
      return alt.isEmpty
          ? ''
          : '<span class="missing-image">${_esc(alt)}</span>';
    }
    final asset = await _includeImage(file);
    if (asset == null) {
      return alt.isEmpty
          ? ''
          : '<span class="missing-image">${_esc(alt)}</span>';
    }
    return '<img src="${asset.href}" alt="${_esc(alt)}" />';
  }

  String _rewriteLinks(
    String html,
    String chapterPath,
    Map<String, int> byPath,
  ) {
    return html.replaceAllMapped(RegExp(r'(\shref=")([^"]*)(")'), (match) {
      final raw = _decodeBasicEntities(match.group(2)!);
      final rewritten = _rewriteHref(raw, chapterPath, byPath);
      return '${match.group(1)}${_esc(rewritten)}${match.group(3)}';
    });
  }

  String _rewriteHref(String raw, String chapterPath, Map<String, int> byPath) {
    final value = raw.trim();
    if (value.isEmpty || value.startsWith('#') || _isExternalUrl(value)) {
      return value;
    }
    final hash = value.indexOf('#');
    final fragment = hash >= 0 ? value.substring(hash) : '';
    var pathPart = hash >= 0 ? value.substring(0, hash) : value;
    final query = pathPart.indexOf('?');
    if (query >= 0) pathPart = pathPart.substring(0, query);
    if (pathPart.isEmpty) return value;
    for (final candidate in _relativeCandidates(pathPart, chapterPath)) {
      final index = byPath[candidate];
      if (index != null) return 'chapter-${index + 1}.xhtml$fragment';
    }
    return value;
  }

  Future<_Asset?> _includeImage(File file, {bool cover = false}) async {
    final key = file.path;
    final existing = _assetsBySource[key];
    if (existing != null) {
      if (cover) existing.isCover = true;
      return existing;
    }
    final extension = p.posix
        .extension(key.replaceAll('\\', '/'))
        .toLowerCase();
    final mediaType = _imageMediaTypes[extension];
    if (mediaType == null) return null;
    final length = await file.length();
    if (length <= 0 || length > BookEpubExporter.maxImageBytes) return null;
    if (_totalImageBytes + length > BookEpubExporter.maxTotalImageBytes) {
      return null;
    }
    final bytes = await file.readAsBytes();
    final index = _nextAsset++;
    final id = 'image-$index';
    final href = 'images/$id$extension';
    final asset = _Asset(
      id: id,
      href: href,
      mediaType: mediaType,
      bytes: bytes,
      sourcePath: key,
      isCover: cover,
    );
    _totalImageBytes += bytes.length;
    _assetsBySource[key] = asset;
    _assets.add(asset);
    return asset;
  }

  /// Resolves [relativePath] inside the repository, rejecting paths that escape
  /// the repository lexically or through symlinks.
  File? _resolveExistingFile(String relativePath) {
    final normalized = _normalizeRelativePath(relativePath);
    if (normalized.isEmpty ||
        normalized == '..' ||
        normalized.startsWith('../')) {
      return null;
    }
    final candidate = p.normalize(
      p.joinAll([repoRoot, ...normalized.split('/')]),
    );
    if (!p.equals(candidate, repoRoot) && !p.isWithin(repoRoot, candidate)) {
      return null;
    }
    final file = File(candidate);
    if (!file.existsSync()) return null;
    try {
      final real = file.resolveSymbolicLinksSync();
      if (!p.equals(real, repoRoot) && !p.isWithin(repoRoot, real)) return null;
      final resolved = File(real);
      return resolved.existsSync() ? resolved : null;
    } on Object {
      return null;
    }
  }

  File? _resolveAssetFile(String rawTarget, String chapterPath) {
    for (final candidate in _relativeCandidates(rawTarget, chapterPath)) {
      final file = _resolveExistingFile(candidate);
      if (file != null) return file;
    }
    return null;
  }

  List<String> _relativeCandidates(String rawTarget, String fromPath) {
    final variants = <String>[];
    final trimmed = rawTarget.trim();
    if (trimmed.isEmpty) return const [];
    variants.add(trimmed);
    final decoded = _tryDecodePath(trimmed);
    if (decoded != trimmed) variants.add(decoded);
    final out = <String>[];
    for (final variant in variants) {
      var value = variant.replaceAll('\\', '/');
      if (value.isEmpty) continue;
      final rooted = value.startsWith('/');
      if (rooted) value = value.replaceFirst(RegExp(r'^/+'), '');
      if (value.isEmpty) continue;
      if (rooted) {
        if (rootPath.isNotEmpty) {
          out.add(_normalizeRelativePath('$rootPath/$value'));
        }
        out.add(_normalizeRelativePath(value));
        continue;
      }
      final dir = p.posix.dirname(_normalizeRelativePath(fromPath));
      final base = dir == '.' ? '' : dir;
      out.add(_normalizeRelativePath(p.posix.join(base, value)));
      if (rootPath.isNotEmpty) {
        out.add(_normalizeRelativePath(p.posix.join(rootPath, value)));
      }
      out.add(_normalizeRelativePath(value));
    }
    return out.toSet().where((value) => value.isNotEmpty).toList();
  }

  String _chapterXhtml(_ChapterDoc doc, String fragment) {
    final lang = _esc(language);
    return '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="$lang" xml:lang="$lang">
<head>
<meta charset="utf-8" />
<title>${_esc(doc.title)}</title>
<link rel="stylesheet" type="text/css" href="style.css" />
</head>
<body>
<section epub:type="chapter" role="doc-chapter">
$fragment
</section>
</body>
</html>
''';
  }

  String _coverXhtml(_Asset cover) {
    final lang = _esc(language);
    return '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="$lang" xml:lang="$lang">
<head>
<meta charset="utf-8" />
<title>${_esc(title)}</title>
<link rel="stylesheet" type="text/css" href="style.css" />
</head>
<body class="cover" epub:type="cover">
<img src="${_esc(cover.href)}" alt="${_esc(title)}" />
</body>
</html>
''';
  }

  String _containerXml() => '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml" />
  </rootfiles>
</container>
''';

  String _contentOpf(List<_ChapterDoc> docs, _Asset? cover) {
    final meta = StringBuffer()
      ..writeln('    <dc:identifier id="book-id">$_identifier</dc:identifier>')
      ..writeln('    <dc:title>${_esc(title)}</dc:title>')
      ..writeln('    <dc:language>${_esc(language)}</dc:language>');
    if (author.isNotEmpty) {
      meta.writeln('    <dc:creator>${_esc(author)}</dc:creator>');
    }
    if (description.isNotEmpty) {
      meta.writeln('    <dc:description>${_esc(description)}</dc:description>');
    }
    meta.writeln(
      '    <meta property="dcterms:modified">${_isoSeconds(modified)}</meta>',
    );
    if (cover != null) {
      meta.writeln('    <meta name="cover" content="${_esc(cover.id)}" />');
    }

    final manifest = StringBuffer()
      ..writeln(
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav" />',
      )
      ..writeln(
        '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml" />',
      )
      ..writeln(
        '    <item id="style" href="style.css" media-type="text/css" />',
      );
    if (cover != null) {
      manifest.writeln(
        '    <item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml" />',
      );
    }
    for (final doc in docs) {
      manifest.writeln(
        '    <item id="chapter-${doc.index + 1}" href="${doc.href}" media-type="application/xhtml+xml" />',
      );
    }
    for (final asset in _assets) {
      final properties = asset.isCover ? ' properties="cover-image"' : '';
      manifest.writeln(
        '    <item id="${_esc(asset.id)}" href="${_esc(asset.href)}" media-type="${_esc(asset.mediaType)}"$properties />',
      );
    }

    final spine = StringBuffer();
    if (cover != null) {
      spine.writeln('    <itemref idref="cover-page" />');
    }
    for (final doc in docs) {
      spine.writeln('    <itemref idref="chapter-${doc.index + 1}" />');
    }

    final lang = _esc(language);
    return '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id" xml:lang="$lang">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
${meta.toString().trimRight()}
  </metadata>
  <manifest>
${manifest.toString().trimRight()}
  </manifest>
  <spine toc="ncx">
${spine.toString().trimRight()}
  </spine>
</package>
''';
  }

  String _navXhtml(List<_ChapterDoc> docs, _Asset? cover) {
    final lang = _esc(language);
    final toc = _tocHtml(docs);
    final landmarks = StringBuffer()
      ..writeln('  <nav epub:type="landmarks" hidden="hidden">')
      ..writeln('    <ol>');
    if (cover != null) {
      landmarks.writeln(
        '      <li><a epub:type="cover" href="cover.xhtml">${_esc(title)}</a></li>',
      );
    }
    landmarks
      ..writeln(
        '      <li><a epub:type="bodymatter" href="${docs.first.href}">${_esc(firstChapterLabel)}</a></li>',
      )
      ..writeln('    </ol>')
      ..writeln('  </nav>');
    return '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="$lang" xml:lang="$lang">
<head>
<meta charset="utf-8" />
<title>${_esc(contentsLabel)}</title>
<link rel="stylesheet" type="text/css" href="style.css" />
</head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>${_esc(contentsLabel)}</h1>
$toc
  </nav>
${landmarks.toString().trimRight()}
</body>
</html>
''';
  }

  String _tocHtml(List<_ChapterDoc> docs) {
    final minDepth = docs
        .map((doc) => doc.depth)
        .reduce((a, b) => a < b ? a : b);
    final roots = <_TocNode>[];
    final stack = <_TocNode>[];
    for (final doc in docs) {
      var depth = doc.depth - minDepth;
      if (depth < 0) depth = 0;
      while (stack.length > depth) {
        stack.removeLast();
      }
      final node = _TocNode(doc.title, doc.href);
      if (stack.isEmpty) {
        roots.add(node);
      } else {
        stack.last.children.add(node);
      }
      stack.add(node);
    }
    String renderNodes(List<_TocNode> nodes) {
      final buffer = StringBuffer('<ol>');
      for (final node in nodes) {
        buffer.write(
          '<li><a href="${_esc(node.href)}">${_esc(node.title)}</a>',
        );
        if (node.children.isNotEmpty) {
          buffer.write(renderNodes(node.children));
        }
        buffer.write('</li>');
      }
      buffer.write('</ol>');
      return buffer.toString();
    }

    final rendered = renderNodes(roots);
    return rendered
        .replaceAll('<ol>', '    <ol>\n')
        .replaceAll('</ol>', '    </ol>\n')
        .replaceAll('<li>', '      <li>')
        .replaceAll('</li>', '</li>\n');
  }

  String _tocNcx(List<_ChapterDoc> docs) {
    final points = StringBuffer();
    for (final doc in docs) {
      final order = doc.index + 1;
      points
        ..writeln('    <navPoint id="navPoint-$order" playOrder="$order">')
        ..writeln('      <navLabel><text>${_esc(doc.title)}</text></navLabel>')
        ..writeln('      <content src="${_esc(doc.href)}"/>')
        ..writeln('    </navPoint>');
    }
    return '''<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head>
    <meta name="dtb:uid" content="${_esc(_identifier)}"/>
    <meta name="dtb:depth" content="1"/>
    <meta name="dtb:totalPageCount" content="0"/>
    <meta name="dtb:maxPageNumber" content="0"/>
  </head>
  <docTitle><text>${_esc(title)}</text></docTitle>
  <navMap>
${points.toString().trimRight()}
  </navMap>
</ncx>
''';
  }

  String _buildIdentifier() {
    final seed =
        '$repoRoot|$rootPath|$title|${modified.microsecondsSinceEpoch}';
    final hashes = <int>[0x811c9dc5, 0x9e3779b9, 0x85ebca6b, 0xc2b2ae35];
    for (var code in seed.codeUnits) {
      for (var i = 0; i < hashes.length; i++) {
        hashes[i] = ((hashes[i] ^ (code + i * 31)) * 0x01000193) & 0xffffffff;
      }
    }
    final hex = hashes
        .map((value) => value.toRadixString(16).padLeft(8, '0'))
        .join();
    final uuid =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '4${hex.substring(13, 16)}-'
        '8${hex.substring(17, 20)}-'
        '${hex.substring(20, 32)}';
    return 'urn:uuid:$uuid';
  }
}

const Map<String, String> _imageMediaTypes = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  '.bmp': 'image/bmp',
};

final RegExp _imgTagRegExp = RegExp(r'<img\b[^>]*>', caseSensitive: false);

final RegExp _protectedMarkdownRegExp = RegExp(
  r'```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\n]*`',
);

final md.ExtensionSet _epubMarkdownExtensions = md.ExtensionSet(const [
  md.FencedCodeBlockSyntax(),
  md.HeaderWithIdSyntax(),
  md.SetextHeaderWithIdSyntax(),
  md.TableSyntax(),
  md.UnorderedListWithCheckboxSyntax(),
  md.OrderedListWithCheckboxSyntax(),
  md.FootnoteDefSyntax(),
], md.ExtensionSet.gitHubFlavored.inlineSyntaxes);

String _normalizeRelativePath(String raw) {
  var value = raw.replaceAll('\\', '/').trim();
  while (value.startsWith('./')) {
    value = value.substring(2);
  }
  if (value.isEmpty) return '';
  value = p.posix.normalize(value);
  value = value.replaceFirst(RegExp(r'^/+'), '');
  return value == '.' ? '' : value;
}

String _stripFrontMatter(String raw) {
  var text = raw;
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (!text.startsWith('---\n')) return text;
  final lines = text.split('\n');
  final limit = lines.length < 120 ? lines.length : 120;
  for (var i = 1; i < limit; i++) {
    final trimmed = lines[i].trim();
    if (trimmed == '---' || trimmed == '...') {
      return lines.sublist(i + 1).join('\n');
    }
  }
  return text;
}

String _prepareMarkdown(String source) {
  final out = StringBuffer();
  var cursor = 0;
  for (final match in _protectedMarkdownRegExp.allMatches(source)) {
    out.write(_normalizeHtmlSegment(source.substring(cursor, match.start)));
    out.write(match.group(0)!);
    cursor = match.end;
  }
  out.write(_normalizeHtmlSegment(source.substring(cursor)));
  return out.toString();
}

String _normalizeHtmlSegment(String segment) {
  if (!segment.contains('<')) return segment;
  var out = segment.replaceAllMapped(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    (_) => '  \n',
  );
  out = out.replaceAllMapped(
    RegExp(r'<hr\s*/?>', caseSensitive: false),
    (_) => '\n\n---\n\n',
  );
  out = out.replaceAllMapped(RegExp(r'<img\b[^>]*>', caseSensitive: false), (
    match,
  ) {
    final tag = match.group(0)!;
    final src = _decodeBasicEntities(_rawAttr(tag, 'src') ?? '').trim();
    if (src.isEmpty) return '';
    final alt = _decodeBasicEntities(_rawAttr(tag, 'alt') ?? '')
        .replaceAll(RegExp(r'[\[\]]'), '');
    final target = src.contains(RegExp(r'\s')) ? '<$src>' : src;
    return '![$alt]($target)';
  });
  out = out.replaceAllMapped(RegExp(r'<!--[\s\S]*?-->'), (_) => '');
  out = out.replaceAllMapped(
    RegExp(r'</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^<>]*?)?/?>'),
    (match) => match.group(0)!.replaceAll('<', '&lt;').replaceAll('>', '&gt;'),
  );
  return out;
}

String _finalizeFragment(String html) {
  var out = html.replaceAllMapped(
    RegExp(r'<input\b([^>]*)></input>', caseSensitive: false),
    (match) => '<input${match.group(1)} />',
  );
  out = out.replaceAllMapped(
    RegExp(r'<(br|hr|img|input)(\b[^<>]*?)\s*/?>', caseSensitive: false),
    (match) {
      var attrs = match.group(2) ?? '';
      final trimmed = attrs.trimRight();
      if (trimmed.endsWith('/')) {
        attrs = trimmed.substring(0, trimmed.length - 1).trimRight();
      }
      return '<${match.group(1)}$attrs />';
    },
  );
  return _normalizeXmlEntities(out);
}

String _normalizeXmlEntities(String input) {
  final known = input.replaceAllMapped(
    RegExp(r'&(#[xX][0-9a-fA-F]+|#\d+|[a-zA-Z][a-zA-Z0-9]+);'),
    (match) {
      final body = match.group(1)!;
      if (body.startsWith('#')) return match.group(0)!;
      final lower = body.toLowerCase();
      if (const {'amp', 'lt', 'gt', 'quot', 'apos'}.contains(lower)) {
        return match.group(0)!;
      }
      final decoded = _namedEntity(lower);
      return decoded ?? '&amp;$body;';
    },
  );
  return known.replaceAllMapped(
    RegExp(r'&(?!(?:amp|lt|gt|quot|apos|#\d+|#[xX][0-9a-fA-F]+);)'),
    (_) => '&amp;',
  );
}

String? _rawAttr(String tag, String name) {
  final pattern = RegExp(
    '\\b${RegExp.escape(name)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(tag);
  if (match == null) return null;
  return match.group(1) ?? match.group(2) ?? match.group(3);
}

bool _isExternalUrl(String value) {
  final lower = value.toLowerCase();
  return lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('data:') ||
      lower.startsWith('mailto:') ||
      lower.startsWith('tel:') ||
      lower.startsWith('//');
}

String _tryDecodePath(String value) {
  if (!value.contains('%')) return value;
  try {
    return Uri.decodeComponent(value);
  } on Object {
    return value;
  }
}

String _decodeBasicEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(
    RegExp(r'&(#[xX][0-9a-fA-F]+|#\d+|[a-zA-Z][a-zA-Z0-9]+);'),
    (match) {
      final body = match.group(1)!;
      if (body.startsWith('#')) {
        final code = body.startsWith('#x') || body.startsWith('#X')
            ? int.tryParse(body.substring(2), radix: 16)
            : int.tryParse(body.substring(1));
        if (code != null && code > 0 && code <= 0x10ffff) {
          return String.fromCharCode(code);
        }
        return match.group(0)!;
      }
      final lower = body.toLowerCase();
      return switch (lower) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        _ => _namedEntity(lower) ?? match.group(0)!,
      };
    },
  );
}

String? _namedEntity(String lower) => switch (lower) {
  'nbsp' => '\u00a0',
  'ndash' => '–',
  'mdash' => '—',
  'hellip' => '…',
  'copy' => '©',
  'reg' => '®',
  'trade' => '™',
  'laquo' => '«',
  'raquo' => '»',
  'lsquo' => '‘',
  'rsquo' => '’',
  'ldquo' => '“',
  'rdquo' => '”',
  'bull' => '•',
  'middot' => '·',
  'times' => '×',
  'divide' => '÷',
  'deg' => '°',
  'plusmn' => '±',
  _ => null,
};

String _esc(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _isoSeconds(DateTime value) {
  final utc = value.toUtc();
  String two(int part) => part.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-'
      '${two(utc.day)}T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}Z';
}

const String _styleCss = '''
body {
  margin: 0.6em;
  line-height: 1.6;
}
h1, h2, h3, h4, h5, h6 {
  line-height: 1.25;
  margin: 1.2em 0 0.5em;
}
p {
  margin: 0.7em 0;
}
blockquote {
  margin: 0.8em 0;
  padding-left: 0.9em;
  border-left: 3px solid #ccc;
  color: #555;
}
pre {
  white-space: pre-wrap;
  word-wrap: break-word;
  background: #f6f6f6;
  padding: 0.8em;
  border-radius: 4px;
  font-family: monospace;
  font-size: 0.9em;
}
code {
  font-family: monospace;
  font-size: 0.92em;
}
table {
  border-collapse: collapse;
  margin: 0.8em 0;
  width: 100%;
}
th, td {
  border: 1px solid #ccc;
  padding: 0.35em 0.5em;
  text-align: left;
}
img {
  max-width: 100%;
  height: auto;
}
.missing-image {
  color: #888;
  font-style: italic;
}
.task-list-item {
  list-style-type: none;
}
body.cover {
  margin: 0;
  padding: 0;
  text-align: center;
}
body.cover img {
  max-width: 100%;
  max-height: 100%;
}
''';
