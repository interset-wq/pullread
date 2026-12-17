import 'dart:io';
import 'dart:isolate';

import '../notes/note_scanner.dart';
import '../utils/text_encoding.dart';
import 'markdown_source.dart' show slugifyHeading;
import 'toc.dart' show extractToc;

/// 一处本地链接/图片引用（已解析为仓库内相对路径）。
class LocalLink {
  const LocalLink({
    required this.target,
    required this.isImage,
    this.anchor = '',
  });

  /// 仓库内相对路径（`/` 分隔，已归一化 `./` `../`、去锚点、解码百分号）。
  final String target;

  /// true = 图片引用；false = 普通链接。
  final bool isImage;

  /// 链接锚点（`#` 之后、已做百分号解码）；无锚点或图片为空。
  final String anchor;
}

/// 一条断链记录。
class BrokenLink {
  const BrokenLink({
    required this.sourceRelativePath,
    required this.target,
    required this.isImage,
    this.anchor = '',
  });

  /// 引用所在文件（仓库内相对路径）。
  final String sourceRelativePath;

  /// 解析后的目标路径（不存在，或锚点在目标里不存在）。
  final String target;

  final bool isImage;

  /// 目标文件里缺失的锚点（不含 `#`）；空表示目标文件/图片本身不存在。
  final String anchor;

  /// 展示与复制用的完整目标（带 `#锚点`）。
  String get displayTarget => anchor.isEmpty ? target : '$target#$anchor';
}

/// 断链检查：只解析仓库内相对链接/图片，外部 URL、mailto 一律跳过；
/// 支持 Markdown reference-style 引用，并校验 Markdown 目标里的页内锚点。
///
/// 只读操作，不会修改任何文件；结果供仓库页「检查断链」展示。
class LinkChecker {
  /// 单文件大小上限：超大 md 跳过（日志/导出文件）。
  static const maxFileBytes = 2 * 1024 * 1024;

  static Future<List<BrokenLink>> check({
    required String repoRoot,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
  }) {
    return Isolate.run(
      () => checkSync(
        repoRoot: repoRoot,
        files: files,
        useDefaults: useDefaults,
        customRules: customRules,
      ),
    );
  }

  static List<BrokenLink> checkSync({
    required String repoRoot,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
  }) {
    final notes =
        files ??
        NoteScanner(
          useDefaults: useDefaults,
          customRules: customRules,
        ).scan(repoRoot);
    final broken = <BrokenLink>[];
    final anchorCache = <String, Set<String>?>{};
    for (final note in notes) {
      if (!_isMarkdown(note.extension)) continue;
      final String text;
      try {
        if (File(note.absolutePath).lengthSync() > maxFileBytes) continue;
        text = decodeTextBytes(File(note.absolutePath).readAsBytesSync());
      } on Object {
        continue;
      }
      Set<String>? selfAnchors;
      for (final link in extractLocalLinks(
        text,
        sourceRelativePath: note.relativePath,
      )) {
        if (link.target.isEmpty) continue;
        final path =
            '$repoRoot${Platform.pathSeparator}'
            '${link.target.replaceAll('/', Platform.pathSeparator)}';
        final isDir = Directory(path).existsSync();
        final isFile = !isDir && File(path).existsSync();
        if (!isDir && !isFile) {
          broken.add(
            BrokenLink(
              sourceRelativePath: note.relativePath,
              target: link.target,
              isImage: link.isImage,
              anchor: link.anchor,
            ),
          );
          continue;
        }
        if (isDir || link.isImage || link.anchor.isEmpty) continue;
        if (!_isMarkdown(_extensionOf(link.target))) continue;
        final Set<String>? anchors;
        if (link.target == note.relativePath) {
          anchors = selfAnchors ??= _extractAnchors(text);
        } else {
          anchors = _fileAnchors(path, anchorCache);
        }
        if (anchors != null &&
            !anchors.contains(_normalizeAnchor(link.anchor))) {
          broken.add(
            BrokenLink(
              sourceRelativePath: note.relativePath,
              target: link.target,
              isImage: link.isImage,
              anchor: link.anchor,
            ),
          );
        }
      }
    }
    broken.sort((a, b) {
      final byFile = a.sourceRelativePath.compareTo(b.sourceRelativePath);
      if (byFile != 0) return byFile;
      final byTarget = a.target.compareTo(b.target);
      return byTarget != 0 ? byTarget : a.anchor.compareTo(b.anchor);
    });
    return broken;
  }

