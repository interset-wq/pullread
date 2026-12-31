import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';

/// 从阅读页打开：把当前文章加入或移出当前仓库的合集。
Future<void> showCollectionPickerSheet(
  BuildContext context, {
  required String repoRoot,
  required String relativePath,
  required String title,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CollectionPickerSheet(
      repoRoot: repoRoot,
      relativePath: relativePath,
      title: title,
    ),
  );
}

class _CollectionPickerSheet extends StatefulWidget {
  const _CollectionPickerSheet({
    required this.repoRoot,
    required this.relativePath,
    required this.title,
  });

  final String repoRoot;
  final String relativePath;
  final String title;

  @override
  State<_CollectionPickerSheet> createState() => _CollectionPickerSheetState();
}

class _CollectionPickerSheetState extends State<_CollectionPickerSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<String> _collections = const [];
  String? _errorKey;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _reload() {
    _collections = RepoMeta.collectionNames(widget.repoRoot);
  }

  void _toggle(String name) {
    final added = RepoMeta.toggleInCollection(
      widget.repoRoot,
      name,
      widget.relativePath,
      title: widget.title,
    );
    setState(() {
      _errorKey = null;
      _reload();
    });
    final messenger = ScaffoldMessenger.of(context);
    final strings = context.strings;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          strings(
            added ? 'collections.added' : 'collections.removal',
            args: {'name': name},
          ),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _create() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _errorKey = 'collections.nameRequired');
      return;
    }
    final existing = RepoMeta.collectionNames(widget.repoRoot);
    final lower = name.toLowerCase();
    final matched = existing.where((item) => item.toLowerCase() == lower);
    if (matched.isNotEmpty) {
      _controller.clear();
      _toggle(matched.first);
      return;
    }
    final added = RepoMeta.addToCollection(
      widget.repoRoot,
      name,
      widget.relativePath,
      title: widget.title,
    );
    if (!added) {
      setState(() => _errorKey = 'collections.failed');
      return;
    }
    _controller.clear();
    setState(() {
      _errorKey = null;
      _reload();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('collections.added', args: {'name': name})),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings('collections.pickerTitle'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              strings('collections.pickerHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_collections.isNotEmpty) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final name in _collections)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          RepoMeta.isInCollection(
                                widget.repoRoot,
                                name,
                                widget.relativePath,
                              )
                              ? Icons.bookmark_added_rounded
                              : Icons.bookmark_add_outlined,
                        ),
                        title: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _toggle(name),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
              decoration: InputDecoration(
                isDense: true,
                hintText: strings('collections.newHint'),
                errorText: _errorKey == null ? null : strings(_errorKey!),
                suffixIcon: IconButton(
                  tooltip: strings('collections.create'),
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _create,
                ),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
