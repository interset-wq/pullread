import 'dart:io';
import 'dart:isolate';

/// 在后台 isolate 检测仓库能力，避免在 UI isolate 读写文件。
Future<RepoCapabilities> detectRepoCapabilitiesInBackground(String repoRoot) =>
    Isolate.run(() => RepoCapabilities.detect(repoRoot));

/// `.gitmodules` 里的一条子模块声明。
class SubmoduleEntry {
  const SubmoduleEntry({required this.name, required this.path, this.url});

  final String name;
  final String path;
  final String? url;
}

/// 仓库能力提示：子模块未初始化与 Git LFS 使用情况。
///
/// 只读取仓库根目录的 `.gitmodules` / `.gitattributes` 并检查子模块目录是否为
/// 空，不做递归扫描，也不联网或执行 git 子模块/LFS 命令（离线只读）。
class RepoCapabilities {
  const RepoCapabilities({
    this.submodules = const [],
    this.uninitializedSubmodules = const [],
    this.usesLfs = false,
  });

  static const empty = RepoCapabilities();

  /// `.gitmodules` 中声明的全部子模块。
  final List<SubmoduleEntry> submodules;

  /// 目录不存在或为空（libgit2 克隆不会初始化子模块）的子模块路径。
  final List<String> uninitializedSubmodules;

  /// `.gitattributes` 是否配置了 `filter=lfs`。
  final bool usesLfs;

  bool get hasNotices => uninitializedSubmodules.isNotEmpty || usesLfs;

  static RepoCapabilities detect(String repoRoot) {
    final submodules = parseGitmodules(_readRootFile(repoRoot, '.gitmodules'));
    final uninitialized = <String>[];
    for (final sub in submodules) {
      final dir = Directory(
        '$repoRoot${Platform.pathSeparator}'
        '${sub.path.replaceAll('/', Platform.pathSeparator)}',
      );
      if (_isUninitializedSubmodule(dir)) uninitialized.add(sub.path);
    }
    final usesLfs = usesGitLfs(_readRootFile(repoRoot, '.gitattributes'));
    return RepoCapabilities(
      submodules: submodules,
      uninitializedSubmodules: uninitialized,
      usesLfs: usesLfs,
    );
  }

  static bool _isUninitializedSubmodule(Directory dir) {
    try {
      if (!dir.existsSync()) return true;
      // 只看子模块根目录一层：空目录即未初始化；有内容视为已检出。
      return dir.listSync(followLinks: false).isEmpty;
    } on Object {
      return true;
    }
  }

  static String _readRootFile(String repoRoot, String name) {
    try {
      final file = File('$repoRoot${Platform.pathSeparator}$name');
      if (!file.existsSync()) return '';
      // .gitmodules/.gitattributes 都很小；限制大小避免异常文件拖垮 UI。
      final length = file.lengthSync();
      if (length <= 0 || length > 2 * 1024 * 1024) return '';
      return file.readAsStringSync();
    } on Object {
      return '';
    }
  }
}

/// 解析 `.gitmodules`（ini 风格，忽略注释与未知键）。
///
/// 支持 `[submodule "name"]` 段、`key = value` 键值、行内 `#`/`;` 注释、CRLF 与
/// 值两侧的引号；缺 `path` 的段忽略。
List<SubmoduleEntry> parseGitmodules(String content) {
  final entries = <SubmoduleEntry>[];
  String? name;
  String? path;
  String? url;

  void flush() {
    final currentName = name;
    final currentPath = path;
    if (currentName != null && currentPath != null && currentPath.isNotEmpty) {
      entries.add(
        SubmoduleEntry(name: currentName, path: currentPath, url: url),
      );
    }
    path = null;
    url = null;
  }

  final lines = content
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  for (final raw in lines) {
    final line = _stripIniComment(raw).trim();
    if (line.isEmpty) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      flush();
      final header = line.substring(1, line.length - 1).trim();
      if (!header.toLowerCase().startsWith('submodule')) {
        name = null;
        continue;
      }
      final match = RegExp(r'^submodule\s+"(.*)"$').firstMatch(header);
      name = match?.group(1) ?? '';
      continue;
    }
    if (name == null) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim().toLowerCase();
    final value = _unquote(line.substring(eq + 1).trim());
    if (key == 'path') {
      path = value.replaceAll('\\', '/');
    } else if (key == 'url') {
      url = value;
    }
  }
  flush();
  return entries;
}

String _stripIniComment(String line) {
  // 引号内的 #/; 不算注释
  var inQuote = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      inQuote = !inQuote;
    } else if (!inQuote && (ch == '#' || ch == ';')) {
      // 行首或前面有空白的注释；`filter=lfs` 一类不会有这些字符
      if (i == 0 || line[i - 1].trim().isEmpty) {
        return line.substring(0, i);
      }
    }
  }
  return line;
}

String _unquote(String value) {
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    return value.substring(1, value.length - 1);
  }
  return value;
}

/// `.gitattributes` 是否启用了 Git LFS 过滤器（`filter=lfs`）。
///
/// 只匹配未被 `#` 注释的属性行；`diff=lfs`、`merge=lfs` 常与 `filter=lfs`
/// 同行出现，但单独出现不算启用 LFS。
bool usesGitLfs(String gitattributes) {
  for (final raw in gitattributes.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    // 第一个字段是匹配模式，之后是空白分隔的属性
    final match = RegExp(
      r'(?:^|\s)filter\s*=\s*lfs(?:\s|$)',
      caseSensitive: false,
    ).firstMatch(line);
    if (match != null) return true;
  }
  return false;
}
