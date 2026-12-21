part of 'web_reader_page.dart';

class _FindBar extends StatelessWidget {
  const _FindBar({
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.index,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int total;
  final int index;
  final ValueChanged<String> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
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
              visualDensity: VisualDensity.compact,
              onPressed: total > 0 ? onPrevious : null,
              icon: const Icon(Icons.keyboard_arrow_up),
            ),
            IconButton(
              tooltip: strings('reader.nextMatch'),
              visualDensity: VisualDensity.compact,
              onPressed: total > 0 ? onNext : null,
              icon: const Icon(Icons.keyboard_arrow_down),
            ),
            IconButton(
              tooltip: strings('reader.closeFind'),
              visualDensity: VisualDensity.compact,
              onPressed: onClose,
              icon: const Icon(Icons.close),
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
