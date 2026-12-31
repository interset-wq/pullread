import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import 'open_note.dart';

/// 稍后阅读队列来源：一个仓库或本地镜像目录。
class ReadingQueueSource {
  const ReadingQueueSource({required this.name, required this.root});

  final String name;
  final Directory root;
}

/// 跨来源稍后阅读队列页：按来源分组列出待读文章，点击打开，可移除。
class ReadingQueuePage extends StatefulWidget {
  const ReadingQueuePage({required this.sources, super.key});

  final List<ReadingQueueSource> sources;

  @override
  State<ReadingQueuePage> createState() => _ReadingQueuePageState();
}

class _ReadingQueueGroup {
  _ReadingQueueGroup(this.name, this.root, this.items);

  final String name;
  final Directory root;
  final List<ReadingQueueItem> items;
}

class _ReadingQueuePageState extends State<ReadingQueuePage> {
  List<_ReadingQueueGroup> _groups = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final groups = <_ReadingQueueGroup>[];
    for (final source in widget.sources) {
      final items = RepoMeta.readReadingQueue(source.root.path);
      if (items.isEmpty) continue;
      groups.add(_ReadingQueueGroup(source.name, source.root, items));
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loading = false;
    });
  }

  int get _total => _groups.fold(0, (sum, group) => sum + group.items.length);

  Future<void> _open(_ReadingQueueGroup group, ReadingQueueItem item) async {
    final file = File(
      '${group.root.path}${Platform.pathSeparator}'
      '${item.relativePath.replaceAll('/', Platform.pathSeparator)}',
    );
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.s('readingQueue.fileMissing'))),
      );
      return;
    }
    final stat = file.statSync();
    await openNoteFile(
      context,
      repoRoot: group.root.path,
      note: NoteFile(
        relativePath: item.relativePath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
    if (mounted) _load();
  }

  void _remove(_ReadingQueueGroup group, ReadingQueueItem item) {
    RepoMeta.removeReadingQueue(group.root.path, item.relativePath);
    setState(() {
      group.items.removeWhere(
        (entry) => entry.relativePath == item.relativePath,
      );
      _groups = _groups.where((g) => g.items.isNotEmpty).toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('readingQueue.removed')),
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
              ? strings('readingQueue.titleCount', args: {'count': _total})
              : strings('readingQueue.title'),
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
                '${group.items.length}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      for (final item in group.items) {
        rows.add(_row(group, item, theme));
      }
    }
    return rows;
  }

  Widget _row(
    _ReadingQueueGroup group,
    ReadingQueueItem item,
    ThemeData theme,
  ) {
    return ListTile(
      leading: Icon(
        Icons.playlist_play_rounded,
        size: 22,
        color: theme.colorScheme.primary,
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${item.relativePath} · ${_dateLabel(item.addedAt)}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: context.s('readingQueue.remove'),
        icon: const Icon(Icons.remove_circle_outline, size: 20),
        onPressed: () => _remove(group, item),
      ),
      onTap: () => _open(group, item),
    );
  }

  Widget _emptyState(ThemeData theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.playlist_add_check_rounded,
            size: 48,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            context.s('readingQueue.emptyTitle'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            context.s('readingQueue.emptyHint'),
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
