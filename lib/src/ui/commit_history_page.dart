import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../git/commit_history.dart';
import '../i18n/app_strings.dart';
import 'commit_detail_page.dart';
import 'commit_history_widgets.dart';
import 'code_font.dart';

/// Offline commit history for a local Git repository, newest first.
///
/// Mirrors the GitHub mobile experience: branch header, commit rows with
/// avatar, summary, author, relative time and short SHA, plus paging and pull
/// to refresh.
class CommitHistoryPage extends StatefulWidget {
  const CommitHistoryPage({required this.repoRoot, super.key});

  final String repoRoot;

  @override
  State<CommitHistoryPage> createState() => _CommitHistoryPageState();
}

class _CommitHistoryPageState extends State<CommitHistoryPage> {
  final List<CommitSummary> _commits = [];
  String? _branch;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadFailed = false;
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
        _loadFailed = false;
      });
    }
    try {
      final slice = await loadCommitHistory(widget.repoRoot);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _commits
          ..clear()
          ..addAll(slice.commits);
        _branch = slice.currentBranch;
        _hasMore = slice.hasMore;
        _loading = false;
      });
    } on Object {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final seq = _loadSeq;
    setState(() => _loadingMore = true);
    try {
      final slice = await loadCommitHistory(
        widget.repoRoot,
        skip: _commits.length,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        final seen = {for (final c in _commits) c.sha};
        _commits.addAll(slice.commits.where((c) => seen.add(c.sha)));
        _branch = slice.currentBranch ?? _branch;
        _hasMore = slice.hasMore && slice.commits.isNotEmpty;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(context.s('history.loadFailed'))));
    }
  }

  void _openCommit(CommitSummary commit) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CommitDetailPage(repoRoot: widget.repoRoot, summary: commit),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return Scaffold(
      appBar: AppBar(title: Text(strings('history.title'))),
      body: _buildBody(context, strings),
    );
  }

  Widget _buildBody(BuildContext context, AppStrings strings) {
    if (_loading && _commits.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed && _commits.isEmpty) {
      return _errorState(context, strings);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: _commits.isEmpty
          ? _emptyState(context, strings)
          : _list(context, strings),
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
              strings('history.loadFailed'),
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

  Widget _emptyState(BuildContext context, AppStrings strings) {
    final theme = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 120),
        Icon(
          Icons.history,
          size: 44,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            strings('history.empty'),
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _list(BuildContext context, AppStrings strings) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: _commits.length + 2,
          separatorBuilder: (_, index) =>
              index == 0 ? const SizedBox.shrink() : const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == 0) return _branchHeader(theme, strings);
            final commitIndex = index - 1;
            if (commitIndex < _commits.length) {
              return _commitRow(context, theme, strings, _commits[commitIndex]);
            }
            return _footer(theme, strings);
          },
        ),
      ),
    );
  }

  Widget _branchHeader(ThemeData theme, AppStrings strings) {
    final branch = _branch;
    return Container(
      width: double.infinity,
      color: theme.colorScheme.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Icon(
            branch == null ? Icons.call_split : Icons.account_tree_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              branch ?? strings('history.detachedHead'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _commitRow(
    BuildContext context,
    ThemeData theme,
    AppStrings strings,
    CommitSummary commit,
  ) {
    final summary = commit.summary.trim().isEmpty
        ? strings('history.noSummary')
        : commit.summary.trim();
    final author = commit.authorName.trim().isEmpty
        ? '?'
        : commit.authorName.trim();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CommitAvatar(name: author, email: commit.authorEmail),
      title: Text(
        summary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          '$author · ${commitRelativeTime(commit.time, strings)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (commit.isMerge) ...[
            Tooltip(
              message: strings('history.merge'),
              child: Icon(
                Icons.merge_type,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            commit.shortSha,
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: currentCodeFontStyle().fontFamily,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      onTap: () => _openCommit(commit),
    );
  }

  Widget _footer(ThemeData theme, AppStrings strings) {
    if (!_hasMore) {
      return const SizedBox(height: 8);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Center(
        child: _loadingMore
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            : OutlinedButton(
                onPressed: _loadMore,
                child: Text(strings('history.loadMore')),
              ),
      ),
    );
  }
}
