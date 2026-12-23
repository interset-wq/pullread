/// 上次 pull 的变更审阅快照：变更文件、行级统计与 diff 文本。
///
/// 持久化在仓库对应的 `.meta/<仓库名>.json` 的 `review` 字段里，随备份/恢复
/// 一起迁移；仓库内容始终只读，这里只记录审阅状态。
library;

/// 单个快照最多记录的文件数（超过时截断，避免元数据无限膨胀）。
const int kMaxReviewFiles = 200;

/// 单个文件的 diff 文本上限（字符数），超出截断并标记。
const int kMaxReviewDiffChars = 24000;

/// 一次快照的 diff 文本总量上限（字符数）。
const int kMaxReviewTotalDiffChars = 262144;

/// 文件变更类型。
enum ChangeKind { added, modified, deleted }

/// 一条文件变更：路径、类型、增减行数摘要与可选的 unified diff 文本。
class RepoChange {
  const RepoChange({
    required this.path,
    required this.added,
    this.deleted = false,
    this.additions = 0,
    this.deletions = 0,
    this.diff = '',
    this.diffTruncated = false,
    this.binary = false,
  });

  final String path;
  final bool added;
  final bool deleted;
  final int additions;
  final int deletions;
  final String diff;
  final bool diffTruncated;
  final bool binary;

  ChangeKind get kind => deleted
      ? ChangeKind.deleted
      : added
      ? ChangeKind.added
      : ChangeKind.modified;

  /// `.meta` 中紧凑存储用的单字符类型码：a 新增 / d 删除 / m 修改。
  String get code => deleted ? 'd' : (added ? 'a' : 'm');

  bool get hasDiff => diff.isNotEmpty;

  /// 根据 `.meta` 中 recentChanges 的类型码还原一条只含摘要信息的记录。
  static RepoChange fromCode(String path, String code) =>
      RepoChange(path: path, added: code == 'a', deleted: code == 'd');

  Map<String, Object?> toJson() => {
    'p': path,
    'k': code,
    if (additions != 0) 'i': additions,
    if (deletions != 0) 'd': deletions,
    if (diff.isNotEmpty) 'diff': diff,
    if (diffTruncated) 't': true,
    if (binary) 'b': true,
  };

  static RepoChange? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['p'];
    if (path is! String || path.isEmpty) return null;
    final code = raw['k'] is String ? raw['k'] as String : 'm';
    final additions = raw['i'];
    final deletions = raw['d'];
    final diff = raw['diff'];
    return RepoChange(
      path: path.replaceAll('\\', '/'),
      added: code == 'a',
      deleted: code == 'd',
      additions: additions is int && additions > 0 ? additions : 0,
      deletions: deletions is int && deletions > 0 ? deletions : 0,
      diff: diff is String ? diff : '',
      diffTruncated: raw['t'] == true,
      binary: raw['b'] == true,
    );
  }
}

/// 一次 pull 的变更审阅快照。
class ChangeReview {
  const ChangeReview({
    required this.createdAt,
    required this.files,
    this.fromCommit,
    this.toCommit,
    this.reviewed = const <String>{},
  });

  final DateTime createdAt;
  final List<RepoChange> files;
  final String? fromCommit;
  final String? toCommit;

  /// 已审阅/已读的文件路径集合。
  final Set<String> reviewed;

  int get totalAdditions => files.fold(0, (sum, file) => sum + file.additions);

  int get totalDeletions => files.fold(0, (sum, file) => sum + file.deletions);

  int get reviewedCount =>
      files.where((file) => reviewed.contains(file.path)).length;

  bool isReviewed(String path) => reviewed.contains(path);

  RepoChange? fileFor(String path) {
    for (final file in files) {
      if (file.path == path) return file;
    }
    return null;
  }

  /// 未审阅的文件列表；保留快照原始顺序。
  List<RepoChange> get unreviewed => [
    for (final file in files)
      if (!reviewed.contains(file.path)) file,
  ];

  ChangeReview copyWith({Set<String>? reviewed}) => ChangeReview(
    createdAt: createdAt,
    files: files,
    fromCommit: fromCommit,
    toCommit: toCommit,
    reviewed: reviewed ?? this.reviewed,
  );

  Map<String, Object?> toJson() => {
    'at': createdAt.toIso8601String(),
    if (fromCommit != null && fromCommit!.isNotEmpty) 'from': fromCommit,
    if (toCommit != null && toCommit!.isNotEmpty) 'to': toCommit,
    'files': [for (final file in files) file.toJson()],
    if (reviewed.isNotEmpty) 'reviewed': reviewed.toList()..sort(),
  };

  static ChangeReview? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawFiles = raw['files'];
    if (rawFiles is! List) return null;
    final files = <RepoChange>[];
    for (final item in rawFiles) {
      final change = RepoChange.fromJson(item);
      if (change != null && files.length < kMaxReviewFiles) {
        files.add(change);
      }
    }
    if (files.isEmpty) return null;
    final reviewedRaw = raw['reviewed'];
    final reviewed = <String>{
      if (reviewedRaw is List)
        for (final item in reviewedRaw)
          if (item is String && item.isNotEmpty) item.replaceAll('\\', '/'),
    };
    return ChangeReview(
      createdAt:
          DateTime.tryParse(raw['at'] is String ? raw['at'] as String : '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      fromCommit: raw['from'] is String ? raw['from'] as String : null,
      toCommit: raw['to'] is String ? raw['to'] as String : null,
      files: files,
      reviewed: reviewed,
    );
  }
}