  static bool _isMarkdown(String ext) =>
      ext == '.md' || ext == '.markdown' || ext == '.mdx';

  static String _extensionOf(String path) {
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    if (dot <= slash) return '';
    return path.substring(dot).toLowerCase();
  }

  static Set<String>? _fileAnchors(
    String absolutePath,
    Map<String, Set<String>?> cache,
  ) {
    if (cache.containsKey(absolutePath)) return cache[absolutePath];
    Set<String>? anchors;
    try {
      final file = File(absolutePath);
      if (file.lengthSync() <= maxFileBytes) {
        anchors = _extractAnchors(decodeTextBytes(file.readAsBytesSync()));
      }
    } on Object {
      anchors = null;
    }
    cache[absolutePath] = anchors;
    return anchors;
  }

  static Set<String> _extractAnchors(String markdown) {
    final anchors = <String>{};
    void add(String id) {
      final trimmed = id.trim();
      if (trimmed.isEmpty) return;
      anchors.add(trimmed);
      anchors.add(_normalizeAnchor(trimmed));
    }

    final visible = markdown.replaceAll(_fence, '').replaceAll(_inlineCode, '');
    for (final m in _htmlId.allMatches(visible)) {
      add(m.group(1)!);
    }
    for (final m in _htmlAnchorName.allMatches(visible)) {
      add(m.group(1)!);
    }

    final nativeCounts = <String, int>{};
    final webCounts = <String, int>{};
    for (final entry in extractToc(markdown)) {
      final plain = _plainHeadingText(entry.text);
      final nativeBase = slugifyHeading(plain);
      if (nativeBase.isNotEmpty) {
        add(_uniqueSlug(nativeBase, nativeCounts));
      }
      add(_uniqueSlug(_webSlugify(plain), webCounts));
    }
    return anchors;
  }

  static String _uniqueSlug(String base, Map<String, int> counts) {
    final count = counts[base] ?? 0;
    counts[base] = count + 1;
    return count == 0 ? base : '$base-$count';
  }

