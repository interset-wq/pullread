/// Source-level front-matter tag editing for the Markdown editor.
library;

/// Return [markdown] with its front-matter tags replaced by [tags].
///
/// Other fields, the body and the original line-ending style are preserved.
/// An empty [tags] list removes the tag fields; an otherwise empty front
/// matter block is removed entirely.
String setFrontMatterTags(String markdown, Iterable<String> tags) {
  final cleaned = <String>[];
  final seen = <String>{};
  for (final raw in tags) {
    var tag = raw.trim();
    while (tag.startsWith('#')) {
      tag = tag.substring(1).trim();
    }
    if (tag.isEmpty || !seen.add(tag)) continue;
    cleaned.add(tag);
  }

  final eol = markdown.contains('\r\n') ? '\r\n' : '\n';
  final hasBom = markdown.startsWith('\uFEFF');
  final withoutBom = hasBom ? markdown.substring(1) : markdown;
  final normalized = withoutBom.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');

  var close = -1;
  if (lines.isNotEmpty && lines.first.trim() == '---') {
    for (var i = 1; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed == '---' || trimmed == '...') {
        close = i;
        break;
      }
    }
  }
  if (close == -1) {
    if (cleaned.isEmpty) return markdown;
    final block = '---${eol}tags: ${_flowList(cleaned)}$eol---$eol';
    return '${hasBom ? '\uFEFF' : ''}$block$withoutBom';
  }

  final inner = <String>[];
  var insertAt = -1;
  var i = 1;
  while (i < close) {
    final line = lines[i];
    final key = _topLevelKey(line);
    if (key == 'tags' || key == 'tag') {
      if (insertAt < 0) insertAt = inner.length;
      i++;
      while (i < close) {
        final next = lines[i];
        final trimmed = next.trim();
        final nextKey = _topLevelKey(next);
        if (nextKey != null) break;
        if (trimmed.isEmpty ||
            next.startsWith(' ') ||
            next.startsWith('\t') ||
            trimmed.startsWith('-')) {
          i++;
          continue;
        }
        break;
      }
      continue;
    }
    inner.add(line);
    i++;
  }

  final hasFields = inner.any((line) {
    final trimmed = line.trim();
    return trimmed.isNotEmpty && !trimmed.startsWith('#');
  });
  if (cleaned.isEmpty && !hasFields) {
    final rest = lines.sublist(close + 1).join(eol);
    final body = close + 1 < lines.length ? rest : '';
    if (body.isEmpty) return hasBom ? '\uFEFF' : '';
    return '${hasBom ? '\uFEFF' : ''}$body';
  }

  final tagLine = cleaned.isEmpty ? null : 'tags: ${_flowList(cleaned)}';
  if (tagLine != null) {
    if (insertAt < 0 || insertAt > inner.length) {
      inner.add(tagLine);
    } else {
      inner.insert(insertAt, tagLine);
    }
  }
  final outLines = <String>[
    lines.first,
    ...inner,
    lines[close],
    ...lines.sublist(close + 1),
  ];
  return '${hasBom ? '\uFEFF' : ''}${outLines.join(eol)}';
}

String? _topLevelKey(String line) {
  if (line.isEmpty) return null;
  if (line.startsWith(' ') || line.startsWith('\t') || line.startsWith('-')) {
    return null;
  }
  final idx = line.indexOf(':');
  if (idx <= 0) return null;
  return line.substring(0, idx).trim().toLowerCase();
}

String _flowList(List<String> tags) => '[${tags.map(_yamlScalar).join(', ')}]';

String _yamlScalar(String tag) {
  final needsQuote = RegExp(r'''[\[\]{},，:#"']|^\s|\s$''').hasMatch(tag);
  if (!needsQuote) return tag;
  if (!tag.contains('"')) return '"${tag.replaceAll(r'\', r'\\')}"';
  if (!tag.contains("'")) return "'$tag'";
  return tag;
}
