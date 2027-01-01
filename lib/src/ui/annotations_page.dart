import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../annotations/annotation.dart';
import '../annotations/annotation_search.dart';
import '../annotations/annotation_store.dart';
import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import 'open_note.dart';
import 'reader/annotation_export_sheet.dart';
import 'reader/annotation_widgets.dart';

/// 批注来源：一个仓库或本地镜像目录。
class AnnotationSource {
  const AnnotationSource({required this.name, required this.root});

  final String name;
  final Directory root;
}

/// 跨来源批注页：按来源分组列出高亮与笔记，点击回到原文位置，可删除/导出。
class AnnotationsPage extends StatefulWidget {
  const AnnotationsPage({required this.sources, super.key});

  final List<AnnotationSource> sources;

  @override
  State<AnnotationsPage> createState() => _AnnotationsPageState();
}

class _AnnotationGroup {
  _AnnotationGroup(this.name, this.root, this.items);

  final String name;
  final Directory root;
  final List<Annotation> items;
}

class _AnnotationsPageState extends State<AnnotationsPage> {
  final TextEditingController _searchController = TextEditingController();
  List<_AnnotationGroup> _groups = const [];
  bool _loading = true;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final groups = <_AnnotationGroup>[];
    for (final source in widget.sources) {
      final items = List<Annotation>.of(AnnotationStore.read(source.root.path))
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      if (items.isEmpty) continue;
      groups.add(_AnnotationGroup(source.name, source.root, items));
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loading = false;
    });
  }

  int get _total => _groups.fold(0, (sum, group) => sum + group.items.length);

  List<Annotation> get _all => [for (final group in _groups) ...group.items];

  List<_AnnotationGroup> get _visibleGroups {
    if (_query.trim().isEmpty) return _groups;
    final out = <_AnnotationGroup>[];
    for (final group in _groups) {
      final items = filterAnnotations(
        group.items,
        _query,
        sourceNameOf: (_) => group.name,
      );
      if (items.isNotEmpty) {
        out.add(_AnnotationGroup(group.name, group.root, items));
      }
    }
    return out;
  }

  int get _visibleTotal =>
      _visibleGroups.fold(0, (sum, group) => sum + group.items.length);

  Future<void> _open(_AnnotationGroup group, Annotation annotation) async {
    final file = File(
      p.joinAll([group.root.path, ...annotation.relativePath.split('/')]),
    );
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.s('annotations.fileMissing'))),
      );
      return;
    }
    final stat = file.statSync();
    await openNoteFile(
      context,
      repoRoot: group.root.path,
      note: NoteFile(
        relativePath: annotation.relativePath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
      initialFraction: annotation.fraction,
      initialAnnotationId: annotation.id,
    );
    if (mounted) _load();
  }

  Future<void> _delete(_AnnotationGroup group, Annotation annotation) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('reader.deleteAnnotationTitle')),
        content: Text(dialogContext.s('reader.deleteAnnotationBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.s('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.s('common.delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    AnnotationStore.remove(group.root.path, annotation.id);
    setState(() {
      group.items.removeWhere((item) => item.id == annotation.id);
      _groups = _groups.where((g) => g.items.isNotEmpty).toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('reader.annotationDeleted')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _total > 0
              ? strings('annotations.titleCount', args: {'count': _total})
              : strings('annotations.title'),
        ),
        actions: [
          if (_all.isNotEmpty)
            IconButton(
              tooltip: strings('annotations.exportAll'),
              icon: const Icon(Icons.ios_share_outlined),
              onPressed: () => showAnnotationExportSheet(
                context,
                annotations: _all,
                title: strings('annotations.allTitle'),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _groups.isEmpty
          ? _emptyState(theme)
          : Column(
              children: [
                _searchBar(theme, strings),
                if (_query.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        strings(
                          'annotations.matches',
                          args: {'shown': _visibleTotal, 'total': _all.length},
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: _visibleGroups.isEmpty
                      ? _noMatchesState(theme)
                      : ListView.builder(
                          itemCount: _rows.length,
                          itemBuilder: (context, i) => _rows[i],
                        ),
                ),
              ],
            ),
    );
  }

  Widget _searchBar(ThemeData theme, AppStrings strings) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        key: const ValueKey('annotations-search-field'),
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onChanged: (value) => setState(() => _query = value),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search, size: 20),
          hintText: strings('annotations.searchHint'),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: strings('annotations.clearSearch'),
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _noMatchesState(ThemeData theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            context.s('annotations.noMatchesTitle'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            context.s('annotations.noMatchesHint'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> get _rows {
    final theme = Theme.of(context);
    final rows = <Widget>[];
    for (final group in _visibleGroups) {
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
      for (final annotation in group.items) {
        rows.add(_row(group, annotation, theme));
      }
    }
    return rows;
  }

  Widget _row(_AnnotationGroup group, Annotation annotation, ThemeData theme) {
    final meta = [
      if (annotation.heading != null && annotation.heading!.isNotEmpty)
        annotation.heading!,
      annotation.relativePath,
      annotationTimeLabel(annotation.updatedAt),
    ].join(' · ');
    return ListTile(
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: annotationSwatch(annotation.color).withValues(alpha: 0.28),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.format_quote,
          size: 17,
          color: theme.colorScheme.onSurface,
        ),
      ),
      title: Text(
        annotation.quote,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (annotation.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                annotation.note.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.colorScheme.onSurface),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              meta,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: context.s('reader.deleteAnnotation'),
        icon: const Icon(Icons.delete_outline, size: 20),
        onPressed: () => _delete(group, annotation),
      ),
      onTap: () => _open(group, annotation),
    );
  }

  Widget _emptyState(ThemeData theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.highlight_alt, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            context.s('annotations.emptyTitle'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            context.s('annotations.emptyHint'),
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
