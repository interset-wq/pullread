import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../notes/note_scanner.dart';
import '../review/change_review.dart';
import '../review/diff_parser.dart';
import 'code_font.dart';
import 'open_note.dart';

/// 变更审阅页：离线查看上次 pull 带来的文件改动。
///
/// 展示文件列表、行数摘要与 unified diff，支持在文件间切换、跳转到上一处/
/// 下一处变更（hunk）以及把文件标记为已查看；审阅状态写入 `.meta`。
class ChangeReviewPage extends StatefulWidget {
  const ChangeReviewPage({
    required this.repoRoot,
    required this.repoName,
    this.initialPath,
    super.key,
  });

  final String repoRoot;
  final String repoName;
  final String? initialPath;

  @override
  State<ChangeReviewPage> createState() => _ChangeReviewPageState();
}

class _ChangeReviewPageState extends State<ChangeReviewPage> {
  ChangeReview? _review;
  int _selected = 0;
  ParsedDiff _parsed = const ParsedDiff(
    lines: [],
    hunkStarts: [],
    hunkCount: 0,
  );
  final Map<int, GlobalKey> _hunkKeys = {};
  final Map<int, int> _hunkOrdinalByLine = {};
  int _jumpIndex = 0;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _load() {
    final review = RepoMeta.readReview(widget.repoRoot);
    _review = review;
    if (review == null || review.files.isEmpty) return;
    final initial = widget.initialPath;
    if (initial != null) {
      final index = review.files.indexWhere((file) => file.path == initial);
      if (index >= 0) _selected = index;
    }
    _rebuildDiff();
  }

  RepoChange? get _currentFile {
    final review = _review;
    if (review == null ||
        review.files.isEmpty ||
        _selected < 0 ||
        _selected >= review.files.length) {
      return null;
    }
    return review.files[_selected];
  }

  void _rebuildDiff() {
    final file = _currentFile;
    _parsed = ParsedDiff.parse(file?.diff ?? '');
    _hunkKeys.clear();
    _hunkOrdinalByLine.clear();
    for (var i = 0; i < _parsed.hunkStarts.length; i++) {
      final lineIndex = _parsed.hunkStarts[i];
      _hunkOrdinalByLine[lineIndex] = i;
      _hunkKeys[i] = GlobalKey(debugLabel: 'review-hunk-$i');
    }
    _jumpIndex = 0;
  }

