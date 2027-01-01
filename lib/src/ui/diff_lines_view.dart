import 'package:material_ui/material_ui.dart';

import '../review/diff_parser.dart';
import 'code_font.dart';

/// Renders parsed unified-diff rows with line gutters and theme-aware colors.
///
/// Shared by the update review page and commit history detail views.
class DiffLinesView extends StatelessWidget {
  const DiffLinesView({
    required this.parsed,
    this.hunkKeys = const {},
    this.hunkOrdinalByLine = const {},
    super.key,
  });

  final ParsedDiff parsed;

  /// Optional per-hunk keys and line-index lookup for jump-to-change actions.
  final Map<int, GlobalKey> hunkKeys;
  final Map<int, int> hunkOrdinalByLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final addBackground = dark
        ? const Color(0xFF3FA66B).withAlpha(30)
        : const Color(0xFF2E7D32).withAlpha(20);
    final removeBackground = theme.colorScheme.error.withAlpha(dark ? 34 : 18);
    final codeStyle = currentCodeFontStyle().copyWith(
      fontSize: 12.5,
      height: 1.45,
      color: theme.colorScheme.onSurface,
    );
    final rows = <Widget>[];
    for (var i = 0; i < parsed.lines.length; i++) {
      final line = parsed.lines[i];
      if (line.kind == DiffLineKind.meta) continue;
      Widget row;
      if (line.kind == DiffLineKind.hunk) {
        final ordinal = hunkOrdinalByLine[i];
        row = Container(
          key: ordinal == null ? null : hunkKeys[ordinal],
          width: double.infinity,
          color: theme.colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            line.text,
            style: codeStyle.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      } else {
        final background = switch (line.kind) {
          DiffLineKind.added => addBackground,
          DiffLineKind.removed => removeBackground,
          _ => null,
        };
        final sign = switch (line.kind) {
          DiffLineKind.added => '+',
          DiffLineKind.removed => '-',
          _ => ' ',
        };
        row = Container(
          color: background,
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _gutter(line.oldLine, theme, codeStyle),
              _gutter(line.newLine, theme, codeStyle),
              Container(
                width: 22,
                padding: const EdgeInsets.only(left: 8),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: theme.colorScheme.outlineVariant.withAlpha(90),
                    ),
                  ),
                ),
                child: Text(
                  sign,
                  style: codeStyle.copyWith(
                    color: line.kind == DiffLineKind.added
                        ? const Color(0xFF2E7D32)
                        : line.kind == DiffLineKind.removed
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  line.text.isEmpty ? ' ' : line.text,
                  style: codeStyle,
                  softWrap: true,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        );
      }
      rows.add(row);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

Widget _gutter(int? number, ThemeData theme, TextStyle codeStyle) => SizedBox(
  width: 30,
  child: Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Text(
      number?.toString() ?? '',
      textAlign: TextAlign.right,
      style: codeStyle.copyWith(
        fontSize: 11,
        height: 1.45,
        color: theme.colorScheme.onSurfaceVariant.withAlpha(140),
      ),
    ),
  ),
);
