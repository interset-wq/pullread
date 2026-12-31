part of 'home_feed.dart';

/// 最近阅读条目：保留来源目录、相对路径与记录时间。
class HomeRecentEntry {
  const HomeRecentEntry({
    required this.source,
    required this.relativePath,
    required this.isLocal,
    this.at,
  });

  final Directory source;
  final String relativePath;
  final bool isLocal;
  final DateTime? at;

  String get repoName => _baseName(source.path);

  String get fileName => relativePath.split('/').last;

  bool sameFile(HomeRecentEntry other) =>
      source.path == other.source.path && relativePath == other.relativePath;
}

/// 跨来源收藏文章（Git 仓库在前，本地镜像在后，各自按收藏先后）。
///
/// 收藏记录在仓库/镜像被删除、改名后仍留在元数据里；这里只保留磁盘上
/// 仍存在的文件，避免出现点了没反应的「幽灵卡片」。
List<(Directory, String)> collectHomeStarred(
  List<Directory> repos,
  List<Directory> locals,
) {
  final out = <(Directory, String)>[];
  for (final source in [...repos, ...locals]) {
    for (final rel in RepoMeta.starredFiles(source.path)) {
      if (!_sourceFileExists(source, rel)) continue;
      out.add((source, rel));
    }
  }
  return out;
}

/// 跨来源最近阅读（全局新→旧，最多 [limit] 条）。
///
/// 来源目录按名称映射：`recents.json` 只记录来源目录名，Git 仓库名与
/// 本地镜像名撞车时优先取 Git 仓库（调用方打开前仍会校验文件是否存在）。
List<HomeRecentEntry> collectHomeRecentEntries(
  List<Directory> repos,
  List<Directory> locals, {
  required int limit,
}) {
  if (repos.isEmpty && locals.isEmpty) return const [];
  final byName = <String, ({Directory dir, bool isLocal})>{};
  for (final dir in repos) {
    byName.putIfAbsent(_baseName(dir.path), () => (dir: dir, isLocal: false));
  }
  for (final dir in locals) {
    byName.putIfAbsent(_baseName(dir.path), () => (dir: dir, isLocal: true));
  }
  final entries = <({String repoName, String relativePath, DateTime? at})>[];
  for (final root in _sourceRoots(repos, locals)) {
    entries.addAll(RepoMeta.readRecentEntries(root.path));
  }
  entries.sort((a, b) {
    final at = a.at;
    final bt = b.at;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return bt.compareTo(at);
  });
  final out = <HomeRecentEntry>[];
  final seen = <String>{};
  for (final entry in entries) {
    final hit = byName[entry.repoName];
    if (hit == null) continue;
    if (!seen.add('${entry.repoName}\t${entry.relativePath}')) continue;
    // 文件已删除或改名时跳过，不占用 limit 名额
    if (!_sourceFileExists(hit.dir, entry.relativePath)) continue;
    out.add(
      HomeRecentEntry(
        source: hit.dir,
        relativePath: entry.relativePath,
        isLocal: hit.isLocal,
        at: entry.at,
      ),
    );
    if (out.length >= limit) break;
  }
  return out;
}

/// 兼容旧调用：只取 (来源目录, 相对路径)。
List<(Directory, String)> collectHomeRecents(
  List<Directory> repos,
  List<Directory> locals, {
  required int limit,
}) {
  final entries = collectHomeRecentEntries(repos, locals, limit: limit);
  return [for (final e in entries) (e.source, e.relativePath)];
}

/// 最近阅读展示列表：与「继续阅读」当前文件去重，最多 [limit] 条。
List<HomeRecentEntry> homeRecentsForDisplay({
  required List<HomeRecentEntry> all,
  HomeRecentEntry? skip,
  int limit = 5,
}) {
  final out = <HomeRecentEntry>[];
  for (final entry in all) {
    if (skip != null && entry.sameFile(skip)) continue;
    out.add(entry);
    if (out.length >= limit) break;
  }
  return out;
}

/// 各来源的元数据根目录（`repos.first.parent` 与 `locals.first.parent`）。
Iterable<Directory> _sourceRoots(
  List<Directory> repos,
  List<Directory> locals,
) sync* {
  final seen = <String>{};
  for (final first in [
    if (repos.isNotEmpty) repos.first,
    if (locals.isNotEmpty) locals.first,
  ]) {
    final root = first.parent;
    if (seen.add(root.path)) yield root;
  }
}

String _baseName(String path) => path.split(Platform.pathSeparator).last;

/// [relativePath] 在来源目录里是否仍有对应文件。
///
/// 只做单个 stat（首页一次最多几十条），不是递归扫描，可以留在 UI 线程。
bool _sourceFileExists(Directory source, String relativePath) {
  final file = File(
    '${source.path}${Platform.pathSeparator}'
    '${relativePath.replaceAll('/', Platform.pathSeparator)}',
  );
  return file.existsSync();
}

// ── 展示辅助 ────────────────────────────────────────────────────────────────

String homeFileBase(String relativePath) => relativePath.split('/').last;

String homeMonogram(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.substring(0, 1).toUpperCase();
}

/// 缩略章：优先取文件名开头的编号（01/02…），否则取首字母。
String homeChapterLabel(String relativePath) {
  final base = homeFileBase(relativePath);
  final match = RegExp(r'^(\d{1,3})').firstMatch(base);
  if (match != null) return match.group(1)!;
  return homeMonogram(base);
}

String homeRelativeTime(DateTime time, AppStrings strings) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return strings.get('time.justNow');
  if (diff.inHours < 1) {
    return strings.get('time.minutesAgo', args: {'count': diff.inMinutes});
  }
  if (diff.inDays < 1) {
    return strings.get('time.hoursAgo', args: {'count': diff.inHours});
  }
  if (diff.inDays < 30) {
    return strings.get('time.daysAgo', args: {'count': diff.inDays});
  }
  return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
      '${time.day.toString().padLeft(2, '0')}';
}

String homeRecentTimeLabel(DateTime? at, AppStrings strings) =>
    at == null ? '' : homeRelativeTime(at, strings);

/// 用文件体积粗估剩余阅读时间（按每 1600 字节约 1 分钟），仅作氛围数据。
int? estimateRemainingMinutes(int sizeBytes, double fraction) {
  if (sizeBytes <= 0) return null;
  final remaining = sizeBytes * (1 - fraction.clamp(0.0, 1.0));
  final minutes = (remaining / 1600).ceil();
  return minutes.clamp(1, 240);
}
