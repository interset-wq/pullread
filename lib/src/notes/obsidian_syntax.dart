/// Obsidian 风格语法预处理：`[[笔记]]`、`![[图片]]` 与行内 `#标签`。
///
/// 只在渲染前转换内存里的正文（Raw 视图、编辑器、磁盘源码保持原样）：
/// - `[[note]]` / `[[note|别名]]` / `[[note#标题]]` → 标准 Markdown 链接，
///   目标相对当前笔记目录（`/` 开头相对仓库根），省略扩展名时补 `.md`；
/// - `![[image.png]]` / `![[image.png|替代文字]]` → 标准 Markdown 图片；
/// - 行内 `#标签` → 指向 `pullread-tag:` 的链接，点击打开标签页。
///
/// 围栏代码块、行内代码、HTML `<pre>` 与转义的 `\[[` 原样保留。
library;

import 'markdown_source.dart' show slugifyHeading;

const _imageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.svg',
  '.avif',
  '.bmp',
  '.ico',
};

final _wikiRegExp = RegExp(r'(!?)\[\[([^\[\]\n]+?)\]\]');
final _tagBodyRegExp = RegExp(r'^#([\p{L}\p{N}_/-]+)', unicode: true);
final _hasLetterRegExp = RegExp(r'\p{L}', unicode: true);
final _dimensionRegExp = RegExp(r'^\d+(?:x\d+)?$');
final _fenceOpenRegExp = RegExp(r'^(`{3,}|~{3,})');
final _preOpenRegExp = RegExp(r'<pre\b', caseSensitive: false);
final _preCloseRegExp = RegExp(r'</pre\s*>', caseSensitive: false);

/// 转换正文中的 Obsidian 语法；没有匹配时原样返回。
String transformObsidianSyntax(String markdown) {
  if (!markdown.contains('[[') && !markdown.contains('#')) {
    return markdown;
  }
  return _mapOutsideCode(
    markdown,
    (line) => _mapInlineSegments(line, _transformPlain),
  );
}

/// 提取正文中的行内 `#标签`（去重、按出现顺序；跳过代码块与行内代码）。
List<String> extractInlineTags(String markdown) {
  if (!markdown.contains('#')) return const [];
  final tags = <String>{};
  _mapOutsideCode(
    markdown,
    (line) => _mapInlineSegments(line, (text) {
      _replaceInlineTags(text, tags.add);
      return text;
    }),
  );
  return tags.toList(growable: false);
}

String _transformPlain(String text) {
  if (!text.contains('[[')) return _replaceInlineTags(text);
  final linked = text.replaceAllMapped(_wikiRegExp, (m) {
    if (m.start > 0 && text.codeUnitAt(m.start - 1) == 0x5C) {
      return m.group(0)!;
    }
    return _replaceWiki(m.group(1) == '!', m.group(2)!) ?? m.group(0)!;
  });
  return _replaceInlineTags(linked);
}

String? _replaceWiki(bool isEmbed, String inner) {
  final raw = inner.trim();
  if (raw.isEmpty) return null;
  final pipe = raw.indexOf('|');
  final target = (pipe >= 0 ? raw.substring(0, pipe) : raw).trim();
  final alias = (pipe >= 0 ? raw.substring(pipe + 1) : '').trim();
  if (target.isEmpty) return null;
  final hash = target.indexOf('#');
  final pathPart = (hash >= 0 ? target.substring(0, hash) : target).trim();
  final section = (hash >= 0 ? target.substring(hash + 1) : '').trim();

  if (isEmbed) {
    if (pathPart.isEmpty) return null;
    final ext = _extension(pathPart);
    if (!_imageExtensions.contains(ext)) return null;
    final alt = alias.isNotEmpty && !_dimensionRegExp.hasMatch(alias)
        ? alias
        : pathPart;
    return '![${_escapeLinkText(alt)}](${_encodeLinkPath(pathPart)})';
  }

  if (pathPart.isEmpty) {
    if (section.isEmpty) return null;
    final label = alias.isNotEmpty ? alias : section;
    return '[${_escapeLinkText(label)}](#${slugifyHeading(section)})';
  }
  var rel = pathPart;
  if (!_hasExtension(rel)) rel = '$rel.md';
  final anchor = section.isEmpty ? '' : '#${slugifyHeading(section)}';
  final label = alias.isNotEmpty
      ? alias
      : (section.isEmpty ? pathPart : '$pathPart > $section');
  return '[${_escapeLinkText(label)}](${_encodeLinkPath(rel)}$anchor)';
}