  /// 与 Web 前端 `reader.js` 的 `slugify` 保持一致。
  static String _webSlugify(String text) {
    final s = text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\u00c0-\uffff\s_-]'), '')
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
    return s.isEmpty ? 'section' : s;
  }

  static final _inlineImageText = RegExp(r'!\[([^\]]*)\]\([^)]*\)');
  static final _inlineLinkText = RegExp(r'(?<!!)\[([^\]]*)\]\([^)]*\)');
  static final _htmlTag = RegExp(r'<[^>]+>');

  static String _plainHeadingText(String raw) {
    var text = raw
        .replaceAllMapped(_inlineImageText, (m) => m.group(1) ?? '')
        .replaceAllMapped(_inlineLinkText, (m) => m.group(1) ?? '')
        .replaceAll(_htmlTag, '')
        .replaceAll('`', '')
        .replaceAll('*', '')
        .replaceAll('~~', '');
    return text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ');
  }

  static String _normalizeAnchor(String anchor) {
    var value = _decode(anchor).trim();
    if (value.startsWith('#')) value = value.substring(1).trim();
    return value.toLowerCase();
  }

  static final _image = RegExp(
    r'!\[[^\]]*\]\(\s*([^)\s]+?)(?:\s+"[^"]*")?\s*\)',
  );
  static final _link = RegExp(
    r'(?<!!)\[[^\]]*\]\(\s*([^)\s]+?)(?:\s+"[^"]*")?\s*\)',
  );
  static final _htmlImg = RegExp(
    r'''<img[^>]*\ssrc\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _htmlA = RegExp(
    r'''<a[^>]*\shref\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _htmlId = RegExp(
    r'''(?:^|[\s<])id\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
    multiLine: true,
  );
  static final _htmlAnchorName = RegExp(
    r'''<a\b[^>]*\sname\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _fence = RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~');
  static final _inlineCode = RegExp(r'`[^`\n]*`');
  static final _refImage = RegExp(r'!\[([^\]]*)\]\[([^\]]*)\]');
  static final _refLink = RegExp(r'(?<!!)\[([^\]]*)\]\[([^\]]*)\]');
  static final _shortcutImage = RegExp(r'!\[([^\]\n]+)\](?![(\[:])');
  static final _shortcutLink = RegExp(r'(?<!!)\[([^\]\n]+)\](?![(\[:])');
  static final _referenceDefinition = RegExp(
    r'''^[ \t]{0,3}\[([^\]\n]+)\]:[ \t]*(?:<([^>\n]+)>|(\S+))(?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'|\([^)\n]*\)))?[ \t]*\r?$''',
    multiLine: true,
  );

  static ({Map<String, String> defs, String stripped}) _parseReferences(
    String text,
  ) {
    final defs = <String, String>{};
    final buf = StringBuffer();
    var last = 0;
    for (final m in _referenceDefinition.allMatches(text)) {
      buf.write(text.substring(last, m.start));
      final label = _normalizeLabel(m.group(1)!);
      final dest = (m.group(2) ?? m.group(3) ?? '').trim();
      if (label.isNotEmpty && dest.isNotEmpty) {
        defs.putIfAbsent(label, () => dest);
      }
      // 用等长空白遮住定义行，保持其余内容的偏移不变。
      buf.write(m.group(0)!.replaceAll(RegExp(r'[^\r\n]'), ' '));
      last = m.end;
    }
    buf.write(text.substring(last));
    return (defs: defs, stripped: buf.toString());
  }

  static String _normalizeLabel(String label) =>
      label.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  /// 提取 Markdown 文本里的本地链接（顺序：按出现位置）。
  ///
  /// [sourceRelativePath] 是这段 Markdown 自身在仓库内的相对路径——
  /// 相对链接要基于它所在目录解析。代码块/行内代码里的「链接」不算。
  static List<LocalLink> extractLocalLinks(
    String markdown, {
    String sourceRelativePath = '',
  }) {
    final base = markdown.replaceAll(_fence, '').replaceAll(_inlineCode, '');
    final parsed = _parseReferences(base);
    final text = parsed.stripped;
    final defs = parsed.defs;
    final found = <({int at, LocalLink link})>[];
    final spans = <({int start, int end})>[];

    bool overlaps(int start, int end) =>
        spans.any((span) => start < span.end && end > span.start);

    void takeHref(
      String rawHref,
      int at, {
      required bool isImage,
      required int spanStart,
      required int spanEnd,
    }) {
      if (overlaps(spanStart, spanEnd)) return;
      spans.add((start: spanStart, end: spanEnd));
      final link = _localLinkFromHref(
        rawHref,
        fromFile: sourceRelativePath,
        isImage: isImage,
      );
      if (link == null) return;
      found.add((at: at, link: link));
    }

    void takeInline(RegExp re, bool isImage) {
      for (final m in re.allMatches(text)) {
        takeHref(
          m.group(1)!,
          m.start,
          isImage: isImage,
          spanStart: m.start,
          spanEnd: m.end,
        );
      }
    }

    void takeReference(RegExp re, bool isImage) {
      for (final m in re.allMatches(text)) {
        if (overlaps(m.start, m.end)) continue;
        spans.add((start: m.start, end: m.end));
        final rawLabel = m.group(2)!.trim().isEmpty ? m.group(1)! : m.group(2)!;
        final href = defs[_normalizeLabel(rawLabel)];
        if (href == null) continue;
        final link = _localLinkFromHref(
          href,
          fromFile: sourceRelativePath,
          isImage: isImage,
        );
        if (link == null) continue;
        found.add((at: m.start, link: link));
      }
    }

    void takeShortcut(RegExp re, bool isImage) {
      for (final m in re.allMatches(text)) {
        if (overlaps(m.start, m.end)) continue;
        final href = defs[_normalizeLabel(m.group(1)!)];
        if (href == null) continue;
        takeHref(
          href,
          m.start,
          isImage: isImage,
          spanStart: m.start,
          spanEnd: m.end,
        );
      }
    }

    takeReference(_refImage, true);
    takeReference(_refLink, false);
    takeInline(_image, true);
    takeInline(_htmlImg, true);
    takeInline(_link, false);
    takeInline(_htmlA, false);
    takeShortcut(_shortcutImage, true);
    takeShortcut(_shortcutLink, false);
    found.sort((a, b) => a.at.compareTo(b.at));
    return [for (final f in found) f.link];
  }

  static LocalLink? _localLinkFromHref(
    String rawHref, {
    required String fromFile,
    required bool isImage,
  }) {
    var href = rawHref.trim();
    if (href.startsWith('<') && href.endsWith('>') && href.length > 2) {
      href = href.substring(1, href.length - 1).trim();
    }
    if (href.isEmpty) return null;
    final lower = href.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('//') ||
        lower.startsWith('mailto:') ||
        lower.startsWith('tel:') ||
        lower.startsWith('data:')) {
      return null;
    }
    var anchor = '';
    final hash = href.indexOf('#');
    if (hash >= 0) {
      anchor = _decode(href.substring(hash + 1)).trim();
      href = href.substring(0, hash);
    }
    final query = href.indexOf('?');
    if (query >= 0) href = href.substring(0, query);
    if (href.isEmpty) {
      if (anchor.isEmpty) return null;
      return LocalLink(
        target: fromFile,
        isImage: isImage,
        anchor: isImage ? '' : anchor,
      );
    }
    final target = resolveTarget(href, fromFile: fromFile);
    if (target == null) return null;
    return LocalLink(
      target: target,
      isImage: isImage,
      anchor: isImage ? '' : anchor,
    );
  }

  /// 把引用地址解析成仓库内相对路径：
  /// - 外部 URL / 锚点 / mailto / 空 → null（不检查）
  /// - 以 `/` 开头 → 相对仓库根
  /// - 否则相对 [fromFile] 所在目录（`..` 逐级回退，不会越过仓库根）
  static String? resolveTarget(String rawHref, {String fromFile = ''}) {
    var href = rawHref.trim();
    if (href.isEmpty) return null;
    final lower = href.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('//') ||
        lower.startsWith('mailto:') ||
        lower.startsWith('tel:') ||
        lower.startsWith('data:') ||
        href.startsWith('#')) {
      return null;
    }
    final hash = href.indexOf('#');
    if (hash >= 0) href = href.substring(0, hash);
    final query = href.indexOf('?');
    if (query >= 0) href = href.substring(0, query);
    if (href.isEmpty) return null;
    href = _decode(href);
    final fromRoot = href.startsWith('/');
    final out = <String>[];
    if (!fromRoot && fromFile.contains('/')) {
      out.addAll(
        fromFile
            .substring(0, fromFile.lastIndexOf('/'))
            .split('/')
            .where((s) => s.isNotEmpty),
      );
    }
    for (final seg in href.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (out.isNotEmpty) out.removeLast();
        continue;
      }
      out.add(seg);
    }
    return out.join('/');
  }

  /// 与 markdown 渲染一致：CommonMark 会把中文文件名百分号编码，需要还原。
  static String _decode(String src) {
    if (!src.contains('%')) return src;
    try {
      return Uri.decodeFull(src);
    } on Object {
      return src;
    }
  }
}
