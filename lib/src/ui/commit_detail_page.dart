import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../git/commit_history.dart';
import '../i18n/app_strings.dart';
import 'code_font.dart';
import 'commit_file_diff_page.dart';
import 'commit_history_widgets.dart';

/// Details for one commit: message, author, parents and changed files.
class CommitDetailPage extends StatefulWidget {
  const CommitDetailPage({
    required this.repoRoot,
    required this.summary,
    super.key,
  });

  final String repoRoot;
  final CommitSummary summary;

  @override
  State<CommitDetailPage> createState() => _CommitDetailPageState();
}

class _CommitDetailPageState extends State<CommitDetailPage> {
  CommitDetail? _detail;
  bool _loading = true;
  bool _failed = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final detail = await loadCommitDetail(
        widget.repoRoot,
        widget.summary.sha,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } on Object {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _copySha() async {
    final sha = _detail?.sha ?? widget.summary.sha;
    await Clipboard.setData(ClipboardData(text: sha));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(context.s('history.shaCopied'))));
  }

  void _openFile(CommitFileChange file, String shortSha) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CommitFileDiffPage(file: file, commitShortSha: shortSha),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings('history.commitTitle')),
        actions: [
          IconButton(
            tooltip: strings('history.copySha'),
            icon: const Icon(Icons.copy),
            onPressed: _copySha,
          ),
        ],
      ),
      body: _buildBody(context, strings),
    );
  }

  Widget _buildBody(BuildContext context, AppStrings strings) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final detail = _detail;
    if (_failed || detail == null) {
      return _errorState(context, strings);
    }
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            _header(theme, strings, detail),
            const Divider(height: 1),
            _filesHeader(theme, strings, detail),
            if (detail.files.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    strings('history.noFiles'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              for (final file in detail.files) ...[
                _fileTile(theme, strings, detail, file),
                const Divider(height: 1),
              ],
          ],
        ),
      ),
    );
  }

  Widget _errorState(BuildContext context, AppStrings strings) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 44,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              strings('history.detailLoadFailed'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              child: Text(strings('history.retry')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme, AppStrings strings, CommitDetail detail) {
    final summary = detail.summary.trim().isEmpty
        ? strings('history.noSummary')
        : detail.summary.trim();
    final body = detail.body.trim();
    final author = detail.authorName.trim().isEmpty
        ? '?'
        : detail.authorName.trim();
    final codeFont = currentCodeFontStyle().fontFamily;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            summary,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (body.isNotEmpty && body != summary) ...[
            const SizedBox(height: 10),
            SelectableText(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CommitAvatar(name: author, email: detail.authorEmail, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail.authorEmail.trim().isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        detail.authorEmail.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    commitAbsoluteDateTime(detail.time),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail.shortSha,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: codeFont,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (detail.isMerge) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _chip(theme, Icons.merge_type, strings('history.merge')),
                _chip(
                  theme,
                  Icons.call_split,
                  strings(
                    'history.parentCount',
                    args: {'count': detail.parents.length},
                  ),
                ),
                for (final parent in detail.parents)
                  Text(
                    parent.length > 7 ? parent.substring(0, 7) : parent,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: codeFont,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filesHeader(
    ThemeData theme,
    AppStrings strings,
    CommitDetail detail,
  ) {
    final additions = detail.additions;
    final deletions = detail.deletions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings(
                    'history.filesChanged',
                    args: {'count': detail.totalFiles},
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (additions > 0 || deletions > 0)
                CommitStats(additions: additions, deletions: deletions),
            ],
          ),
          if (detail.filesTruncated) ...[
            const SizedBox(height: 4),
            Text(
              strings(
                'history.filesTruncated',
                args: {
                  'shown': detail.files.length,
                  'total': detail.totalFiles,
                },
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fileTile(
    ThemeData theme,
    AppStrings strings,
    CommitDetail detail,
    CommitFileChange file,
  ) {
    final codeFont = currentCodeFontStyle().fontFamily;
    final hasStats = file.additions > 0 || file.deletions > 0;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: CommitStatusBadge(status: file.status),
      title: Text(
        file.path,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(fontFamily: codeFont),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (file.oldPath != null)
            Text(
              strings('history.renamedFrom', args: {'path': file.oldPath}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (hasStats || file.binary) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                if (hasStats)
                  CommitStats(
                    additions: file.additions,
                    deletions: file.deletions,
                    compact: true,
                  ),
                if (hasStats && file.binary) const SizedBox(width: 8),
                if (file.binary)
                  Text(
                    strings('updates.binaryFile'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      trailing: Icon(
        Icons.chevron_right,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: () => _openFile(file, detail.shortSha),
    );
  }
}
