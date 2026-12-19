import 'dart:convert';
import 'dart:io';

import 'annotation.dart';

/// 仓库批注存储。
///
/// 与 RepoMeta 一样放在克隆仓库之外的 `<来源根>/.meta/annotations.json`，
/// 不污染只读仓库、pull 也不会覆盖；顶层按仓库/镜像目录名分块并用
/// `version` 标记 schema，未知字段/损坏条目跳过而不是丢整份数据。
class AnnotationStore {
  const AnnotationStore._();

  static const int schemaVersion = 1;

  static File fileFor(String repoRoot) {
    final normalized = repoRoot.replaceAll(RegExp(r'[\\/]+$'), '');
    final reposRoot = File(normalized).parent.path;
    return File(
      '$reposRoot${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}annotations.json',
    );
  }

  static String _repoKey(String repoRoot) {
    final normalized = repoRoot.replaceAll(RegExp(r'[\\/]+$'), '');
    return normalized.split(RegExp(r'[\\/]')).last;
  }

  static Map<String, dynamic> _readRoot(File file) {
    if (!file.existsSync()) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        final repos = decoded['repos'];
        if (repos is Map<String, dynamic>) return decoded;
      }
    } on Object {
      // 损坏的批注文件按空处理；下一次写入会重建有效 JSON。
    }
    return <String, dynamic>{};
  }

  static void _writeRoot(File file, Map<String, dynamic> root) {
    root['version'] = schemaVersion;
    final repos = root['repos'];
    if (repos is! Map) root['repos'] = <String, dynamic>{};
    file.parent.createSync(recursive: true);
    final temp = File('${file.path}.tmp');
    temp.writeAsStringSync(jsonEncode(root));
    try {
      temp.renameSync(file.path);
    } on Object {
      // 某些文件系统不支持覆盖重命名：退回直接写入并清理临时文件。
      file.writeAsStringSync(jsonEncode(root));
      try {
        if (temp.existsSync()) temp.deleteSync();
      } on Object {
        // 忽略临时文件清理失败
      }
    }
  }

  static List<Annotation> _decodeList(Object? raw) {
    if (raw is! List) return const [];
    return [for (final item in raw) ?Annotation.fromJson(item)];
  }

  static List<Annotation> _readRepo(
    String repoRoot,
    Map<String, dynamic> root,
  ) {
    final repos = root['repos'];
    if (repos is! Map) return const [];
    final entry = repos[_repoKey(repoRoot)];
    if (entry is List) return _decodeList(entry);
    if (entry is Map) return _decodeList(entry['annotations']);
    return const [];
  }

  static void _writeRepo(
    String repoRoot,
    Map<String, dynamic> root,
    List<Annotation> annotations,
  ) {
    final repos = (root['repos'] as Map?)?.cast<String, dynamic>() ?? {};
    repos[_repoKey(repoRoot)] = {
      'annotations': [for (final a in annotations) a.toJson()],
    };
    root['repos'] = repos;
  }

  /// 读取某仓库全部批注（按写入顺序，最新追加在后）。
  static List<Annotation> read(String repoRoot) {
    final file = fileFor(repoRoot);
    return _readRepo(repoRoot, _readRoot(file));
  }

  /// 读取某篇笔记的批注。
  static List<Annotation> readForPath(String repoRoot, String relativePath) {
    final path = relativePath.replaceAll('\\', '/');
    return [
      for (final a in read(repoRoot))
        if (a.relativePath == path) a,
    ];
  }

  static Annotation? findById(String repoRoot, String id) {
    for (final a in read(repoRoot)) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// 新增批注；同一 id 已存在时覆盖。
  static void add(String repoRoot, Annotation annotation) {
    final file = fileFor(repoRoot);
    final root = _readRoot(file);
    final list = [..._readRepo(repoRoot, root)];
    final index = list.indexWhere((a) => a.id == annotation.id);
    if (index >= 0) {
      list[index] = annotation;
    } else {
      list.add(annotation);
    }
    _writeRepo(repoRoot, root, list);
    _writeRoot(file, root);
  }

  /// 更新已有批注，返回是否找到并写入。
  static bool update(String repoRoot, Annotation annotation) {
    final file = fileFor(repoRoot);
    final root = _readRoot(file);
    final list = [..._readRepo(repoRoot, root)];
    final index = list.indexWhere((a) => a.id == annotation.id);
    if (index < 0) return false;
    list[index] = annotation;
    _writeRepo(repoRoot, root, list);
    _writeRoot(file, root);
    return true;
  }

  /// 删除批注，返回是否删除了至少一条。
  static bool remove(String repoRoot, String id) {
    final file = fileFor(repoRoot);
    final root = _readRoot(file);
    final list = [..._readRepo(repoRoot, root)];
    final before = list.length;
    list.removeWhere((a) => a.id == id);
    if (list.length == before) return false;
    _writeRepo(repoRoot, root, list);
    _writeRoot(file, root);
    return true;
  }

  /// 清空某仓库的全部批注。
  static void clear(String repoRoot) {
    final file = fileFor(repoRoot);
    final root = _readRoot(file);
    final repos = (root['repos'] as Map?)?.cast<String, dynamic>() ?? {};
    repos.remove(_repoKey(repoRoot));
    root['repos'] = repos;
    _writeRoot(file, root);
  }

  /// 读取一个来源根目录（`<reposRoot>/.meta/annotations.json`）下的全部
  /// 仓库批注，便于跨来源统计与导出。返回 `仓库名 → 批注列表`。
  static Map<String, List<Annotation>> readAllInRoot(String sourcesRoot) {
    final file = File(
      '$sourcesRoot${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}annotations.json',
    );
    final root = _readRoot(file);
    final repos = root['repos'];
    if (repos is! Map) return const {};
    final out = <String, List<Annotation>>{};
    for (final entry in repos.entries) {
      final value = entry.value;
      final list = value is List
          ? _decodeList(value)
          : value is Map
          ? _decodeList(value['annotations'])
          : const <Annotation>[];
      if (list.isNotEmpty) out['${entry.key}'] = list;
    }
    return out;
  }
}
