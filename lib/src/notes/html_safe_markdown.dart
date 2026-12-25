/// Converts a safe subset of notebook HTML outputs to Markdown.
///
/// Scripts, styles, embedded frames, forms and event handlers are discarded
/// before rendering. Only semantic content (headings, paragraphs, emphasis,
/// inline/preformatted code, safe links, lists and blockquotes) is kept, and
/// text is Markdown-escaped so HTML cannot inject new Markdown/HTML blocks.
/// Returns `null` when nothing safe and meaningful remains, letting callers
/// show their existing unsupported-output placeholder.
String? htmlOutputToMarkdown(String html) {
  if (html.trim().isEmpty) return null;
  if (html.length > 256 * 1024) return null;
  final cleaned = html
      .replaceAll(
        RegExp(
          r'''<!--[\s\S]*?-->|<(script|style|noscript|template|iframe|object|embed|svg|canvas|audio|video|form|button|select|textarea|head|title)\b[^>]*>[\s\S]*?</\1\s*>''',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(
        RegExp(
          r'''<(script|style|noscript|template|iframe|object|embed|svg|canvas|audio|video|form|button|select|textarea|head|title)\b[^>]*/>''',
          caseSensitive: false,
        ),
        '',
      );
  final parser = _HtmlParser();
  final root = parser.parse(cleaned);
  if (!parser.hasSemanticTag) return null;
  final markdown = _Renderer().renderBlocks(root.children).trim();
  return markdown.isEmpty ? null : markdown;
}

const _skipTags = {
  'script',
  'style',
  'noscript',
  'template',
  'iframe',
  'object',
  'embed',
  'form',
  'input',
  'button',
  'select',
  'textarea',
  'svg',
  'canvas',
  'audio',
  'video',
  'link',
  'meta',
  'head',
  'title',
  'img',
};

const _voidTags = {
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

const _semanticTags = {
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'p',
  'ul',
  'ol',
  'li',
  'blockquote',
  'pre',
  'strong',
  'b',
  'em',
  'i',
  'code',
  'a',
  'del',
  's',
  'br',
  'hr',
};

const _blockTags = {
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'p',
  'ul',
  'ol',
  'blockquote',
  'pre',
  'div',
  'section',
  'article',
  'header',
  'footer',
  'main',
  'aside',
  'figure',
  'figcaption',
  'hr',
  'table',
  'thead',
  'tbody',
  'tfoot',
  'tr',
};

sealed class _Node {}

class _TextNode extends _Node {
  _TextNode(this.text);
  final String text;
}

class _ElementNode extends _Node {
  _ElementNode(this.tag, this.attrs);
  final String tag;
  final Map<String, String> attrs;
  final List<_Node> children = [];
}

class _HtmlParser {
  bool hasSemanticTag = false;

  _ElementNode parse(String html) {
    final root = _ElementNode('#root', const {});
    final stack = <_ElementNode>[root];
    final tagPattern = RegExp(
      r'''<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9:-]*)((?:"[^"]*"|'[^']*'|[^'">])*)>''',
      caseSensitive: false,
    );
    var cursor = 0;
    for (final match in tagPattern.allMatches(html)) {
      if (match.start > cursor) {
        _appendText(stack.last, html.substring(cursor, match.start));
      }
      cursor = match.end;
      final closing = match.group(1) == '/';
      final tag = match.group(2)!.toLowerCase();
      final rawAttrs = match.group(3) ?? '';
      if (_skipTags.contains(tag)) continue;
      if (closing) {
        var index = stack.length - 1;
        while (index > 0 && stack[index].tag != tag) {
          index--;
        }
        if (index > 0) {
          stack.removeRange(index, stack.length);
        }
        continue;
      }
      if (_semanticTags.contains(tag)) hasSemanticTag = true;
      final node = _ElementNode(tag, _parseAttrs(rawAttrs));
      stack.last.children.add(node);
      final selfClosing =
          rawAttrs.trimRight().endsWith('/') || _voidTags.contains(tag);
      if (!selfClosing) stack.add(node);
    }
    if (cursor < html.length) {
      _appendText(stack.last, html.substring(cursor));
    }
    return root;
  }

  void _appendText(_ElementNode parent, String raw) {
    if (raw.isEmpty) return;
    final last = parent.children.isEmpty ? null : parent.children.last;
    if (last is _TextNode) {
      parent.children[parent.children.length - 1] = _TextNode(last.text + raw);
    } else {
      parent.children.add(_TextNode(raw));
    }
  }

  Map<String, String> _parseAttrs(String raw) {
    if (raw.trim().isEmpty) return const {};
    final attrs = <String, String>{};
    final pattern = RegExp(
      r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?''',
    );
    for (final match in pattern.allMatches(raw)) {
      final name = match.group(1)!.toLowerCase();
      final value = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      attrs[name] = value;
    }
    return attrs;
  }
}

class _Renderer {
  String renderBlocks(List<_Node> nodes) {
    final blocks = <String>[];
    final inline = StringBuffer();
    void flushInline() {
      final text = _cleanInline(inline.toString());
      if (text.isNotEmpty) blocks.add(text);
      inline.clear();
    }

    for (final node in nodes) {
      if (node is _ElementNode && _blockTags.contains(node.tag)) {
        flushInline();
        final block = _renderBlock(node).trim();
        if (block.isNotEmpty) blocks.add(block);
      } else {
        inline.write(_renderInline(node));
      }
    }
    flushInline();
    return blocks.join('\n\n');
  }

  String _renderBlock(_ElementNode node) {
    final tag = node.tag;
    if (tag == 'hr') return '---';
    if (tag == 'pre') return _renderPre(node);
    if (tag == 'blockquote') {
      final inner = renderBlocks(node.children).trim();
      if (inner.isEmpty) return '';
      return inner.split('\n').map((line) => '> $line').join('\n');
    }
    if (tag == 'ul' || tag == 'ol') return _renderList(node);
    if (tag.length == 2 && tag[0] == 'h') {
      final level = int.tryParse(tag.substring(1));
      if (level != null && level >= 1 && level <= 6) {
        final text = _cleanInline(_renderInlineChildren(node));
        return text.isEmpty ? '' : '${'#' * level} $text';
      }
    }
    if (tag == 'p') return _cleanInline(_renderInlineChildren(node));
    if (tag == 'div' ||
        tag == 'section' ||
        tag == 'article' ||
        tag == 'header' ||
        tag == 'footer' ||
        tag == 'main' ||
        tag == 'aside' ||
        tag == 'figure' ||
        tag == 'figcaption') {
      final blocks = renderBlocks(node.children).trim();
      return blocks.isNotEmpty
          ? blocks
          : _cleanInline(_renderInlineChildren(node));
    }
    if (tag == 'table' ||
        tag == 'thead' ||
        tag == 'tbody' ||
        tag == 'tfoot' ||
        tag == 'tr') {
      return renderBlocks(node.children);
    }
    return renderBlocks(node.children);
  }

  String _renderList(_ElementNode node) {
    final ordered = node.tag == 'ol';
    var index = 0;
    final lines = <String>[];
    for (final child in node.children) {
      if (child is! _ElementNode || child.tag != 'li') continue;
      index++;
      final nested = <String>[];
      final inlineNodes = <_Node>[];
      for (final item in child.children) {
        if (item is _ElementNode && (item.tag == 'ul' || item.tag == 'ol')) {
          nested.add(_renderList(item));
        } else {
          inlineNodes.add(item);
        }
      }
      final head = _cleanInline(_renderInlineNodes(inlineNodes));
      final prefix = ordered ? '$index. ' : '- ';
      if (head.isNotEmpty) {
        final headLines = head.split('\n');
        lines.add('$prefix${headLines.first}');
        for (final line in headLines.skip(1)) {
          lines.add('  $line');
        }
      }
      for (final list in nested) {
        for (final line in list.split('\n')) {
          lines.add(head.isEmpty ? '$prefix$line' : '  $line');
        }
      }
    }
    return lines.join('\n');
  }

  String _renderPre(_ElementNode node) {
    final text = _textContent(node).replaceFirst(RegExp(r'^\r?\n'), '');
    if (text.trim().isEmpty) return '';
    var fence = '```';
    while (text.contains(fence)) {
      fence = '`$fence';
    }
    final body = text.endsWith('\n') ? text : '$text\n';
    return '$fence\n$body$fence';
  }

  String _renderInlineChildren(_ElementNode node) =>
      _renderInlineNodes(node.children);

  String _renderInlineNodes(Iterable<_Node> nodes) =>
      nodes.map(_renderInline).join();

  String _renderInline(_Node node) {
    if (node is _TextNode) {
      return _escapeMarkdown(_decodeEntities(node.text))
          .replaceAll(RegExp(r'\s+'), ' ');
    }
    final element = node as _ElementNode;
    final tag = element.tag;
    if (_skipTags.contains(tag) || tag == 'img') return '';
    if (tag == 'br') return '\x00';
    if (tag == 'strong' || tag == 'b') {
      return _wrapInline(element, '**');
    }
    if (tag == 'em' || tag == 'i') {
      return _wrapInline(element, '*');
    }
    if (tag == 'del' || tag == 's') {
      return _wrapInline(element, '~~');
    }
    if (tag == 'code') {
      final content = _textContent(element).replaceAll('\n', ' ');
      if (content.isEmpty) return '';
      var ticks = '`';
      while (content.contains(ticks)) {
        ticks = '`$ticks';
      }
      final pad = content.startsWith('`') || content.endsWith('`') ? ' ' : '';
      return '$ticks$pad$content$pad$ticks';
    }
    if (tag == 'a') {
      final text = _renderInlineChildren(element);
      final href = _safeHref(element.attrs['href']);
      if (href == null || text.trim().isEmpty) return text;
      return '[$text]($href)';
    }
    if (_blockTags.contains(tag)) {
      final blocks = renderBlocks(element.children).trim();
      return blocks.isNotEmpty ? '\x00$blocks\x00' : '';
    }
    return _renderInlineChildren(element);
  }

  String _wrapInline(_ElementNode node, String marker) {
    final inner = _renderInlineChildren(node).trim();
    if (inner.isEmpty) return '';
    return '$marker$inner$marker';
  }

  String _cleanInline(String raw) {
    final parts = raw
        .split('\x00')
        .map((part) => part.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((part) => part.isNotEmpty)
        .toList();
    return parts.join('  \n');
  }

  String _textContent(_Node node) {
    if (node is _TextNode) return _decodeEntities(node.text);
    final element = node as _ElementNode;
    if (_skipTags.contains(element.tag) ||
        element.tag == 'script' ||
        element.tag == 'style') {
      return '';
    }
    final buffer = StringBuffer();
    for (final child in element.children) {
      if (child is _ElementNode && child.tag == 'br') {
        buffer.write('\n');
      } else {
        buffer.write(_textContent(child));
      }
    }
    return buffer.toString();
  }
}

String _escapeMarkdown(String text) => text.replaceAllMapped(
  RegExp(r'[\\`*_\[\]<>#]'),
  (match) => '\\${match[0]}',
);

String? _safeHref(String? raw) {
  if (raw == null) return null;
  final decoded = _decodeEntities(raw).trim();
  if (decoded.isEmpty) return null;
  final uri = Uri.tryParse(decoded);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https' && scheme != 'mailto') {
    return null;
  }
  if ((scheme == 'http' || scheme == 'https') && uri.host.isEmpty) return null;
  return decoded
      .replaceAll(' ', '%20')
      .replaceAll('(', '%28')
      .replaceAll(')', '%29');
}

String _decodeEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (
    match,
  ) {
    final body = match.group(1)!;
    if (body.startsWith('#x') || body.startsWith('#X')) {
      final code = int.tryParse(body.substring(2), radix: 16);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match[0]!;
    }
    if (body.startsWith('#')) {
      final code = int.tryParse(body.substring(1));
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match[0]!;
    }
    return switch (body.toLowerCase()) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => ' ',
      'ndash' => '–',
      'mdash' => '—',
      'hellip' => '…',
      'copy' => '©',
      'reg' => '®',
      _ => match[0]!,
    };
  });
}
