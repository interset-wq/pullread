import 'dart:convert';
import 'dart:io';

import '../review/change_review.dart';

/// 一条段落级书签：记住文章里的某个位置（标题 + 全篇滚动比例）。
///
/// 比例而不是像素偏移：字号/屏宽变化后仍能落回附近；标题索引让列表能显示
/// 「在哪一章」，也方便后续按章节聚合。
class Bookmark {
  const Bookmark({
    required this.relativePath,
    required this.fraction,
    required this.title,
    required this.createdAt,
    this.headingIndex,
    this.excerpt,
  });

  final String relativePath;

  /// 全篇滚动比例（0~1），与阅读进度同一套坐标系。
  final double fraction;

  /// 书签所在章节的标题（无标题文档用文件名）。
  final String title;

  /// 章节在 TOC 里的下标；无标题文档为 null。
  final int? headingIndex;

  /// 加书签时视口附近的一小段正文（可缺省，兼容旧书签）。
  final String? excerpt;

  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'p': relativePath,
    'f': fraction,
    't': title,
    'ts': createdAt.toIso8601String(),
    if (headingIndex != null) 'h': headingIndex,
    if (excerpt != null && excerpt!.trim().isNotEmpty) 'e': excerpt!.trim(),
  };

  static Bookmark? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['p'];
    final fraction = raw['f'];
    final title = raw['t'];
    final ts = raw['ts'];
    if (path is! String || path.isEmpty || fraction is! num) return null;
    return Bookmark(
      relativePath: path.replaceAll('\\', '/'),
      fraction: fraction.clamp(0.0, 1.0).toDouble(),
      title: title is String && title.isNotEmpty ? title : path.split('/').last,
      createdAt:
          DateTime.tryParse(ts is String ? ts : '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      headingIndex: raw['h'] is int ? raw['h'] as int : null,
      excerpt: raw['e'] is String && (raw['e'] as String).trim().isNotEmpty
          ? (raw['e'] as String).trim()
          : null,
    );
  }
}

/// 一条「稍后阅读」队列条目：只保存路径、标题和加入时间，不改动仓库。
class ReadingQueueItem {
  const ReadingQueueItem({
    required this.relativePath,
    required this.title,
    required this.addedAt,
  });

  final String relativePath;
  final String title;
  final DateTime addedAt;

  Map<String, Object?> toJson() => {
    'p': relativePath,
    't': title,
    'ts': addedAt.toIso8601String(),
  };

