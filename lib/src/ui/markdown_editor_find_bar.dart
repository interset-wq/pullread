import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';

/// Find/replace bar used by the Markdown source editor.
class MarkdownEditorFindBar extends StatelessWidget {
  const MarkdownEditorFindBar({
    required this.theme,
    required this.findController,
    required this.replaceController,
    required this.findFocus,
    required this.replaceFocus,
    required this.findQuery,
    required this.matches,
    required this.matchIndex,
    required this.caseSensitive,
    required this.wholeWord,
    required this.onFindChanged,
    required this.onFindSubmitted,
    required this.onToggleCaseSensitive,
    required this.onToggleWholeWord,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
    required this.onReplaceCurrent,
    required this.onReplaceAll,
    super.key,
  });

  final ThemeData theme;
  final TextEditingController findController;
  final TextEditingController replaceController;
  final FocusNode findFocus;
  final FocusNode replaceFocus;
  final String findQuery;
  final List<TextRange> matches;
  final int matchIndex;
  final bool caseSensitive;
  final bool wholeWord;
  final ValueChanged<String> onFindChanged;
  final VoidCallback onFindSubmitted;
  final VoidCallback onToggleCaseSensitive;
  final VoidCallback onToggleWholeWord;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onClose;
  final VoidCallback onReplaceCurrent;
  final VoidCallback onReplaceAll;

  @override
  Widget build(BuildContext context) {
    final hasQuery = findQuery.isNotEmpty;
    final hasMatches = matches.isNotEmpty;
    final strings = context.strings;
    final countLabel = !hasQuery
        ? ''
        : hasMatches
        ? '${matchIndex + 1}/${matches.length}'
        : strings('code.noMatches');
    final compact = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      fixedSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('editor-find-field'),
                    controller: findController,
                    focusNode: findFocus,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: strings('code.find'),
                    ),
                    onChanged: onFindChanged,
                    onSubmitted: (_) => onFindSubmitted(),
                  ),
                ),
                if (hasQuery)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      countLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: hasMatches
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.error,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: strings('code.caseSensitive'),
                  style: compact,
                  icon: Text(
                    'Aa',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: caseSensitive
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onPressed: onToggleCaseSensitive,
                ),
                IconButton(
                  tooltip: strings('code.wholeWord'),
                  style: compact,
                  icon: Text(
                    'ab',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: wholeWord
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onPressed: onToggleWholeWord,
                ),
                IconButton(
                  tooltip: strings('code.previousMatch'),
                  style: compact,
                  icon: const Icon(Icons.keyboard_arrow_up, size: 22),
                  onPressed: hasMatches ? onPrevious : null,
                ),
                IconButton(
                  tooltip: strings('code.nextMatch'),
                  style: compact,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 22),
                  onPressed: hasMatches ? onNext : null,
                ),
                IconButton(
                  tooltip: strings('code.closeFind'),
                  style: compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('editor-replace-field'),
                    controller: replaceController,
                    focusNode: replaceFocus,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: strings('code.replaceHint'),
                    ),
                    onSubmitted: (_) => onReplaceCurrent(),
                  ),
                ),
                TextButton(
                  onPressed: hasMatches ? onReplaceCurrent : null,
                  child: Text(strings('code.replace')),
                ),
                TextButton(
                  onPressed: hasMatches ? onReplaceAll : null,
                  child: Text(strings('code.replaceAll')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
