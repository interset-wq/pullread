import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Audit: user-facing Dart/JS sources must not add new hardcoded Chinese
/// literals. Localized copy lives in `lib/src/i18n/`; the settings search
/// catalog is intentionally bilingual; the legacy native reader pane is
/// excluded until it is removed before 3.0.
void main() {
  test('no hardcoded CJK display literals in Dart sources', () {
    final violations = <String>[];
    for (final entity in Directory('lib/src').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.startsWith('lib/src/i18n/')) continue;
      if (path == 'lib/src/ui/settings/settings_search.dart') continue;
      if (path == 'lib/src/ui/reader/reader_pane.dart') continue;
      if (path == 'lib/src/ui/reader/reader_pane_blocks.dart') continue;
      final source = entity.readAsStringSync();
      for (final literal in _cjkStringLiterals(source)) {
        // Internal cancel sentinel shared by clone tasks and UI handling.
        if (literal.text == '已取消克隆') continue;
        violations.add('$path:${literal.line}: ${literal.text}');
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('no hardcoded CJK outside comments in WebView reader JS', () {
    final source = File('assets/reader/reader.js').readAsStringSync();
    final blockRanges = <(int, int)>[];
    for (final match in RegExp(r'/\*[\s\S]*?\*/').allMatches(source)) {
      blockRanges.add((match.start, match.end));
    }
    bool inBlockComment(int index) =>
        blockRanges.any((range) => index >= range.$1 && index < range.$2);
    final violations = <String>[];
    final lines = source.split('\n');
    var offset = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final match in RegExp(r'[\u4e00-\u9fff]').allMatches(line)) {
        final index = offset + match.start;
        if (inBlockComment(index)) continue;
        final before = line.substring(0, match.start);
        if (before.contains('//')) continue;
        violations.add('assets/reader/reader.js:${i + 1}: ${line.trim()}');
      }
      offset += line.length + 1;
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}

class _CjkLiteral {
  const _CjkLiteral(this.line, this.text);
  final int line;
  final String text;
}

List<_CjkLiteral> _cjkStringLiterals(String source) {
  final out = <_CjkLiteral>[];
  final cjk = RegExp(r'[\u4e00-\u9fff]');
  var i = 0;
  var line = 1;
  final n = source.length;
  while (i < n) {
    final c = source.codeUnitAt(i);
    final next = i + 1 < n ? source.codeUnitAt(i + 1) : 0;
    if (c == 0x0A) {
      line++;
      i++;
      continue;
    }
    // Line comment.
    if (c == 0x2F && next == 0x2F) {
      while (i < n && source.codeUnitAt(i) != 0x0A) {
        i++;
      }
      continue;
    }
    // Block comment (Dart supports nesting).
    if (c == 0x2F && next == 0x2A) {
      var depth = 1;
      i += 2;
      while (i < n && depth > 0) {
        final a = source.codeUnitAt(i);
        final b = i + 1 < n ? source.codeUnitAt(i + 1) : 0;
        if (a == 0x0A) line++;
        if (a == 0x2F && b == 0x2A) {
          depth++;
          i += 2;
        } else if (a == 0x2A && b == 0x2F) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
      continue;
    }
    // String literals, including raw and triple-quoted.
    final raw = c == 0x72 || c == 0x52; // r / R
    if (c == 0x27 || c == 0x22 || (raw && (next == 0x27 || next == 0x22))) {
      if (raw) i++;
      final quote = source.codeUnitAt(i);
      final triple =
          i + 2 < n &&
          source.codeUnitAt(i + 1) == quote &&
          source.codeUnitAt(i + 2) == quote;
      final startLine = line;
      i += triple ? 3 : 1;
      final buf = StringBuffer();
      var closed = false;
      while (i < n) {
        final a = source.codeUnitAt(i);
        final b = i + 1 < n ? source.codeUnitAt(i + 1) : 0;
        if (!raw && a == 0x5C) {
          if (i + 1 < n) {
            buf.writeCharCode(b);
            if (b == 0x0A) line++;
            i += 2;
            continue;
          }
        }
        if (triple) {
          if (a == quote &&
              i + 2 < n &&
              source.codeUnitAt(i + 1) == quote &&
              source.codeUnitAt(i + 2) == quote) {
            i += 3;
            closed = true;
            break;
          }
        } else if (a == quote) {
          i++;
          closed = true;
          break;
        }
        if (a == 0x0A) {
          line++;
          if (!triple) {
            // Unterminated single-line literal; stop to stay resilient.
            break;
          }
        }
        buf.writeCharCode(a);
        i++;
      }
      if (closed) {
        final text = buf.toString();
        if (cjk.hasMatch(text)) out.add(_CjkLiteral(startLine, text));
      }
      continue;
    }
    i++;
  }
  return out;
}
