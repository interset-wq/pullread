import 'dart:isolate';

import 'package:git2dart/git2dart.dart';

/// Commit history page size; each "load more" walks another page.
const int kCommitHistoryPageSize = 40;

/// Maximum files included in one commit detail response.
const int kMaxCommitFiles = 200;

/// Per-file unified diff preview limit (characters).
const int kMaxCommitDiffChars = 24000;

/// Total unified diff preview limit across one commit (characters).
const int kMaxCommitTotalDiffChars = 262144;

/// Change kind of one file in a commit.
enum CommitFileStatus {
  added,
  modified,
  deleted,
  renamed,
  copied,
  typeChanged,
  other,
}

/// Lightweight commit row for the history list.
class CommitSummary {
  const CommitSummary({
    required this.sha,
    required this.summary,
    required this.authorName,
    required this.authorEmail,
    required this.time,
    required this.parentCount,
  });

  final String sha;
  final String summary;
  final String authorName;
  final String authorEmail;
  final DateTime time;
  final int parentCount;

  String get shortSha => sha.length > 7 ? sha.substring(0, 7) : sha;
  bool get isMerge => parentCount > 1;
}

/// One page of commits from HEAD, plus the current branch name.
class CommitHistorySlice {
  const CommitHistorySlice({
    required this.currentBranch,
    required this.commits,
    required this.hasMore,
  });

  /// Current branch short name, or null for detached HEAD.
  final String? currentBranch;
  final List<CommitSummary> commits;
  final bool hasMore;
}

/// One changed file in a commit, with bounded unified diff text.
class CommitFileChange {
  const CommitFileChange({
    required this.path,
    this.oldPath,
    required this.status,
    this.additions = 0,
    this.deletions = 0,
    this.binary = false,
    this.diff = '',
    this.diffTruncated = false,
  });

  final String path;
  final String? oldPath;
  final CommitFileStatus status;
  final int additions;
  final int deletions;
  final bool binary;
  final String diff;
  final bool diffTruncated;

  bool get hasDiff => diff.isNotEmpty;
}

/// Full detail of one commit, including first-parent file changes.
class CommitDetail {
  const CommitDetail({
    required this.sha,
    required this.summary,
    required this.body,
    required this.authorName,
    required this.authorEmail,
    required this.time,
    required this.parents,
    required this.files,
    required this.totalFiles,
  });

  final String sha;
  final String summary;
  final String body;
  final String authorName;
  final String authorEmail;
  final DateTime time;
  final List<String> parents;
  final List<CommitFileChange> files;

  /// Total changed files before [kMaxCommitFiles] truncation.
  final int totalFiles;

  String get shortSha => sha.length > 7 ? sha.substring(0, 7) : sha;
  bool get isMerge => parents.length > 1;
  bool get filesTruncated => files.length < totalFiles;
  int get additions => files.fold(0, (sum, file) => sum + file.additions);
  int get deletions => files.fold(0, (sum, file) => sum + file.deletions);
}

/// Reads commit history and per-commit file diffs offline via libgit2.
///
/// All methods return plain Dart models so they can run inside an isolate.
class CommitHistoryReader {
  /// Load up to [limit] commits reachable from HEAD, newest first.
  /// [hasMore] is true when at least one older commit exists.
  static CommitHistorySlice readCommits(
    String repoRoot, {
    int limit = kCommitHistoryPageSize,
    int skip = 0,
  }) {
    if (limit <= 0) {
      return const CommitHistorySlice(
        currentBranch: null,
        commits: [],
        hasMore: false,
      );
    }
    final offset = skip < 0 ? 0 : skip;
    final repo = Repository.open(repoRoot);
    RevWalk? walker;
    try {
      if (repo.isEmpty || repo.isBranchUnborn) {
        return const CommitHistorySlice(
          currentBranch: null,
          commits: [],
          hasMore: false,
        );
      }
      String? branch;
      if (!repo.isHeadDetached) {
        final head = repo.head;
        try {
          if (head.isBranch) branch = head.shorthand;
        } finally {
          head.free();
        }
      }
      walker = RevWalk(repo);
      walker.sorting({GitSort.time});
      walker.pushHead();
      final raw = walker.walk(limit: offset + limit + 1);
      final hasMore = raw.length > offset + limit;
      final commits = <CommitSummary>[];
      for (var i = 0; i < raw.length; i++) {
        final commit = raw[i];
        try {
          if (i >= offset && i < offset + limit) {
            final author = commit.author;
            try {
              commits.add(
                CommitSummary(
                  sha: commit.oid.sha,
                  summary: commit.summary,
                  authorName: author.name,
                  authorEmail: author.email,
                  time: _timeFromSeconds(author.time),
                  parentCount: commit.parents.length,
                ),
              );
            } finally {
              author.free();
            }
          }
        } finally {
          commit.free();
        }
      }
      return CommitHistorySlice(
        currentBranch: branch,
        commits: commits,
        hasMore: hasMore,
      );
    } finally {
      walker?.free();
      repo.free();
    }
  }

