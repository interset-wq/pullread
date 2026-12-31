import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import 'open_note.dart';

/// 合集来源：一个仓库或本地镜像目录。
class CollectionSource {
  const CollectionSource({required this.name, required this.root});

  final String name;
  final Directory root;
}

/// 跨来源合集页：按合集名称聚合文章，点击打开，可移出集合。
class CollectionsPage extends StatefulWidget {
  const CollectionsPage({required this.sources, super.key});

  final List<CollectionSource> sources;

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionEntry {
  const _CollectionEntry({
    required this.sourceName,
    required this.root,
    required this.item,
  });

  final String sourceName;
  final Directory root;
  final CollectionItem item;
}

class _CollectionGroup {
  _CollectionGroup(this.name, this.entries);

  final String name;
  final List<_CollectionEntry> entries;
}

class _CollectionsPageState extends State<CollectionsPage> {
  List<_CollectionGroup> _groups = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final grouped = <String, List<_CollectionEntry>>{};
    for (final source in widget.sources) {
      final collections = RepoMeta.readCollections(source.root.path);
      for (final entry in collections.entries) {
        final list = grouped.putIfAbsent(entry.key, () => <_CollectionEntry>[]);
        for (final item in entry.value) {
          list.add(
            _CollectionEntry(
              sourceName: source.name,
              root: source.root,
              item: item,
            ),
          );
        }
      }
    }
    final names = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final groups = <_CollectionGroup>[];
    for (final name in names) {
      final entries = grouped[name]!
        ..sort((a, b) => b.item.addedAt.compareTo(a.item.addedAt));
      if (entries.isNotEmpty) groups.add(_CollectionGroup(name, entries));
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loading = false;
    });
  }

  int get _total => _groups.fold(0, (sum, group) => sum + group.entries.length);

  Future<void> _open(_CollectionGroup group, _CollectionEntry entry) async {
    final item = entry.item;
    final file = File(
      '${entry.root.path}${Platform.pathSeparator}'
      '${item.relativePath.replaceAll('/', Platform.pathSeparator)}',
    );
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.s('collections.fileMissing'))),
      );
      return;
    }
    final stat = file.statSync();
    await openNoteFile(
      context,
      repoRoot: entry.root.path,
      note: NoteFile(
        relativePath: item.relativePath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
    if (mounted) _load();
  }

  void _remove(_CollectionGroup group, _CollectionEntry entry) {
    RepoMeta.removeFromCollection(
      entry.root.path,
      group.name,
      entry.item.relativePath,
    );
    _load();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('collections.removed')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  String _dateLabel(DateTime time) {
    final month = time.month.toString().padLeft(2, '0');
    final day = time.day.toString().padLeft(2, '0');
    return '${time.year}-$month-$day';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _total > 0
              ? strings('collections.titleCount', args: {'count': _total})
              : strings('collections.title'),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _groups.isEmpty
          ? _emptyState(theme)
          : ListView.builder(
              itemCount: _rows.length,
              itemBuilder: (context, i) => _rows[i],
            ),
    );
  }

  List<Widget> get _rows {
    final theme = Theme.of(context);
    final rows = <Widget>[];
    for (final group in _groups) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            children: [
              Icon(
                Icons.collections_bookmark_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${group.entries.length}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      for (final entry in group.entries) {
        rows.add(_row(group, entry, theme));
      }
    }
    return rows;
  }

  Widget _row(_CollectionGroup group, _CollectionEntry entry, ThemeData theme) {
    final item = entry.item;
    return ListTile(
      leading: Icon(
        Icons.article_outlined,
        size: 22,
        color: theme.colorScheme.primary,
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${entry.sourceName} · ${item.relativePath} · '
        '${_dateLabel(item.addedAt)}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: context.s('collections.removeItem'),
        icon: const Icon(Icons.remove_circle_outline, size: 20),
        onPressed: () => _remove(group, entry),
      ),
      onTap: () => _open(group, entry),
    );
  }

  Widget _emptyState(ThemeData theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.collections_bookmark_outlined,
            size: 48,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            context.s('collections.emptyTitle'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            context.s('collections.emptyHint'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );
}