  static ReadingQueueItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['p'];
    if (path is! String || path.isEmpty) return null;
    final normalized = path.replaceAll('\\', '/');
    final title = raw['t'];
    return ReadingQueueItem(
      relativePath: normalized,
      title: title is String && title.trim().isNotEmpty
          ? title.trim()
          : normalized.split('/').last,
      addedAt:
          DateTime.tryParse(raw['ts'] is String ? raw['ts'] as String : '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// 一条合集条目：文章所在相对路径、展示标题与加入时间。
class CollectionItem {
  const CollectionItem({
    required this.relativePath,
    required this.title,
    required this.addedAt,
  });

  final String relativePath;
  final String title;
  final DateTime addedAt;

  Map<String, Object?> toJson() => {
    'p': relativePath,
    't': title,
    'ts': addedAt.toIso8601String(),
  };

  static CollectionItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['p'];
    if (path is! String || path.isEmpty) return null;
    final normalized = path.replaceAll('\\', '/');
    final title = raw['t'];
    return CollectionItem(
      relativePath: normalized,
      title: title is String && title.trim().isNotEmpty
          ? title.trim()
          : normalized.split('/').last,
      addedAt:
          DateTime.tryParse(raw['ts'] is String ? raw['ts'] as String : '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Reading status of a book on the shelf.
enum BookReadingStatus { unread, reading, finished }

/// Persisted shelf metadata for one book root.
///
/// Stored under the repository's `.meta` JSON file, so it survives pulls,
/// restarts and backup/restore together with the rest of the reading state.
/// A null [status] means "infer from progress"; explicit transitions store a
/// concrete value so marking a book unread or finished is respected.
class BookShelfMeta {
  const BookShelfMeta({
    this.status,
    this.pinned = false,
    this.addedAt,
    this.lastOpenedAt,
    this.progress,
    this.format,
  });

  final BookReadingStatus? status;
  final bool pinned;
  final DateTime? addedAt;
  final DateTime? lastOpenedAt;

  /// Last known overall book progress (0..1); refined from chapter progress.
  final double? progress;

  /// Detected book format name (`BookFormat.name`), when known.
  final String? format;

  BookReadingStatus effectiveStatus({required bool hasProgress}) {
    final explicit = status;
    if (explicit != null) return explicit;
    return hasProgress ? BookReadingStatus.reading : BookReadingStatus.unread;
  }

  BookShelfMeta copyWith({
    bool clearStatus = false,
    BookReadingStatus? status,
    bool? pinned,
    DateTime? addedAt,
    DateTime? lastOpenedAt,
    double? progress,
    String? format,
  }) {
    return BookShelfMeta(
      status: clearStatus ? null : (status ?? this.status),
      pinned: pinned ?? this.pinned,
      addedAt: addedAt ?? this.addedAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      progress: progress?.clamp(0.0, 1.0).toDouble() ?? this.progress,
      format: format ?? this.format,
    );
  }

  Map<String, Object?> toJson() => {
    if (status != null) 'status': status!.name,
    if (pinned) 'pinned': true,
    if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
    if (lastOpenedAt != null) 'lastOpenedAt': lastOpenedAt!.toIso8601String(),
    if (progress != null) 'progress': progress,
    if (format != null && format!.isNotEmpty) 'format': format,
  };

  static BookShelfMeta fromJson(Object? raw) {
    if (raw is! Map) return const BookShelfMeta();
    final rawStatus = raw['status'];
    BookReadingStatus? status;
    if (rawStatus is String) {
      for (final value in BookReadingStatus.values) {
        if (value.name == rawStatus) {
          status = value;
          break;
        }
      }
    }
    final rawProgress = raw['progress'];
    return BookShelfMeta(
      status: status,
      pinned: raw['pinned'] == true,
      addedAt: DateTime.tryParse('${raw['addedAt'] ?? ''}'),
      lastOpenedAt: DateTime.tryParse('${raw['lastOpenedAt'] ?? ''}'),
      progress: rawProgress is num
          ? rawProgress.clamp(0.0, 1.0).toDouble()
          : null,
      format: raw['format'] is String && (raw['format'] as String).isNotEmpty
          ? raw['format'] as String
          : null,
    );
  }
}

/// Persisted outcome of the most recent failed background or manual sync.
class SyncIssue {
  const SyncIssue({
    required this.message,
    required this.diverged,
    required this.at,
  });

  final String message;

  /// True when local and remote histories diverged and fast-forward is
  /// impossible; the repository needs a re-clone to resume updates.
  final bool diverged;

  final DateTime at;
}

/// 仓库元数据（纯本地展示用）：克隆来源、分支、最近打开的文件。
/// 存于 `<reposRoot>/.meta/<仓库名>.json` —— 刻意放在克隆仓库之外，
/// 不污染只读仓库内容，pull 也不会触碰它。
class RepoMeta {
  const RepoMeta({
    this.url,
    this.branch,
    this.lastOpened,
    this.syncedAt,
    this.credentialId,
    this.syncIssue,
    this.pinned = false,
  });

  final String? url;
  final String? branch;
  final String? lastOpened;

  /// Whether the repository is pinned to the top of the home list.
  final bool pinned;

  /// Recent successful sync (clone or pull) time; shown on repo cards.
  final DateTime? syncedAt;

  /// Identifier of the saved credential used for private repositories.
  /// Contains only `host[:port]/username`, never the token or password.
  final String? credentialId;

  /// Details of the latest failed sync, cleared by the next success.
  final SyncIssue? syncIssue;

  /// 一条最近阅读记录（全局）。
  const RepoMeta.recent({
    required this.lastOpened,
    this.url,
    this.branch,
    this.syncedAt,
    this.credentialId,
    this.syncIssue,
    this.pinned = false,
  });

  /// 进度/收藏/历史条目数量上限，防止 meta 文件无限膨胀。
  static const _maxEntries = 50;

  /// 最近阅读固定保留条数（设置页不再提供滑杆调整）。
  static const int recentsCapacity = 30;

  /// 最近更新标记的条目上限（超过整体清空）。
  static const _maxRecentChanges = 200;

  static File _file(String repoRoot) {
    final name = repoRoot.split(Platform.pathSeparator).last;
    final reposRoot = Directory(repoRoot).parent.path;
    return File(
      '$reposRoot${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}$name.json',
    );
  }

  /// 卡片展示的远端来源：host + /owner/repo。
  String get source {
    final u = url;
    if (u == null || u.isEmpty) return '';
    try {
      final uri = Uri.parse(u);
      final path = uri.path.replaceFirst(RegExp(r'\.git$'), '');
      return uri.host.isEmpty
          ? path.replaceAll(RegExp(r'^/'), '')
          : '${uri.host}$path';
    } on Object {
      return u;
    }
  }

  static Map<String, dynamic> _readRaw(String repoRoot) {
    final f = _file(repoRoot);
    if (!f.existsSync()) return <String, dynamic>{};
    try {
      final d = jsonDecode(f.readAsStringSync());
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } on Object {
      return <String, dynamic>{};
    }
  }

  /// Reads one optional string field, ignoring values with a corrupted type.
  static String? _readString(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    return value is String ? value : null;
  }

  /// Copies a JSON map field, tolerating missing or malformed containers.
  static Map<String, dynamic> _readMap(Object? raw) {
    if (raw is! Map) return <String, dynamic>{};
    return <String, dynamic>{
      for (final entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }

  /// Copies a JSON string-list field, skipping entries with a corrupted type.
  static List<String> _readStringList(Object? raw) =>
      raw is List ? raw.whereType<String>().toList() : <String>[];

  /// Returns a JSON list field, or an empty list for missing/malformed data.
  static List<Object?> _readList(Object? raw) =>
      raw is List ? raw : const <Object?>[];

  static void _write(String repoRoot, Map<String, dynamic> raw) {
    try {
      final f = _file(repoRoot);
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode(raw));
    } on Object {
      // 元数据仅用于展示，写失败不影响功能
    }
  }

  static RepoMeta? read(String repoRoot) {
    final raw = _readRaw(repoRoot);
    if (raw.isEmpty) return null;
    final message = _readString(raw, 'syncError');
    return RepoMeta(
      url: _readString(raw, 'url'),
      branch: _readString(raw, 'branch'),
      lastOpened: _readString(raw, 'lastOpened'),
      syncedAt: DateTime.tryParse(_readString(raw, 'syncedAt') ?? ''),
      credentialId: _readString(raw, 'credentialId'),
      syncIssue: message != null && message.isNotEmpty
          ? SyncIssue(
              message: message,
              diverged: raw['syncDiverged'] == true,
              at:
                  DateTime.tryParse(_readString(raw, 'syncErrorAt') ?? '') ??
                  DateTime.fromMillisecondsSinceEpoch(0),
            )
          : null,
      pinned: raw['pinned'] == true,
    );
  }

  /// 仓库置顶（仓库置顶）：存于本仓库 meta，
  /// 随 RepoMeta.remove 与仓库一并消失，无需单独清理。
  static bool isPinned(String repoRoot) => _readRaw(repoRoot)['pinned'] == true;

  /// 切换置顶状态，返回切换后的值。
  static bool togglePin(String repoRoot) {
    final raw = _readRaw(repoRoot);
    final v = !(raw['pinned'] == true);
    raw['pinned'] = v;
    _write(repoRoot, raw);
    return v;
  }

  /// 记录克隆来源。`branch` 传克隆后从 HEAD 读到的真实分支（读不到就不写），
  /// 不再是调用方猜的默认分支。
  static void writeClone(
    String repoRoot, {
    required String url,
    String? branch,
    String? credentialId,
  }) {
    final raw = _readRaw(repoRoot);
    raw['url'] = url;
    if (branch != null && branch.isNotEmpty) {
      raw['branch'] = branch;
    }
    if (credentialId != null && credentialId.isNotEmpty) {
      raw['credentialId'] = credentialId;
    } else {
      raw.remove('credentialId');
    }
    raw['syncedAt'] = DateTime.now().toIso8601String();
    raw.remove('syncError');
    raw.remove('syncErrorAt');
    raw.remove('syncDiverged');
    _write(repoRoot, raw);
  }

  static void touchLastOpened(String repoRoot, String relativePath) {
    final raw = _readRaw(repoRoot);
    raw['lastOpened'] = relativePath;
    _write(repoRoot, raw);
  }

  /// 记录一次成功同步（pull 之后调用，克隆时已由 writeClone 写入）。
  static void touchSynced(String repoRoot) {
    final raw = _readRaw(repoRoot);
    raw['syncedAt'] = DateTime.now().toIso8601String();
    raw.remove('syncError');
    raw.remove('syncErrorAt');
    raw.remove('syncDiverged');
    _write(repoRoot, raw);
  }

  /// Persists a failed sync so background failures stay visible until resolved.
  static void recordSyncFailure(
    String repoRoot, {
    required String message,
    required bool diverged,
    DateTime? at,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    final raw = _readRaw(repoRoot);
    raw['syncError'] = trimmed.length > 300
        ? '${trimmed.substring(0, 299)}…'
        : trimmed;
    raw['syncDiverged'] = diverged;
    raw['syncErrorAt'] = (at ?? DateTime.now()).toIso8601String();
    _write(repoRoot, raw);
  }

  static SyncIssue? readSyncIssue(String repoRoot) {
    final raw = _readRaw(repoRoot);
    final message = _readString(raw, 'syncError');
    if (message == null || message.isEmpty) return null;
    return SyncIssue(
      message: message,
      diverged: raw['syncDiverged'] == true,
      at:
          DateTime.tryParse(_readString(raw, 'syncErrorAt') ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  static void clearSyncIssue(String repoRoot) {
    final raw = _readRaw(repoRoot);
    if (raw.remove('syncError') == null &&
        raw['syncErrorAt'] == null &&
        raw['syncDiverged'] == null) {
      return;
    }
    raw.remove('syncErrorAt');
    raw.remove('syncDiverged');
    _write(repoRoot, raw);
  }

  /// Updates the recorded remote URL after the reader switches remotes.
  static void setUrl(String repoRoot, String url) {
    final raw = _readRaw(repoRoot);
    raw['url'] = url;
    _write(repoRoot, raw);
  }

  /// Per-article footer paging override: `null` follows the global setting.
  static bool? readChapterPagingOverride(String repoRoot, String relativePath) {
    final map = _readRaw(repoRoot)['chapterPaging'];
    if (map is! Map) return null;
    return map[relativePath.replaceAll('\\', '/')] is bool
        ? map[relativePath.replaceAll('\\', '/')] as bool
        : null;
  }

  static void setChapterPagingOverride(
    String repoRoot,
    String relativePath,
    bool? value,
  ) {
    final path = relativePath.replaceAll('\\', '/');
    final raw = _readRaw(repoRoot);
    final map = <String, bool>{
      if (raw['chapterPaging'] is Map)
        for (final entry in (raw['chapterPaging'] as Map).entries)
          if (entry.key is String && entry.value is bool)
            entry.key as String: entry.value as bool,
    };
    if (value == null) {
      map.remove(path);
    } else {
      map[path] = value;
    }
    if (map.isEmpty) {
      raw.remove('chapterPaging');
    } else {
      raw['chapterPaging'] = map;
    }
    _write(repoRoot, raw);
  }

  /// 切换分支成功后更新记录的分支名（卡片/详情展示用）。
  static void setBranch(String repoRoot, String branch) {
    final raw = _readRaw(repoRoot);
    raw['branch'] = branch;
    _write(repoRoot, raw);
  }

  /// 记录 pull 带来的文件变更（「更新后的阅读感知」打标数据）与本次变更
  /// 审阅快照。覆盖同名打标；超过 [_maxRecentChanges] 条时整体清空——打标只是
  /// 提示，不是账本，与其算淘汰不如提示"这轮更新很多"。
  static void setRecentChanges(
    String repoRoot,
    Iterable<RepoChange> changes, {
    String? fromCommit,
    String? toCommit,
    DateTime? at,
  }) {
    final raw = _readRaw(repoRoot);
    final list = changes.toList();
    final map = <String, String>{
      if (raw['recentChanges'] is Map)
        for (final e in (raw['recentChanges'] as Map).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
    };
    for (final c in list) {
      map[c.path] = c.code;
    }
    if (map.length > _maxRecentChanges) {
      map.clear();
    }
    raw['recentChanges'] = map;
    if (list.isNotEmpty) {
      final review = ChangeReview(
        createdAt: at ?? DateTime.now(),
        fromCommit: fromCommit,
        toCommit: toCommit,
        files: list.take(kMaxReviewFiles).toList(),
      );
      raw['review'] = review.toJson();
    }
    _write(repoRoot, raw);
  }

  /// 未读的更新标记：相对路径（`/` 分隔）→ 'a' 新增 / 'm' 修改 / 'd' 删除。
  static Map<String, String> readRecentChanges(String repoRoot) {
    final raw = _readRaw(repoRoot)['recentChanges'];
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    };
  }

  /// 最近一次 pull 的变更审阅快照（含行数摘要、diff 与已审阅状态）。
  static ChangeReview? readReview(String repoRoot) =>
      ChangeReview.fromJson(_readRaw(repoRoot)['review']);

  /// 打开/阅读某文件后清除它的更新标记，并在审阅快照中标记为已查看。
  static void clearRecentChange(String repoRoot, String relativePath) {
    final path = relativePath.replaceAll('\\', '/');
    final raw = _readRaw(repoRoot);
    var changed = false;
    final map = raw['recentChanges'];
    if (map is Map && map.remove(path) != null) {
      raw['recentChanges'] = map;
      changed = true;
    }
    final review = ChangeReview.fromJson(raw['review']);
    if (review != null &&
        review.fileFor(path) != null &&
        !review.isReviewed(path)) {
      raw['review'] = review
          .copyWith(reviewed: {...review.reviewed, path})
          .toJson();
      changed = true;
    }
    if (changed) _write(repoRoot, raw);
  }

  /// 一次清空本仓库的全部更新标记（更新收件箱的「全部已读」），并将快照里的
  /// 所有文件标记为已查看。
  static void clearRecentChanges(String repoRoot) {
    final raw = _readRaw(repoRoot);
    var changed = false;
    if (raw.remove('recentChanges') != null) changed = true;
    final review = ChangeReview.fromJson(raw['review']);
    if (review != null && review.reviewedCount < review.files.length) {
      raw['review'] = review
          .copyWith(
            reviewed: {...review.reviewed, ...review.files.map((f) => f.path)},
          )
          .toJson();
      changed = true;
    }
    if (changed) _write(repoRoot, raw);
  }

  /// 单仓库书签上限：超出丢弃最旧的。
  static const _maxBookmarks = 100;

  /// 读取本仓库书签，最新的在前；损坏条目跳过。
  static List<Bookmark> readBookmarks(String repoRoot) {
    final raw = _readRaw(repoRoot)['bookmarks'];
    if (raw is! List) return const [];
    final out = [for (final item in raw) ?Bookmark.fromJson(item)]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  /// 添加书签：同一文件 1% 以内的位置视为同一条（更新时间与标题），
  /// 超过上限丢弃最旧的。
  static void addBookmark(String repoRoot, Bookmark bookmark) {
    final raw = _readRaw(repoRoot);
    final list = [
      for (final item in _readList(raw['bookmarks'])) ?Bookmark.fromJson(item),
    ];
    const epsilon = 0.01;
    list.removeWhere(
      (b) =>
          b.relativePath == bookmark.relativePath &&
          (b.fraction - bookmark.fraction).abs() < epsilon,
    );
    list.insert(0, bookmark);
    if (list.length > _maxBookmarks) {
      list.removeRange(_maxBookmarks, list.length);
    }
    raw['bookmarks'] = [for (final b in list) b.toJson()];
    _write(repoRoot, raw);
  }

  /// 给刚创建的书签补上正文摘录（创建与 WebView 回传摘录是异步的）。
  /// 找到并写入返回 true。
  static bool updateBookmarkExcerpt(
    String repoRoot,
    String relativePath,
    DateTime createdAt,
    String excerpt,
  ) {
    final trimmed = excerpt.trim();
    if (trimmed.isEmpty) return false;
    final raw = _readRaw(repoRoot);
    final rawList = raw['bookmarks'];
    if (rawList is! List) return false;
    final list = [for (final item in rawList) ?Bookmark.fromJson(item)];
    final targetMicros = createdAt.microsecondsSinceEpoch;
    var changed = false;
    for (var i = 0; i < list.length; i++) {
      final b = list[i];
      if (b.relativePath != relativePath ||
          b.createdAt.microsecondsSinceEpoch != targetMicros) {
        continue;
      }
      list[i] = Bookmark(
        relativePath: b.relativePath,
        fraction: b.fraction,
        title: b.title,
        createdAt: b.createdAt,
        headingIndex: b.headingIndex,
        excerpt: trimmed,
      );
      changed = true;
      break;
    }
    if (!changed) return false;
    raw['bookmarks'] = [for (final b in list) b.toJson()];
    _write(repoRoot, raw);
    return true;
  }

  /// 删除一条书签（按文件 + 创建时间定位）。
  static void removeBookmark(String repoRoot, Bookmark bookmark) {
    final raw = _readRaw(repoRoot);
    final rawList = raw['bookmarks'];
    if (rawList is! List) return;
    final list = [for (final item in rawList) ?Bookmark.fromJson(item)];
    final before = list.length;
    list.removeWhere(
      (b) =>
          b.relativePath == bookmark.relativePath &&
          b.createdAt == bookmark.createdAt,
    );
    if (list.length == before) return;
    raw['bookmarks'] = [for (final b in list) b.toJson()];
    _write(repoRoot, raw);
  }

  /// 读取文章的已保存进度，返回 (比例 0~1, 最近标题索引)。
  /// 兼容旧数据：只存了比例（num）时标题索引为 null。
  static (double, int?) readProgressInfo(String repoRoot, String relativePath) {
    final map = _readMap(_readRaw(repoRoot)['progress']);
    final v = map[relativePath.replaceAll('\\', '/')];
    if (v is num) return (v.clamp(0.0, 1.0).toDouble(), null);
    if (v is Map) {
      final rawFraction = v['f'];
      final f = rawFraction is num
          ? rawFraction.clamp(0.0, 1.0).toDouble()
          : 0.0;
      final h = v['h'] is int ? v['h'] as int : null;
      return (f, h);
    }
    return (0.0, null);
  }

  /// 保存文章进度：比例（兜底）+ 最近标题索引（恢复时按段落锚点
  /// 定位，比纯比例更准——字号/窗口变化导致的布局高度漂移不影响
  /// 标题的位置）。
  static void saveProgressInfo(
    String repoRoot,
    String relativePath,
    double fraction,
    int? headingIndex,
  ) {
    final raw = _readRaw(repoRoot);
    final map = _readMap(raw['progress']);
    map[relativePath.replaceAll('\\', '/')] = {
      'f': fraction,
      if (headingIndex != null && headingIndex >= 0) 'h': headingIndex,
    };
    raw['progress'] = map;
    _write(repoRoot, raw);
  }

  /// Persisted read-aloud segment index for a note or book chapter.
  ///
  /// Stored in `.meta` next to reading progress so resuming narration after
  /// leaving the page or restarting the app returns to the same paragraph.
  static int? readReadAloudPosition(String repoRoot, String relativePath) {
    final map = _readRaw(repoRoot)['readAloud'];
    if (map is! Map) return null;
    final value = map[relativePath.replaceAll('\\', '/')];
    if (value is int && value >= 0) return value;
    if (value is Map) {
      final index = value['i'];
      if (index is int && index >= 0) return index;
    }
    return null;
  }

  static void saveReadAloudPosition(
    String repoRoot,
    String relativePath,
    int index,
  ) {
    final raw = _readRaw(repoRoot);
    final map = _readMap(raw['readAloud']);
    map[relativePath.replaceAll('\\', '/')] = {'i': index < 0 ? 0 : index};
    raw['readAloud'] = map;
    _write(repoRoot, raw);
  }

  static void clearReadAloudPosition(String repoRoot, String relativePath) {
    final raw = _readRaw(repoRoot);
    final map = raw['readAloud'];
    if (map is! Map) return;
    final key = relativePath.replaceAll('\\', '/');
    if (!map.containsKey(key)) return;
    map.remove(key);
    raw['readAloud'] = map;
    _write(repoRoot, raw);
  }

  /// 书级进度：只记「上次读到哪一章」，章内比例由单篇进度派生。
  static String? readBookProgress(String repoRoot, String bookRootPath) {
    final map = _readRaw(repoRoot)['bookProgress'];
    if (map is! Map) return null;
    final value = map[_bookKey(bookRootPath)];
    if (value is String && value.isNotEmpty) {
      return value.replaceAll('\\', '/');
    }
    if (value is Map && value['p'] is String) {
      final path = value['p'] as String;
      return path.isEmpty ? null : path.replaceAll('\\', '/');
    }
    return null;
  }

  /// All persisted last-read chapter paths keyed by normalized book root.
  static Map<String, String> readAllBookProgress(String repoRoot) {
    final map = _readRaw(repoRoot)['bookProgress'];
    if (map is! Map) return const {};
    final out = <String, String>{};
    for (final entry in map.entries) {
      if (entry.key is! String) continue;
      final value = entry.value;
      String? path;
      if (value is String && value.isNotEmpty) {
        path = value;
      } else if (value is Map && value['p'] is String) {
        path = value['p'] as String;
      }
      if (path == null || path.isEmpty) continue;
      out[_bookKey(entry.key as String)] = path.replaceAll('\\', '/');
    }
    return out;
  }

  static void saveBookProgress(
    String repoRoot,
    String bookRootPath,
    String chapterPath, {
    double? fraction,
  }) {
    final raw = _readRaw(repoRoot);
    final map = _readMap(raw['bookProgress']);
    final key = _bookKey(bookRootPath);
    final normalized = chapterPath.replaceAll('\\', '/');
    map[key] = {
      'p': normalized,
      if (fraction != null) 'f': fraction.clamp(0.0, 1.0),
    };
    raw['bookProgress'] = map;
    final shelf = _readBookShelfMap(raw);
    final existing = BookShelfMeta.fromJson(shelf[key]);
    shelf[key] = existing
        .copyWith(
          status: BookReadingStatus.reading,
          lastOpenedAt: DateTime.now(),
          progress: fraction,
        )
        .toJson();
    raw['bookShelf'] = shelf;
    _write(repoRoot, raw);
  }

  static Map<String, dynamic> _readBookShelfMap(Map<String, dynamic> raw) {
    final existing = raw['bookShelf'];
    if (existing is Map<String, dynamic>) return existing;
    if (existing is Map) {
      return {
        for (final entry in existing.entries) '${entry.key}': entry.value,
      };
    }
    return <String, dynamic>{};
  }

  /// Reads persisted shelf metadata for every book root in this repository.
  static Map<String, BookShelfMeta> readAllBookShelfMeta(String repoRoot) {
    final map = _readRaw(repoRoot)['bookShelf'];
    if (map is! Map) return const {};
    return {
      for (final entry in map.entries)
        if (entry.key is String)
          _bookKey(entry.key as String): BookShelfMeta.fromJson(entry.value),
    };
  }

  static BookShelfMeta readBookShelfMeta(String repoRoot, String bookRootPath) {
    final map = _readRaw(repoRoot)['bookShelf'];
    if (map is! Map) return const BookShelfMeta();
    return BookShelfMeta.fromJson(map[_bookKey(bookRootPath)]);
  }

  static void saveBookShelfMeta(
    String repoRoot,
    String bookRootPath,
    BookShelfMeta meta,
  ) {
    final raw = _readRaw(repoRoot);
    final shelf = _readBookShelfMap(raw);
    shelf[_bookKey(bookRootPath)] = meta.toJson();
    raw['bookShelf'] = shelf;
    _write(repoRoot, raw);
  }

  static BookShelfMeta updateBookShelfMeta(
    String repoRoot,
    String bookRootPath,
    BookShelfMeta Function(BookShelfMeta current) update,
  ) {
    final current = readBookShelfMeta(repoRoot, bookRootPath);
    final next = update(current);
    saveBookShelfMeta(repoRoot, bookRootPath, next);
    return next;
  }

  static void setBookStatus(
    String repoRoot,
    String bookRootPath,
    BookReadingStatus status,
  ) {
    updateBookShelfMeta(repoRoot, bookRootPath, (current) {
      return current.copyWith(
        status: status,
        progress: switch (status) {
          BookReadingStatus.finished => 1.0,
          BookReadingStatus.unread => 0.0,
          BookReadingStatus.reading => current.progress,
        },
      );
    });
  }

  /// Toggles the pinned flag for [bookRootPath] and returns the new value.
  static bool toggleBookPinned(String repoRoot, String bookRootPath) {
    final next = updateBookShelfMeta(
      repoRoot,
      bookRootPath,
      (current) => current.copyWith(pinned: !current.pinned),
    );
    return next.pinned;
  }

  static String _bookKey(String bookRootPath) {
    final normalized = bookRootPath
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty && part != '.')
        .join('/');
    return normalized;
  }

  /// 书单缓存：最近一次发现的书根列表（电子书模式切换器的即时初值）。
  /// 只作展示加速，发现逻辑每次仍以真实文件为准重算并回写。
  static List<Map<String, dynamic>>? readBookRootsCache(String repoRoot) {
    final list = _readRaw(repoRoot)['bookRoots'];
    if (list is! List) return null;
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static void saveBookRootsCache(
    String repoRoot,
    List<Map<String, dynamic>> roots,
  ) {
    final raw = _readRaw(repoRoot);
    raw['bookRoots'] = roots;
    _write(repoRoot, raw);
  }

  /// 每本书的目录编号开关（rootPath → bool），未设置返回 null
  /// （由全局 `AppPrefs.tocNumbering` 决定默认值）。
  static bool? readBookNumbering(String repoRoot, String rootPath) {
    final map = _readRaw(repoRoot)['bookNumbering'];
    if (map is! Map) return null;
    final value = map[rootPath];
    return value is bool ? value : null;
  }

  static void saveBookNumbering(
    String repoRoot,
    String rootPath,
    bool numbering,
  ) {
    final raw = _readRaw(repoRoot);
    final map = <String, dynamic>{};
    final existing = raw['bookNumbering'];
    if (existing is Map) {
      for (final entry in existing.entries) {
        map['${entry.key}'] = entry.value;
      }
    }
    map[rootPath] = numbering;
    raw['bookNumbering'] = map;
    _write(repoRoot, raw);
  }

  /// 读取文章的已保存滚动进度（0~1 的比例位置），无记录返回 null。
  static double? readProgress(String repoRoot, String relativePath) {
    final (f, _) = readProgressInfo(repoRoot, relativePath);
    return f > 0 ? f : null;
  }

  /// 全部有阅读记录的文件：相对路径 → 0~1。仓库页用它展示阅读状态。
  static Map<String, double> readAllProgress(String repoRoot) {
    final map = _readRaw(repoRoot)['progress'];
    if (map is! Map) return const {};
    final out = <String, double>{};
    for (final entry in map.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final value = entry.value;
      if (value is num) {
        out[key.replaceAll('\\', '/')] = value.clamp(0.0, 1.0).toDouble();
      } else if (value is Map && value['f'] is num) {
        out[key.replaceAll('\\', '/')] = (value['f'] as num)
            .clamp(0.0, 1.0)
            .toDouble();
      }
    }
    return out;
  }

  /// 文章是否已收藏。
  static bool isStarred(String repoRoot, String relativePath) {
    final list = _readRaw(repoRoot)['starred'];
    return list is List && list.contains(relativePath.replaceAll('\\', '/'));
  }

  /// 切换收藏状态，返回切换后的状态。
  static bool toggleStar(String repoRoot, String relativePath) {
    final raw = _readRaw(repoRoot);
    final key = relativePath.replaceAll('\\', '/');
    final list = _readStringList(raw['starred']);
    if (!list.remove(key)) list.insert(0, key);
    raw['starred'] = list;
    _write(repoRoot, raw);
    return list.contains(key);
  }

  /// 全仓库收藏列表（按收藏先后，新的在前）。
  static List<String> starredFiles(String repoRoot) =>
      _readStringList(_readRaw(repoRoot)['starred']);

  static const _maxReadingQueue = 100;

  static List<ReadingQueueItem> _decodeReadingQueue(Object? raw) {
    if (raw is! List) return <ReadingQueueItem>[];
    final out = <ReadingQueueItem>[];
    for (final item in raw) {
      final parsed = ReadingQueueItem.fromJson(item);
      if (parsed != null &&
          !out.any((entry) => entry.relativePath == parsed.relativePath)) {
        out.add(parsed);
      }
    }
    out.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return out;
  }

  /// 某来源的稍后阅读队列（按加入时间倒序）。
  static List<ReadingQueueItem> readReadingQueue(String repoRoot) =>
      _decodeReadingQueue(_readRaw(repoRoot)['readingQueue']);

  /// 某篇文章是否在稍后阅读队列中。
  static bool isInReadingQueue(String repoRoot, String relativePath) {
    final key = relativePath.replaceAll('\\', '/');
    return readReadingQueue(repoRoot).any((item) => item.relativePath == key);
  }

  /// 切换稍后阅读队列状态，返回切换后是否在队列中。
  static bool toggleReadingQueue(
    String repoRoot,
    String relativePath, {
    String? title,
  }) {
    final key = relativePath.replaceAll('\\', '/');
    final raw = _readRaw(repoRoot);
    final list = _decodeReadingQueue(raw['readingQueue']);
    final existing = list.indexWhere((item) => item.relativePath == key);
    if (existing >= 0) {
      list.removeAt(existing);
      raw['readingQueue'] = [for (final item in list) item.toJson()];
      _write(repoRoot, raw);
      return false;
    }
    final trimmed = title?.trim() ?? '';
    list.insert(
      0,
      ReadingQueueItem(
        relativePath: key,
        title: trimmed.isNotEmpty ? trimmed : key.split('/').last,
        addedAt: DateTime.now(),
      ),
    );
    if (list.length > _maxReadingQueue) {
      list.removeRange(_maxReadingQueue, list.length);
    }
    raw['readingQueue'] = [for (final item in list) item.toJson()];
    _write(repoRoot, raw);
    return true;
  }

  /// 从稍后阅读队列移除指定文章，返回是否删除了条目。
  static bool removeReadingQueue(String repoRoot, String relativePath) {
    final key = relativePath.replaceAll('\\', '/');
    final raw = _readRaw(repoRoot);
    final list = _decodeReadingQueue(raw['readingQueue']);
    final before = list.length;
    list.removeWhere((item) => item.relativePath == key);
    if (list.length == before) return false;
    raw['readingQueue'] = [for (final item in list) item.toJson()];
    _write(repoRoot, raw);
    return true;
  }

  static const _maxCollections = 50;
  static const _maxCollectionItems = 200;

  static String _normalizeCollectionName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');

  static Map<String, List<CollectionItem>> _decodeCollections(Object? raw) {
    final out = <String, List<CollectionItem>>{};
    if (raw is! Map) return out;
    for (final entry in raw.entries) {
      if (entry.key is! String) continue;
      final name = _normalizeCollectionName(entry.key as String);
      if (name.isEmpty) continue;
      final items = <CollectionItem>[];
      final value = entry.value;
      if (value is List) {
        for (final item in value) {
          final parsed = CollectionItem.fromJson(item);
          if (parsed != null &&
              items.length < _maxCollectionItems &&
              !items.any((e) => e.relativePath == parsed.relativePath)) {
            items.add(parsed);
          }
        }
      }
      if (items.isEmpty) continue;
      items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      out[name] = items;
    }
    return out;
  }

  static Map<String, List<CollectionItem>> readCollections(String repoRoot) =>
      _decodeCollections(_readRaw(repoRoot)['collections']);

  /// 本仓库的合集名称（按名称排序，忽略大小写）。
  static List<String> collectionNames(String repoRoot) =>
      readCollections(repoRoot).keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  static String? _findCollectionKey(
    Map<String, List<CollectionItem>> map,
    String name,
  ) {
    final normalized = _normalizeCollectionName(name);
    if (normalized.isEmpty) return null;
    final lower = normalized.toLowerCase();
    for (final key in map.keys) {
      if (key.toLowerCase() == lower) return key;
    }
    return null;
  }

  /// 某篇文章是否在指定名字的合集中（合集名不区分大小写）。
  static bool isInCollection(
    String repoRoot,
    String name,
    String relativePath,
  ) {
    final key = relativePath.replaceAll('\\', '/');
    final map = readCollections(repoRoot);
    final nameKey = _findCollectionKey(map, name);
    if (nameKey == null) return false;
    return map[nameKey]!.any((item) => item.relativePath == key);
  }

  /// 加入合集；返回是否新增成功（名称为空、数量超限或已存在时返回 false）。
  static bool addToCollection(
    String repoRoot,
    String name,
    String relativePath, {
    String? title,
  }) {
    final normalizedName = _normalizeCollectionName(name);
    final key = relativePath.replaceAll('\\', '/');
    if (normalizedName.isEmpty || key.isEmpty) return false;
    final raw = _readRaw(repoRoot);
    final map = _decodeCollections(raw['collections']);
    final existingKey = _findCollectionKey(map, normalizedName);
    final nameKey = existingKey ?? normalizedName;
    if (existingKey == null && map.length >= _maxCollections) return false;
    final items = map[nameKey] ?? <CollectionItem>[];
    if (items.any((item) => item.relativePath == key)) return false;
    final trimmed = title?.trim() ?? '';
    items.insert(
      0,
      CollectionItem(
        relativePath: key,
        title: trimmed.isNotEmpty ? trimmed : key.split('/').last,
        addedAt: DateTime.now(),
      ),
    );
    if (items.length > _maxCollectionItems) {
      items.removeRange(_maxCollectionItems, items.length);
    }
    map[nameKey] = items;
    raw['collections'] = {
      for (final entry in map.entries)
        entry.key: [for (final item in entry.value) item.toJson()],
    };
    _write(repoRoot, raw);
    return true;
  }

  /// 切换文章在合集里的状态，返回切换后是否在合集中。
  static bool toggleInCollection(
    String repoRoot,
    String name,
    String relativePath, {
    String? title,
  }) {
    final normalizedName = _normalizeCollectionName(name);
    if (normalizedName.isEmpty) return false;
    if (isInCollection(repoRoot, normalizedName, relativePath)) {
      removeFromCollection(repoRoot, normalizedName, relativePath);
      return false;
    }
    addToCollection(repoRoot, normalizedName, relativePath, title: title);
    return isInCollection(repoRoot, normalizedName, relativePath);
  }

  /// 从合集移除一篇文章，空合集自动删除；返回是否发生变更。
  static bool removeFromCollection(
    String repoRoot,
    String name,
    String relativePath,
  ) {
    final key = relativePath.replaceAll('\\', '/');
    final raw = _readRaw(repoRoot);
    final map = _decodeCollections(raw['collections']);
    final nameKey = _findCollectionKey(map, name);
    if (nameKey == null) return false;
    final items = map[nameKey]!;
    final before = items.length;
    items.removeWhere((item) => item.relativePath == key);
    if (items.length == before) return false;
    if (items.isEmpty) {
      map.remove(nameKey);
    } else {
      map[nameKey] = items;
    }
    raw['collections'] = {
      for (final entry in map.entries)
        entry.key: [for (final item in entry.value) item.toJson()],
    };
    _write(repoRoot, raw);
    return true;
  }

  /// 删除整个合集；返回是否存在并被删除。
  static bool removeCollection(String repoRoot, String name) {
    final raw = _readRaw(repoRoot);
    final map = _decodeCollections(raw['collections']);
    final nameKey = _findCollectionKey(map, name);
    if (nameKey == null) return false;
    map.remove(nameKey);
    raw['collections'] = {
      for (final entry in map.entries)
        entry.key: [for (final item in entry.value) item.toJson()],
    };
    _write(repoRoot, raw);
    return true;
  }

  /// 记录一次阅读到全局最近阅读（去重、新的在前、限量）。
  ///
  /// 每条格式 `来源名<TAB>相对路径<TAB>ISO8601 时间`，跨来源聚合展示；
  /// 时间字段用于把 Git 仓库与本地镜像的最近阅读合并排序（旧条目没有该
  /// 字段，解析时允许为空）。
  ///
  /// [recentsRoot] 用于本地文件夹镜像：镜像根目录不是 Git 仓库，
  /// 无法像仓库那样从 `.git` 推断出上级目录，调用方显式传入
  /// `<docs>/local`，让所有镜像共用一份全局记录。
  static void pushRecent(
    String repoRoot,
    String relativePath, {
    int limit = recentsCapacity,
    String? recentsRoot,
  }) {
    final name = repoRoot.split(Platform.pathSeparator).last;
    final key = '$name\t${relativePath.replaceAll('\\', '/')}';
    final entry = '$key\t${DateTime.now().toIso8601String()}';
    final f = _recentsFile(recentsRoot ?? repoRoot);
    final raw = _readJson(f);
    final list = _readStringList(raw['recents']);
    list.removeWhere((e) => _recentKey(e) == key);
    list.insert(0, entry);
    final cap = limit.clamp(1, _maxEntries);
    if (list.length > cap) {
      list.removeRange(cap, list.length);
    }
    raw['recents'] = list;
    _writeJson(f, raw);
  }

  /// 条目去掉时间后的 `来源名<TAB>相对路径`（用于去重）。
  static String _recentKey(String entry) {
    final first = entry.indexOf('\t');
    if (first < 0) return entry;
    final second = entry.indexOf('\t', first + 1);
    return second < 0 ? entry : entry.substring(0, second);
  }

  /// 清空全局最近阅读。
  static void clearRecents(String reposRoot) {
    final f = _recentsFile(reposRoot);
    if (f.existsSync()) {
      try {
        f.deleteSync();
      } on Object {
        // 忽略
      }
    }
  }

  /// 来源根目录下所有来源（仓库 + 本地镜像）的收藏总数。
  ///
  /// 设置页「清空收藏」用它显示数量；按 `.meta/*.json` 统计，避免逐目录扫描。
  static int countStars(String sourcesRoot) {
    final metaDir = Directory('$sourcesRoot${Platform.pathSeparator}.meta');
    if (!metaDir.existsSync()) return 0;
    var total = 0;
    for (final f in metaDir.listSync(followLinks: false)) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final list = _readJson(f)['starred'];
      if (list is List) total += list.length;
    }
    return total;
  }

  /// 清空所有来源的收藏。
  ///
  /// 仓库与本地镜像的元数据都放在来源根的 `.meta/<name>.json`，直接按文件
  /// 清理即可；旧实现只遍历带 `.git` 的目录，本地文件夹的收藏永远清不掉。
  static void clearAllStars(String reposRoot) {
    final metaDir = Directory('$reposRoot${Platform.pathSeparator}.meta');
    if (!metaDir.existsSync()) return;
    for (final f in metaDir.listSync(followLinks: false)) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final raw = _readJson(f);
      if (!raw.containsKey('starred')) continue;
      raw['starred'] = <String>[];
      _writeJson(f, raw);
    }
  }

  /// 全局最近阅读列表（旧→新按文件内顺序，新的在前），每条为
  /// (仓库名, 相对路径)；需要跨来源按时间排序时用 [readRecentEntries]。
  static List<(String, String)> readRecents(String reposRoot) => [
    for (final e in readRecentEntries(reposRoot)) (e.repoName, e.relativePath),
  ];

  /// 全局最近阅读条目，含记录时间（旧条目为 null）。
  ///
  /// 每个来源根目录（`<repos>/`、`<docs>/local/`）各有一份
  /// `.meta/recents.json`；首页合并两份后按时间倒序展示。
  static List<({String repoName, String relativePath, DateTime? at})>
  readRecentEntries(String reposRoot) {
    final out = <({String repoName, String relativePath, DateTime? at})>[];
    for (final entry in _readStringList(
      _readJson(_recentsFile(reposRoot))['recents'],
    )) {
      final first = entry.indexOf('\t');
      if (first < 0) continue;
      final second = entry.indexOf('\t', first + 1);
      out.add((
        repoName: entry.substring(0, first),
        relativePath: second < 0
            ? entry.substring(first + 1)
            : entry.substring(first + 1, second),
        at: second < 0 ? null : DateTime.tryParse(entry.substring(second + 1)),
      ));
    }
    return out;
  }

  static Map<String, dynamic> _readJson(File f) {
    if (!f.existsSync()) return <String, dynamic>{};
    try {
      final d = jsonDecode(f.readAsStringSync());
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } on Object {
      return <String, dynamic>{};
    }
  }

  static void _writeJson(File f, Map<String, dynamic> raw) {
    try {
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode(raw));
    } on Object {
      // 元数据仅用于展示，写失败不影响功能
    }
  }

  /// 全局最近阅读文件：`<reposRoot>/.meta/recents.json`。
  /// repoRoot 可传仓库目录（取其父级）或 repos 根目录本身。
  static File _recentsFile(String repoOrReposRoot) {
    final p = repoOrReposRoot;
    final reposRoot = Directory('$p${Platform.pathSeparator}.git').existsSync()
        ? Directory(p).parent.path
        : p;
    return File(
      '$reposRoot${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}recents.json',
    );
  }

  static void remove(String repoRoot) {
    try {
      final f = _file(repoRoot);
      if (f.existsSync()) f.deleteSync();
    } on Object {
      // 忽略
    }
  }
}
