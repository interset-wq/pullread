import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';

/// Bottom sheet returned by [showTagPickerSheet].
class TagPickerResult {
  const TagPickerResult(this.tags);

  final List<String> tags;
}

Future<List<String>?> showTagPickerSheet(
  BuildContext context, {
  required List<String> selected,
  Iterable<String> available = const [],
}) async {
  final result = await showModalBottomSheet<TagPickerResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TagPickerSheet(selected: selected, available: available),
  );
  return result?.tags;
}

class _TagPickerSheet extends StatefulWidget {
  const _TagPickerSheet({required this.selected, required this.available});

  final List<String> selected;
  final Iterable<String> available;

  @override
  State<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<_TagPickerSheet> {
  late final Set<String> _selected = widget.selected.toSet();
  late final Set<String> _known = {...widget.selected, ...widget.available};
  final TextEditingController _addController = TextEditingController();

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  void _addTag() {
    var tag = _addController.text.trim();
    while (tag.startsWith('#')) {
      tag = tag.substring(1).trim();
    }
    if (tag.isEmpty) return;
    setState(() {
      _known.add(tag);
      _selected.add(tag);
      _addController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final sorted = _known.toList()..sort();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings('tags.pickerTitle'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              strings('tags.pickerHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (sorted.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  strings('tags.pickerEmpty'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final tag in sorted)
                        FilterChip(
                          label: Text(tag),
                          selected: _selected.contains(tag),
                          onSelected: (on) => setState(() {
                            if (on) {
                              _selected.add(tag);
                            } else {
                              _selected.remove(tag);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tag-picker-add'),
                    controller: _addController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addTag(),
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      labelText: strings('tags.pickerAddHint'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  key: const ValueKey('tag-picker-add-button'),
                  tooltip: strings('tags.pickerAdd'),
                  onPressed: _addTag,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings('common.cancel')),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('tag-picker-save'),
                  onPressed: () {
                    final out = _known.where(_selected.contains).toList()
                      ..sort();
                    Navigator.pop(context, TagPickerResult(out));
                  },
                  child: Text(strings('common.save')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