  /// Load full commit metadata and first-parent file diffs for [sha].
  static CommitDetail readCommitDetail(String repoRoot, String sha) {
    final repo = Repository.open(repoRoot);
    try {
      final oid = Oid.fromSHA(repo, sha);
      final commit = Commit.lookup(repo: repo, oid: oid);
      try {
        final author = commit.author;
        final parentOids = commit.parents;
        // Root commit diffs against empty tree (null); merges compare to first
        // parent, matching GitHub's default commit diff.
        Tree? oldTree;
        if (parentOids.isNotEmpty) {
          final parent = Commit.lookup(repo: repo, oid: parentOids.first);
          try {
            oldTree = parent.tree;
          } finally {
            parent.free();
          }
        }
        final newTree = commit.tree;
        final files = <CommitFileChange>[];
        var totalFiles = 0;
        Diff? diff;
        try {
          diff = Diff.treeToTree(
            repo: repo,
            oldTree: oldTree,
            newTree: newTree,
          );
          try {
            diff.findSimilar(
              flags: const {GitDiffFind.renames, GitDiffFind.copies},
            );
          } on Object {
            // Rename detection is best-effort; plain statuses still work.
          }
          final deltas = diff.deltas;
          totalFiles = deltas
              .where(
                (delta) =>
                    delta.status != GitDelta.unmodified &&
                    delta.status != GitDelta.ignored &&
                    delta.status != GitDelta.untracked,
              )
              .length;
          var totalDiffChars = 0;
          for (var i = 0; i < deltas.length; i++) {
            if (files.length >= kMaxCommitFiles) break;
            final delta = deltas[i];
            final status = _mapStatus(delta.status);
            if (status == null) continue;
            final deleted = delta.status == GitDelta.deleted;
            final rawPath = deleted ? delta.oldFile.path : delta.newFile.path;
            final path = rawPath.replaceAll('\\', '/');
            if (path.isEmpty) continue;
            final oldPathRaw = delta.oldFile.path.replaceAll('\\', '/');
            final oldPath =
                (delta.status == GitDelta.renamed ||
                        delta.status == GitDelta.copied) &&
                    oldPathRaw.isNotEmpty &&
                    oldPathRaw != path
                ? oldPathRaw
                : null;
            var binary = deleted
                ? delta.oldFile.flags.contains(GitDiffFlag.binary)
                : delta.newFile.flags.contains(GitDiffFlag.binary);
            var additions = 0;
            var deletions = 0;
            var diffText = '';
            var truncated = false;
            Patch? patch;
            try {
              patch = Patch.fromDiff(diff: diff, index: i);
              // libgit2 fills the binary flag lazily while creating the patch.
              binary = deleted
                  ? delta.oldFile.flags.contains(GitDiffFlag.binary)
                  : delta.newFile.flags.contains(GitDiffFlag.binary);
              final stats = patch.stats;
              additions = stats.insertions;
              deletions = stats.deletions;
              if (!binary && additions + deletions > 0) {
                final remaining = kMaxCommitTotalDiffChars - totalDiffChars;
                if (remaining <= 0) {
                  truncated = true;
                } else {
                  final full = patch.printedText;
                  final limit = kMaxCommitDiffChars < remaining
                      ? kMaxCommitDiffChars
                      : remaining;
                  if (full.length > limit) {
                    diffText = _truncateDiffText(full, limit);
                    truncated = true;
                  } else {
                    diffText = full;
                  }
                  totalDiffChars += diffText.length;
                }
              }
            } on Object {
              // A single file's diff should not hide the rest of the commit.
            } finally {
              patch?.free();
            }
            files.add(
              CommitFileChange(
                path: path,
                oldPath: oldPath,
                status: status,
                additions: additions,
                deletions: deletions,
                binary: binary,
                diff: diffText,
                diffTruncated: truncated,
              ),
            );
          }
        } finally {
          diff?.free();
        }
        try {
          return CommitDetail(
            sha: commit.oid.sha,
            summary: commit.summary,
            body: commit.body.trim(),
            authorName: author.name,
            authorEmail: author.email,
            time: _timeFromSeconds(author.time),
            parents: [for (final parent in parentOids) parent.sha],
            files: files,
            totalFiles: totalFiles,
          );
        } finally {
          author.free();
        }
      } finally {
        commit.free();
      }
    } finally {
      repo.free();
    }
  }

  static CommitFileStatus? _mapStatus(GitDelta status) => switch (status) {
    GitDelta.added => CommitFileStatus.added,
    GitDelta.modified => CommitFileStatus.modified,
    GitDelta.deleted => CommitFileStatus.deleted,
    GitDelta.renamed => CommitFileStatus.renamed,
    GitDelta.copied => CommitFileStatus.copied,
    GitDelta.typechange => CommitFileStatus.typeChanged,
    GitDelta.unmodified || GitDelta.ignored || GitDelta.untracked => null,
    _ => CommitFileStatus.other,
  };

  static DateTime _timeFromSeconds(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

  static String _truncateDiffText(String text, int limit) {
    if (limit <= 0) return '';
    var cut = limit < text.length ? limit : text.length;
    if (cut < text.length) {
      final last = text.codeUnitAt(cut - 1);
      if (last >= 0xD800 && last <= 0xDBFF) cut--;
      final newline = text.lastIndexOf('\n', cut - 1);
      if (newline > limit ~/ 2) cut = newline + 1;
    }
    return text.substring(0, cut);
  }
}

/// Load a page of commit summaries off the UI isolate.
Future<CommitHistorySlice> loadCommitHistory(
  String repoRoot, {
  int limit = kCommitHistoryPageSize,
  int skip = 0,
}) => Isolate.run(
  () => CommitHistoryReader.readCommits(repoRoot, limit: limit, skip: skip),
);

/// Load one commit's files and diffs off the UI isolate.
Future<CommitDetail> loadCommitDetail(String repoRoot, String sha) =>
    Isolate.run(() => CommitHistoryReader.readCommitDetail(repoRoot, sha));
