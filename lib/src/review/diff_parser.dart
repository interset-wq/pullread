/// 轻量 unified diff 解析：为变更审阅页提供行号、行类型与 hunk 跳转点。
///
/// 只解析 `git diff` 产生的 unified diff；不依赖 Flutter，可在纯 Dart 测试中
/// 验证。输入通常已被 `SyncService` 截断到安全长度。
library;

enum DiffLineKind { meta, hunk, added, removed, context }

class DiffLine {
  const DiffLine({
    required this.kind,
    required this.text,
    this.oldLine,
    this.newLine,
  });

  final DiffLineKind kind;

  /// 行的显示文本：hunk/meta 为原始行，增删/上下文为去掉前缀后的内容。
  final String text;
  final int? oldLine;
  final int? newLine;
}

class ParsedDiff {
  const ParsedDiff({
    required this.lines,
    required this.hunkStarts,
    required this.hunkCount,
  });

  final List<DiffLine> lines;

  /// 每个 hunk 头行在 [lines] 中的下标，供「上一处 / 下一处变更」跳转。
  final List<int> hunkStarts;

  final int hunkCount;

  bool get hasHunks => hunkStarts.isNotEmpty;

  static final _hunkHeader = RegExp(
    r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)$',
  );

  static ParsedDiff parse(String patch) {
    final lines = <DiffLine>[];
    final hunkStarts = <int>[];
    if (patch.isEmpty) {
      return const ParsedDiff(lines: [], hunkStarts: [], hunkCount: 0);
    }
    final rawLines = patch.split('\n');
    if (rawLines.isNotEmpty && rawLines.last.isEmpty) rawLines.removeLast();
    var inHunk = false;
    var oldLine = 0;
    var newLine = 0;
    for (final raw in rawLines) {
      final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
      final hunk = _hunkHeader.firstMatch(line);
      if (hunk != null) {
        inHunk = true;
        oldLine = int.tryParse(hunk.group(1)!) ?? 0;
        newLine = int.tryParse(hunk.group(2)!) ?? 0;
        hunkStarts.add(lines.length);
        lines.add(DiffLine(kind: DiffLineKind.hunk, text: line));
        continue;
      }
      if (!inHunk) {
        lines.add(DiffLine(kind: DiffLineKind.meta, text: line));
        continue;
      }
      if (line.startsWith('+')) {
        lines.add(
          DiffLine(
            kind: DiffLineKind.added,
            text: line.substring(1),
            newLine: newLine,
          ),
        );
        newLine++;
      } else if (line.startsWith('-')) {
        lines.add(
          DiffLine(
            kind: DiffLineKind.removed,
            text: line.substring(1),
            oldLine: oldLine,
          ),
        );
        oldLine++;
      } else if (line.startsWith(' ')) {
        lines.add(
          DiffLine(
            kind: DiffLineKind.context,
            text: line.substring(1),
            oldLine: oldLine,
            newLine: newLine,
          ),
        );
        oldLine++;
        newLine++;
      } else {
        // `\ No newline at end of file` 等元信息。
        lines.add(DiffLine(kind: DiffLineKind.meta, text: line));
      }
    }
    return ParsedDiff(
      lines: lines,
      hunkStarts: hunkStarts,
      hunkCount: hunkStarts.length,
    );
  }
}