String _replaceInlineTags(String text, [void Function(String tag)? onTag]) {
  if (!text.contains('#')) return text;
  final out = StringBuffer();
  var cursor = 0;
  var i = 0;
  while (i < text.length) {
    if (text.codeUnitAt(i) == 0x23 &&
        (i == 0 || _isTagBoundary(text.codeUnitAt(i - 1)))) {
      final match = _tagBodyRegExp.firstMatch(text.substring(i));
      if (match != null) {
        final rawTag = match.group(1)!;
        var tag = rawTag;
        while (tag.endsWith('/') || tag.endsWith('-')) {
          tag = tag.substring(0, tag.length - 1);
        }
        if (tag.isNotEmpty && _hasLetterRegExp.hasMatch(tag)) {
          out
            ..write(text.substring(cursor, i))
            ..write('[#$tag](pullread-tag:${Uri.encodeComponent(tag)})');
          onTag?.call(tag);
          i += 1 + rawTag.length;
          cursor = i;
          continue;
        }
      }
    }
    i++;
  }
  if (cursor == 0) return text;
  out.write(text.substring(cursor));
  return out.toString();
}

bool _isTagBoundary(int c) =>
    c == 0x20 || c == 0x09 || c == 0x3000 || c == 0x0A || c == 0x0D;

bool _hasExtension(String path) {
  final base = path.split('/').last;
  final dot = base.lastIndexOf('.');
  return dot > 0 && dot < base.length - 1;
}

String _extension(String path) {
  final base = path.split('/').last;
  final dot = base.lastIndexOf('.');
  return dot > 0 ? base.substring(dot).toLowerCase() : '';
}

String _encodeLinkPath(String path) =>
    path.split('/').map((segment) => Uri.encodeComponent(segment)).join('/');

String _escapeLinkText(String text) =>
    text.replaceAll('\\', '\\\\').replaceAll('[', '\\[').replaceAll(']', '\\]');

/// 按行跳过围栏代码块与 HTML `<pre>`，其余行交给 [transformLine]。
String _mapOutsideCode(
  String markdown,
  String Function(String line) transformLine,
) {
  final lines = markdown.split('\n');
  final out = <String>[];
  String? fenceChar;
  var fenceLen = 0;
  var inPre = false;
  for (final line in lines) {
    if (fenceChar == null && !inPre) {
      final trimmed = line.trimLeft();
      final open = _fenceOpenRegExp.firstMatch(trimmed);
      if (open != null) {
        final marker = open.group(1)!;
        fenceChar = marker[0];
        fenceLen = marker.length;
        out.add(line);
        continue;
      }
      if (_preOpenRegExp.hasMatch(trimmed)) {
        inPre = !_preCloseRegExp.hasMatch(trimmed);
        out.add(line);
        continue;
      }
      out.add(transformLine(line));
      continue;
    }
    if (fenceChar != null) {
      final trimmed = line.trimLeft();
      final marker = trimmed.replaceFirst(RegExp(r'\s+$'), '');
      if (marker.length >= fenceLen &&
          marker.split('').every((ch) => ch == fenceChar)) {
        fenceChar = null;
        fenceLen = 0;
      }
      out.add(line);
      continue;
    }
    if (_preCloseRegExp.hasMatch(line)) inPre = false;
    out.add(line);
  }
  return out.join('\n');
}

/// 对一行里不在行内代码中的片段应用 [transform]。
String _mapInlineSegments(String line, String Function(String text) transform) {
  if (!line.contains('`')) return transform(line);
  final out = StringBuffer();
  var i = 0;
  var plainStart = 0;
  while (i < line.length) {
    if (line.codeUnitAt(i) != 0x60) {
      i++;
      continue;
    }
    var ticks = 0;
    while (i + ticks < line.length && line.codeUnitAt(i + ticks) == 0x60) {
      ticks++;
    }
    var search = i + ticks;
    var close = -1;
    while (search < line.length) {
      final next = line.indexOf('`', search);
      if (next < 0) break;
      var run = 0;
      while (next + run < line.length && line.codeUnitAt(next + run) == 0x60) {
        run++;
      }
      if (run == ticks) {
        close = next;
        break;
      }
      search = next + run;
    }
    if (close < 0) {
      i += ticks;
      continue;
    }
    out
      ..write(transform(line.substring(plainStart, i)))
      ..write(line.substring(i, close + ticks));
    i = close + ticks;
    plainStart = i;
  }
  out.write(transform(line.substring(plainStart)));
  return out.toString();
}