  void _selectFile(int index) {
    final review = _review;
    if (review == null || review.files.isEmpty) return;
    final count = review.files.length;
    final wrapped = ((index % count) + count) % count;
    setState(() {
      _selected = wrapped;
      _rebuildDiff();
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _jumpToHunk(int delta) {
    final review = _review;
    final file = _currentFile;
    if (review == null || file == null || !_parsed.hasHunks) return;
    final count = _parsed.hunkCount;
    final next = ((_jumpIndex + delta) % count + count) % count;
    setState(() => _jumpIndex = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _hunkKeys[next]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.08,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _markReviewed() async {
    final file = _currentFile;
    if (file == null) return;
    RepoMeta.clearRecentChange(widget.repoRoot, file.path);
    final review = RepoMeta.readReview(widget.repoRoot);
    if (!mounted) return;
    setState(() => _review = review);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('review.fileMarkedReviewed')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _openFile() async {
    final file = _currentFile;
    if (file == null || file.deleted) return;
    final absolutePath =
        '${widget.repoRoot}${Platform.pathSeparator}'
        '${file.path.replaceAll('/', Platform.pathSeparator)}';
    final target = File(absolutePath);
    if (!target.existsSync()) {
      RepoMeta.clearRecentChange(widget.repoRoot, file.path);
      final review = RepoMeta.readReview(widget.repoRoot);
      if (!mounted) return;
      setState(() => _review = review);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.s('updates.fileMissing'))));
      return;
    }
    final stat = target.statSync();
    await openNoteFile(
      context,
      repoRoot: widget.repoRoot,
      note: NoteFile(
        relativePath: file.path,
        absolutePath: target.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
    if (!mounted) return;
    setState(() => _review = RepoMeta.readReview(widget.repoRoot));
  }

  String _statusLabelKey(ChangeKind kind) => switch (kind) {
    ChangeKind.added => 'updates.added',
    ChangeKind.modified => 'updates.updated',
    ChangeKind.deleted => 'repo.recentChangeDeleted',
  };

  Widget _statusBadge(ChangeKind kind, ThemeData theme, AppStrings strings) {
    final color = switch (kind) {
      ChangeKind.added => theme.colorScheme.primary,
      ChangeKind.modified => theme.colorScheme.tertiary,
      ChangeKind.deleted => theme.colorScheme.error,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        strings(_statusLabelKey(kind)),
        style: theme.textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final review = _review;
    final file = _currentFile;
    final hasHunks = _parsed.hasHunks;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings('review.title')),
        actions: [
          if (hasHunks)
            IconButton(
              key: const ValueKey('review-prev-change'),
              tooltip: strings('review.previousChange'),
              icon: const Icon(Icons.keyboard_arrow_up),
              onPressed: () => _jumpToHunk(-1),
            ),
          if (hasHunks)
            IconButton(
              key: const ValueKey('review-next-change'),
              tooltip: strings('review.nextChange'),
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: () => _jumpToHunk(1),
            ),
        ],
      ),
      body: review == null || file == null
          ? _emptyState(theme, strings)
          : Column(
              children: [
                _summaryHeader(review, theme, strings),
                _fileStrip(review, theme),
                const Divider(height: 1),
                _fileHeader(file, review, theme, strings),
                const Divider(height: 1),
                Expanded(child: _diffBody(file, theme, strings)),
              ],
            ),
    );
  }

  Widget _emptyState(ThemeData theme, AppStrings strings) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.fact_check_outlined,
            size: 48,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            strings('review.noChangesTitle'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            strings('review.noChangesHint'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _summaryHeader(
    ChangeReview review,
    ThemeData theme,
    AppStrings strings,
  ) {
    final total = review.files.length;
    final progress = total == 0 ? 0.0 : review.reviewedCount / total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.repoName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            strings(
              'review.summary',
              args: {
                'files': total,
                'added': review.totalAdditions,
                'deleted': review.totalDeletions,
              },
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            strings(
              'review.reviewedProgress',
              args: {'reviewed': review.reviewedCount, 'total': total},
            ),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fileStrip(ChangeReview review, ThemeData theme) => SizedBox(
    height: 46,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: review.files.length,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (context, index) {
        final file = review.files[index];
        final name = file.path.split('/').last;
        final reviewed = review.isReviewed(file.path);
        return Tooltip(
          message: file.path,
          child: ChoiceChip(
            label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            avatar: reviewed
                ? const Icon(Icons.check_circle, size: 16)
                : Icon(switch (file.kind) {
                    ChangeKind.added => Icons.add_circle_outline,
                    ChangeKind.modified => Icons.edit_outlined,
                    ChangeKind.deleted => Icons.delete_outline,
                  }, size: 16),
            selected: index == _selected,
            onSelected: (_) => _selectFile(index),
          ),
        );
      },
    ),
  );

  Widget _fileHeader(
    RepoChange file,
    ChangeReview review,
    ThemeData theme,
    AppStrings strings,
  ) {
    final reviewed = review.isReviewed(file.path);
    final hasStats = file.additions > 0 || file.deletions > 0;
    final parts = <Widget>[
      _statusBadge(file.kind, theme, strings),
      if (hasStats)
        Text(
          strings(
            'review.stats',
            args: {'added': file.additions, 'deleted': file.deletions},
          ),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      if (file.binary)
        Text(
          strings('updates.binaryFile'),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      if (_parsed.hasHunks)
        Text(
          strings(
            'review.changePosition',
            args: {'current': _jumpIndex + 1, 'total': _parsed.hunkCount},
          ),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      if (!file.deleted)
        TextButton.icon(
          onPressed: _openFile,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(strings('review.openFile')),
        ),
      if (reviewed)
        Chip(
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.check, size: 16),
          label: Text(strings('review.reviewed')),
        )
      else
        FilledButton.tonalIcon(
          onPressed: _markReviewed,
          icon: const Icon(Icons.check, size: 16),
          label: Text(strings('review.markReviewed')),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('review-prev-file'),
                tooltip: strings('review.previousFile'),
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _selectFile(_selected - 1),
              ),
              Expanded(
                child: Text(
                  file.path,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: currentCodeFontStyle().fontFamily,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                key: const ValueKey('review-next-file'),
                tooltip: strings('review.nextFile'),
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _selectFile(_selected + 1),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: parts,
            ),
          ),
        ],
      ),
    );
  }

  Widget _diffBody(RepoChange file, ThemeData theme, AppStrings strings) {
    final banners = <Widget>[];
    if (file.deleted) {
      banners.add(_banner(theme, strings('review.deletedNotice')));
    }
    if (file.binary) {
      banners.add(
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                strings('review.binaryDiff'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
      return Column(children: banners);
    }
    if (!file.hasDiff) {
      banners.add(
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                file.diffTruncated
                    ? strings('review.truncatedDiff')
                    : strings('review.noDiff'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
      return Column(children: banners);
    }
    if (file.diffTruncated) {
      banners.add(_banner(theme, strings('review.truncatedDiff')));
    }
    final lines = _parsed.lines;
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
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.kind == DiffLineKind.meta) continue;
      Widget row;
      if (line.kind == DiffLineKind.hunk) {
        final ordinal = _hunkOrdinalByLine[i];
        row = Container(
          key: ordinal == null ? null : _hunkKeys[ordinal],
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
              SizedBox(
                width: 18,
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
      children: [
        ...banners,
        Expanded(
          child: SelectionArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _banner(ThemeData theme, String text) => Container(
    width: double.infinity,
    color: theme.colorScheme.secondaryContainer,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSecondaryContainer,
      ),
    ),
  );

  Widget _gutter(int? number, ThemeData theme, TextStyle codeStyle) => SizedBox(
    width: 34,
    child: Text(
      number?.toString() ?? '',
      textAlign: TextAlign.right,
      style: codeStyle.copyWith(
        fontSize: 11,
        color: theme.colorScheme.onSurfaceVariant.withAlpha(170),
      ),
    ),
  );
}
