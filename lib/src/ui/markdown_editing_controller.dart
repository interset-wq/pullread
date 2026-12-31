import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:highlight/highlight.dart' show Node, highlight;

class _HighlightRun {
  const _HighlightRun(this.text, this.style);

  final String text;
  final TextStyle? style;
}

/// 编辑器源码高亮控制器：用 highlight.js 的 Markdown 词法给 TextField
/// 产出按 token 着色的 [TextSpan]，并叠加查找命中的背景标记。
///
/// 性能/兼容回退：解析结果按（文本、明暗主题）缓存；超过
/// [maxHighlightLength] 或解析失败时退回纯文本；IME 组合输入期间也退回
/// 纯文本（带下划线），避免候选变换时高亮闪烁或破坏输入法。
class MarkdownEditingController extends TextEditingController {
  MarkdownEditingController({super.text});

  /// 超过该字符数不再做词法高亮（保持输入流畅）。
  static const int maxHighlightLength = 100 * 1024;

  List<TextRange> _findRanges = const [];
  int _currentMatchIndex = -1;
  String? _cachedText;
  bool? _cachedDark;
  List<_HighlightRun>? _cachedRuns;

  /// 由编辑器状态在查找词/命中变化时更新高亮范围。
  void setFindHighlights(List<TextRange> ranges, int currentIndex) {
    _findRanges = ranges;
    _currentMatchIndex = currentIndex;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty) return TextSpan(style: style, text: text);
    final composing = value.composing;
    if (withComposing &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.end <= text.length) {
      return _buildComposingSpan(text, composing, style);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final root = (dark ? atomOneDarkTheme : githubTheme)['root'];
    final baseStyle = style == null
        ? (root == null ? null : TextStyle(color: root.color))
        : (root == null ? style : style.merge(TextStyle(color: root.color)));
    final runs = _runsFor(text, dark);
    return TextSpan(
      style: baseStyle,
      children: _spansWithFindHighlights(runs, dark),
    );
  }

  TextSpan _buildComposingSpan(
    String text,
    TextRange composing,
    TextStyle? style,
  ) {
    const underline = TextStyle(decoration: TextDecoration.underline);
    final composingStyle = style == null ? underline : style.merge(underline);
    final before = text.substring(0, composing.start);
    final middle = text.substring(composing.start, composing.end);
    final after = text.substring(composing.end);
    return TextSpan(
      style: style,
      children: [
        if (before.isNotEmpty) TextSpan(text: before),
        TextSpan(text: middle, style: composingStyle),
        if (after.isNotEmpty) TextSpan(text: after),
      ],
    );
  }

  List<_HighlightRun> _runsFor(String text, bool dark) {
    if (_cachedText == text && _cachedDark == dark && _cachedRuns != null) {
      return _cachedRuns!;
    }
    List<_HighlightRun> runs;
    if (text.length > maxHighlightLength) {
      runs = [_HighlightRun(text, null)];
    } else {
      try {
        final theme = dark ? atomOneDarkTheme : githubTheme;
        final nodes = highlight.parse(text, language: 'markdown').nodes;
        final out = <_HighlightRun>[];
        void walk(Node node, TextStyle? inherited) {
          final cls = node.className;
          final token = cls == null ? null : theme[cls];
          final style = token == null
              ? inherited
              : (inherited == null ? token : inherited.merge(token));
          final nodeValue = node.value;
          if (nodeValue != null) {
            if (nodeValue.isNotEmpty) out.add(_HighlightRun(nodeValue, style));
          } else if (node.children != null) {
            for (final child in node.children!) {
              walk(child, style);
            }
          }
        }

        if (nodes != null) {
          for (final node in nodes) {
            walk(node, null);
          }
        }
        // 词法节点必须完整覆盖原文；否则宁可不上色也不让文本错位。
        final length = out.fold<int>(0, (sum, run) => sum + run.text.length);
        runs = length == text.length ? out : [_HighlightRun(text, null)];
      } on Object {
        runs = [_HighlightRun(text, null)];
      }
    }
    _cachedText = text;
    _cachedDark = dark;
    _cachedRuns = runs;
    return runs;
  }

  List<TextSpan> _spansWithFindHighlights(List<_HighlightRun> runs, bool dark) {
    final ranges = _findRanges;
    if (ranges.isEmpty) {
      return [
        for (final run in runs) TextSpan(text: run.text, style: run.style),
      ];
    }
    final matchBg = TextStyle(
      backgroundColor: dark ? const Color(0x668A6D00) : const Color(0x66FFEB3B),
    );
    final currentBg = TextStyle(
      backgroundColor: dark ? const Color(0xAA8A6D00) : const Color(0xCCFFB300),
    );
    final spans = <TextSpan>[];
    var matchIndex = 0;
    var offset = 0;
    for (final run in runs) {
      final text = run.text;
      final runEnd = offset + text.length;
      var pos = offset;
      while (pos < runEnd) {
        while (matchIndex < ranges.length && ranges[matchIndex].end <= pos) {
          matchIndex++;
        }
        if (matchIndex >= ranges.length || ranges[matchIndex].start >= runEnd) {
          final segment = text.substring(pos - offset);
          if (segment.isNotEmpty) {
            spans.add(TextSpan(text: segment, style: run.style));
          }
          break;
        }
        final range = ranges[matchIndex];
        if (pos < range.start) {
          final end = math.min(range.start, runEnd);
          final segment = text.substring(pos - offset, end - offset);
          if (segment.isNotEmpty) {
            spans.add(TextSpan(text: segment, style: run.style));
          }
          pos = end;
          continue;
        }
        final end = math.min(range.end, runEnd);
        final segment = text.substring(pos - offset, end - offset);
        if (segment.isNotEmpty) {
          final overlay = matchIndex == _currentMatchIndex
              ? currentBg
              : matchBg;
          final base = run.style;
          spans.add(
            TextSpan(
              text: segment,
              style: base == null ? overlay : base.merge(overlay),
            ),
          );
        }
        pos = end;
        if (pos >= range.end) matchIndex++;
      }
      offset = runEnd;
    }
    return spans;
  }
}
