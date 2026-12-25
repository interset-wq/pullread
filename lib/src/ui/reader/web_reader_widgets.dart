part of 'web_reader_page.dart';

class _FindBar extends StatelessWidget {
  const _FindBar({
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.index,
    required this.wholeWord,
    required this.wrap,
    required this.onChanged,
    required this.onToggleWholeWord,
    required this.onToggleWrap,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int total;
  final int index;
  final bool wholeWord;
  final bool wrap;
  final ValueChanged<String> onChanged;
  final VoidCallback onToggleWholeWord;
  final VoidCallback onToggleWrap;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final compact = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      fixedSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final canPrevious = total > 0 && (wrap || index > 1);
    final canNext = total > 0 && (wrap || index < total);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: onChanged,
                    onSubmitted: (_) => onNext(),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: strings('reader.findHint'),
                    ),
                  ),
                ),
                if (total > 0)
                  Semantics(
                    label: strings(
                      'reader.findMatchLabel',
                      args: {'index': index, 'total': total},
                    ),
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '$index/$total',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: strings('reader.previousMatch'),
                  style: compact,
                  onPressed: canPrevious ? onPrevious : null,
                  icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                ),
                IconButton(
                  tooltip: strings('reader.nextMatch'),
                  style: compact,
                  onPressed: canNext ? onNext : null,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                ),
                IconButton(
                  tooltip: strings('reader.closeFind'),
                  style: compact,
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  tooltip: strings('code.wholeWord'),
                  style: compact,
                  onPressed: onToggleWholeWord,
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
                ),
                IconButton(
                  tooltip: strings('reader.findWrap'),
                  style: compact,
                  onPressed: onToggleWrap,
                  icon: Icon(
                    Icons.loop,
                    size: 20,
                    color: wrap
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WebTocEntry {
  const _WebTocEntry({
    required this.level,
    required this.text,
    required this.id,
  });

  final int level;
  final String text;
  final String id;
}
