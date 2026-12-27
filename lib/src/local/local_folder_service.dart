import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:saf/saf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../books/book_index.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import 'ios_folder_access.dart';
import 'mirror_state.dart';

/// 一条本地文件夹记录。
/// [uri] 在 Android 上是 SAF tree URI（content://…，授权一次持久化），
/// 在 iOS 与桌面端是用户选中的目录绝对路径。
class LocalFolder {
  const LocalFolder({required this.uri, required this.name, this.bookmark});

  final String uri;
  final String name;

  /// iOS 的 security-scoped bookmark（base64）。Android/桌面为 null。
  ///
  /// 路径本身在 iOS 沙盒里无法长期访问；书签才是真正的授权凭证，应用
  /// 重启后靠它重新拿到读写权限。
  final String? bookmark;

  /// 持久化编码 `uri||name[||bookmark]`。
  /// URI 与 base64 书签都不含 `||`，可安全切分；旧记录只有前两段。
  static LocalFolder decode(String s) {
    final parts = s.split('||');
    if (parts.length < 2) return LocalFolder(uri: s, name: s);
    return LocalFolder(
      uri: parts[0],
      name: parts[1],
      bookmark: parts.length > 2 && parts[2].isNotEmpty ? parts[2] : null,
    );
  }

  String encode() =>
      bookmark == null ? '$uri||$name' : '$uri||$name||$bookmark';
}

/// 新建/重命名本地笔记的结果。
class LocalNoteResult {
  const LocalNoteResult({
    this.mirrorOk = false,
    this.sourceOk = false,
    this.pending = false,
    this.error,
  });

  /// 镜像侧是否已成功创建/重命名。
  final bool mirrorOk;

  /// 原文件夹（SAF / 路径）是否已同步成功。
  final bool sourceOk;

  /// 镜像成功但原文件夹失败，且已记入待写回队列（新建场景）。
  final bool pending;

  final String? error;

  bool get ok => mirrorOk && sourceOk;
}

/// 本地文件夹服务：系统选择器授权 → 镜像到应用私有目录 → 与 git 仓库
/// 同构地用 RepoPage/MarkdownViewerPage 浏览阅读（渲染、进度、收藏、
/// 导出全部复用，无需为 SAF 单独抽象内容源）。
/// Android 走 SAF（授权目录无真实路径，dart:io 读不到）；桌面走
/// file_selector。镜像标记 `.pullread_local` 用于 RepoPage 识别本地来源。
///
/// 镜像同步是增量的（[MirrorManifest] 记录每个文件的源侧快照），并且
/// 保护「编辑器已保存、但写回原文件夹失败」的文件（[PendingEdits]）：
/// 这些文件的镜像版本在源侧修好之前绝不覆盖——早期实现每次打开都整目录
/// 重建镜像，会把没写回的修改静默冲掉。
class LocalFolderService {
  static const _foldersKey = 'localFolders';
  static const markerName = '.pullread_local';
  static const manifestName = '.pullread_manifest.json';
  static const pendingName = '.pullread_pending.json';

  /// 超大文件（>32MB）视为非笔记资产，不镜像。
  static const maxMirrorBytes = 32 * 1024 * 1024;

  static Future<List<LocalFolder>> listFolders() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return (sp.getStringList(_foldersKey) ?? const <String>[])
          .map(LocalFolder.decode)
          .toList();
    } on Object {
      return const [];
    }
  }

  static Future<void> _saveFolders(List<LocalFolder> folders) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList(
        _foldersKey,
        folders.map((f) => f.encode()).toList(),
      );
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 镜像根目录 `<docs>/local`：与 repos 根并列，互不混入。
  static Future<Directory> mirrorDir(String name) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${docs.path}${Platform.pathSeparator}local'
      '${Platform.pathSeparator}$name',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static bool isLocalMirror(String repoPath) =>
      File('$repoPath${Platform.pathSeparator}$markerName').existsSync();

  /// 找到镜像路径对应的本地文件夹记录（RepoPage 刷新镜像用）。
  static Future<LocalFolder?> matchMirror(String mirrorPath) async {
    for (final f in await listFolders()) {
      if ((await mirrorDir(f.name)).path == mirrorPath) return f;
    }
    return null;
  }

  /// 授权新文件夹并完成首次镜像；用户取消返回 null。
  /// 文件夹名与已有记录重名时自动追加序号（镜像目录按名隔离）。
  ///
  /// 必须申请**写**权限：编辑器保存要写回原文件夹，只给读权限的话
  /// 每次保存都只能落在镜像里（见 [PendingEdits]）。
  static Future<LocalFolder?> addFolder() async {
    final pickedName = await _pick();
    if (pickedName == null) return null;
    final taken = (await listFolders()).map((f) => f.name).toSet();
    var name = pickedName.name;
    var i = 2;
    while (taken.contains(name)) {
      name = '${pickedName.name}-$i';
      i++;
    }
    final folder = LocalFolder(uri: pickedName.uri, name: name);
    await syncFolder(folder);
    await _saveFolders([...await listFolders(), folder]);
    return folder;
  }

  static Future<LocalFolder?> _pick() async {
    if (Platform.isAndroid) {
      final picked = await Saf().pickDirectory(writePermission: true);
      if (picked == null) return null;
      return LocalFolder(uri: picked.uri, name: picked.name);
    }
    if (Platform.isIOS) {
      // 系统文件夹选择器 + security-scoped bookmark；file_selector 的 iOS
      // 实现没有目录选择，也没有持久授权，不能用来做本地文件夹。
      final picked = await IosFolderAccess.pickFolder();
      if (picked == null) return null;
      final name = picked.path.split('/').last;
      return LocalFolder(
        uri: picked.path,
        name: name.isEmpty ? 'folder' : name,
        bookmark: picked.bookmark,
      );
    }
    // 桌面（Windows 预览）：选真实目录，镜像走 dart:io
    final path = await getDirectoryPath();
    if (path == null) return null;
    return LocalFolder(
      uri: path,
      name: path.split(Platform.pathSeparator).last,
    );
  }

  /// 移除授权与镜像（原文件夹不受影响）。
  static Future<void> removeFolder(LocalFolder folder) async {
    try {
      if (Platform.isAndroid) {
        await Saf().releasePersistedPermission(folder.uri);
      } else if (Platform.isIOS) {
        await IosFolderAccess.release(folder.name);
      }
    } on Object {
      // 权限已失效也无碍
    }
    try {
      final mirror = await mirrorDir(folder.name);
      if (mirror.existsSync()) mirror.deleteSync(recursive: true);
      RepoMeta.remove(mirror.path);
      NoteIndexCache.remove(mirror.path);
      BookIndex.remove(mirror.path);
    } on Object {
      // 镜像清理失败无碍
    }
    await _saveFolders(
      (await listFolders()).where((x) => x.uri != folder.uri).toList(),
    );
  }

  /// 增量重建镜像（只重读源侧变化的文件），返回本次实际写入的文件数。
  ///
  /// 先尽力重试上次没写回的修改：写回成功后源侧即最新，增量同步不会
  /// 覆盖镜像里用户的编辑。
  static Future<int> syncFolder(LocalFolder folder) async {
    await retryPending(folder);
    final target = await mirrorDir(folder.name);
    return syncInto(folder, target);
  }

  /// 把 [folder] 的源文件增量同步到 [target]，返回本次实际写入的文件数。
  /// 单独暴露镜像目录是为了让测试能直接指定临时目录（不经过 path_provider）。
  @visibleForTesting
  static Future<int> syncInto(LocalFolder folder, Directory target) async {
    final copied = Platform.isIOS
        ? await _syncIos(folder, target)
        : Platform.isAndroid
        ? await _syncSaf(folder, target)
        : await _syncFromPath(folder, target);
    try {
      await BookIndex.refresh(target.path);
    } on Object {
      // Book index refresh is best-effort.
    }
    return copied;
  }

  /// iOS：先拿安全作用域授权，再按真实路径镜像。
  ///
  /// 授权失败时**不清空镜像**：用户至少还能读上次同步的内容，重新授权后
  /// 再增量同步（与源目录不可读时的处理一致）。
  static Future<int> _syncIos(LocalFolder folder, Directory target) async {
    final scoped = await IosFolderAccess.startAccess(
      name: folder.name,
      bookmark: folder.bookmark,
    );
    if (scoped == null) {
      _writeMarker(target);
      return 0;
    }
    try {
      return await _syncFromPath(
        LocalFolder(uri: scoped.path, name: folder.name),
        target,
      );
    } finally {
      await IosFolderAccess.stopAccess(scoped.path);
    }
  }

  static Future<int> _syncSaf(LocalFolder folder, Directory target) async {
    final manifest = _readManifest(target);
    final pending = _readPending(target);
    final saf = Saf();
    final seen = <String>{};
    var copied = 0;
    var sourceReadable = false;
    try {
      await for (final entry in saf.walk(folder.uri)) {
        final file = entry.file;
        if (file.isDir) continue;
        final rel = _key(entry.relativePath);
        if (!_isMirrorable(_ext(rel))) continue;
        if (file.length > maxMirrorBytes) continue;
        seen.add(rel);
        // 未写回的编辑：保留镜像版本，绝不用源侧旧内容覆盖
        if (pending.contains(rel)) continue;
        final mirrored = File(_abs(target, rel));
        if (mirrored.existsSync() &&
            !manifest.needsCopy(rel, file.length, file.lastModified)) {
          continue;
        }
        try {
          final bytes = await saf.readFileBytes(file.uri);
          await _writeMirror(target, rel, bytes);
        } on Object {
          // 单个文件读取失败（占用/瞬态）时跳过，保留旧镜像，
          // 不推进清单，下次同步再重试。
          continue;
        }
        manifest.record(rel, file.length, file.lastModified);
        copied++;
      }
      sourceReadable = true;
    } on Object {
      // 授权失效/源目录整体不可读：保留现有镜像，只落盘已成功部分。
      sourceReadable = false;
    }
    final pruned = sourceReadable
        ? _prune(target, manifest, pending, seen)
        : false;
    _writeManifest(target, manifest);
    _writePending(target, pending);
    if (pruned) _pruneEmptyDirs(target);
    _writeMarker(target);
    return copied;
  }

  static Future<int> _syncFromPath(LocalFolder folder, Directory target) async {
    final manifest = _readManifest(target);
    final pending = _readPending(target);
    final src = Directory(folder.uri);
    final seen = <String>{};
    var copied = 0;
    var sourceReadable = false;
    try {
      if (src.existsSync()) {
        await for (final e in src.list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = _key(e.path.substring(src.path.length + 1));
          if (!_isMirrorable(_ext(rel))) continue;
          FileStat stat;
          try {
            stat = e.statSync();
          } on Object {
            // 文件刚被移走或无法 stat：保留镜像旧条目，交给下次同步处理
            seen.add(rel);
            continue;
          }
          if (stat.size > maxMirrorBytes) continue;
          seen.add(rel);
          if (pending.contains(rel)) continue;
          final mirrored = File(_abs(target, rel));
          if (mirrored.existsSync() &&
              !manifest.needsCopy(
                rel,
                stat.size,
                stat.modified.millisecondsSinceEpoch,
              )) {
            continue;
          }
          try {
            await _writeMirror(target, rel, await e.readAsBytes());
          } on Object {
            // 单个文件不可读：保留旧镜像，不推进清单
            continue;
          }
          manifest.record(rel, stat.size, stat.modified.millisecondsSinceEpoch);
          copied++;
        }
        sourceReadable = true;
      }
    } on Object {
      // 源目录整体或子目录不可读（授权失效/被移动/权限拒绝）时不要清空
      // 镜像：保留旧内容，用户至少还能读，恢复后增量同步。
      sourceReadable = false;
    }
    final pruned = sourceReadable
        ? _prune(target, manifest, pending, seen)
        : false;
    _writeManifest(target, manifest);
    _writePending(target, pending);
    if (pruned) _pruneEmptyDirs(target);
    _writeMarker(target);
    return copied;
  }

  /// 删除源侧已不存在的镜像文件（待写回的保留），并清理指向已消失
  /// 镜像文件的待写回记录。返回是否发生了删除。
  static bool _prune(
    Directory target,
    MirrorManifest manifest,
    PendingEdits pending,
    Set<String> seen,
  ) {
    var removed = false;
    for (final rel in manifest.stalePaths(seen)) {
      if (pending.contains(rel)) continue;
      try {
        final f = File(_abs(target, rel));
        if (f.existsSync()) {
          f.deleteSync();
          removed = true;
        }
      } on Object {
        // 删除失败（占用/权限）无碍，下次再试
      }
      manifest.remove(rel);
    }
    for (final edit in pending.items.toList()) {
      if (!File(_abs(target, edit.relativePath)).existsSync()) {
        pending.remove(edit.relativePath);
      }
    }
    return removed;
  }

  /// 源文件被删后可能留下空目录，顺手清掉（不影响仍有内容的目录）。
  static void _pruneEmptyDirs(Directory root) {
    try {
      final dirs =
          root
              .listSync(recursive: true, followLinks: false)
              .whereType<Directory>()
              .toList()
            ..sort((a, b) => _depth(b.path).compareTo(_depth(a.path)));
      for (final d in dirs) {
        try {
          if (d.listSync(followLinks: false).isEmpty) d.deleteSync();
        } on Object {
          // 忽略
        }
      }
    } on Object {
      // 忽略
    }
  }

  static int _depth(String path) => path.split(Platform.pathSeparator).length;

  // ---- 待写回（编辑器保存失败） ---------------------------------------

  /// 记录一个写回失败的镜像文件（编辑器保存时调用）。
  ///
  /// [base] 取清单里该文件上次镜像时的源侧快照：下次重试时据此判断
  /// 源文件是否在未写回期间被外部改动（改动过就是冲突，不能盲覆盖）。
  static void markPending(String mirrorPath, String relativePath) {
    final target = Directory(mirrorPath);
    final rel = _key(relativePath);
    final manifest = _readManifest(target);
    final pending = _readPending(target);
    pending.put(PendingEdit(relativePath: rel, base: manifest.stampOf(rel)));
    _writePending(target, pending);
  }

  /// 写回成功后清除记录（编辑器保存成功时调用）。
  static void clearPending(String mirrorPath, String relativePath) {
    final target = Directory(mirrorPath);
    final rel = _key(relativePath);
    final pending = _readPending(target);
    if (!pending.contains(rel)) return;
    pending.remove(rel);
    _writePending(target, pending);
    final manifest = _readManifest(target);
    manifest.remove(rel);
    _writeManifest(target, manifest);
  }

  /// 重试写回所有待写回文件，返回 (成功数, 失败数)。
  ///
  /// [force] 为 true 时忽略冲突检查，直接用镜像内容覆盖源文件。
  static Future<(int, int)> retryPending(
    LocalFolder folder, {
    bool force = false,
  }) async {
    final target = await mirrorDir(folder.name);
    final pending = _readPending(target);
    if (pending.isEmpty) return (0, 0);
    final manifest = _readManifest(target);
    var ok = 0;
    var failed = 0;
    for (final edit in pending.items.toList()) {
      final mirrorFile = File(_abs(target, edit.relativePath));
      if (!mirrorFile.existsSync()) {
        pending.remove(edit.relativePath);
        continue;
      }
      final source = await _sourceStamp(folder, edit.relativePath);
      final base = edit.base ?? manifest.stampOf(edit.relativePath);
      // 源文件消失了（在电脑上删除）视作「未改动」：把修改写回去，
      // 宁可多恢复一个文件，也不静默丢掉用户刚写的内容
      final untouched = source == null || base == null || source == base;
      if (!untouched && !force) {
        pending.markConflict(edit.relativePath);
        failed++;
        continue;
      }
      final written = await writeBack(
        folder,
        edit.relativePath,
        mirrorFile.readAsBytesSync(),
      );
      if (written) {
        pending.remove(edit.relativePath);
        manifest.remove(edit.relativePath);
        ok++;
      } else {
        failed++;
      }
    }
    _writePending(target, pending);
    _writeManifest(target, manifest);
    return (ok, failed);
  }

  /// 当前镜像的待写回文件数（首页/设置页展示用）。
  static int pendingCount(String mirrorPath) =>
      _readPending(Directory(mirrorPath)).length;

  /// 当前镜像的待写回明细。
  static List<PendingEdit> pendingEdits(String mirrorPath) =>
      _readPending(Directory(mirrorPath)).items;

  /// 所有本地文件夹的待写回明细（设置页汇总）。
  static Future<List<(LocalFolder, PendingEdit)>> allPending() async {
    final out = <(LocalFolder, PendingEdit)>[];
    for (final folder in await listFolders()) {
      final dir = await mirrorDir(folder.name);
      for (final edit in _readPending(dir).items) {
        out.add((folder, edit));
      }
    }
    return out;
  }

  static Future<MirrorStamp?> _sourceStamp(
    LocalFolder folder,
    String relativePath,
  ) async {
    final segments = relativePath.split('/');
    if (Platform.isAndroid) {
      try {
        final doc = await Saf().child(folder.uri, segments);
        if (doc == null || doc.isDir) return null;
        return MirrorStamp(doc.length, doc.lastModified);
      } on Object {
        return null;
      }
    }
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null) return null;
      try {
        return _pathStamp(scoped.path, segments);
      } finally {
        await IosFolderAccess.stopAccess(scoped.path);
      }
    }
    return _pathStamp(folder.uri, segments);
  }

  static MirrorStamp? _pathStamp(String root, List<String> segments) {
    final file = File(
      '$root${Platform.pathSeparator}'
      '${segments.join(Platform.pathSeparator)}',
    );
    if (!file.existsSync()) return null;
    final stat = file.statSync();
    return MirrorStamp(stat.size, stat.modified.millisecondsSinceEpoch);
  }

  /// 把镜像内容写回用户授权的原文件夹（编辑器保存与待写回重试共用）。
  static Future<bool> writeBack(
    LocalFolder folder,
    String relativePath,
    List<int> bytes,
  ) async {
    final segments = relativePath.split('/');
    final name = segments.removeLast();
    if (Platform.isAndroid) {
      try {
        var dirUri = folder.uri;
        for (final seg in segments) {
          final d = await Saf().child(dirUri, [seg]);
          if (d == null || !d.isDir) return false;
          dirUri = d.uri;
        }
        await Saf().writeFileBytes(
          dirUri,
          name,
          _mimeOf(name),
          Uint8List.fromList(bytes),
          overwrite: true,
        );
        return true;
      } on Object {
        return false;
      }
    }
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null) return false;
      try {
        return await _writeBackToPath(scoped.path, segments, name, bytes);
      } finally {
        await IosFolderAccess.stopAccess(scoped.path);
      }
    }
    return _writeBackToPath(folder.uri, segments, name, bytes);
  }

  static Future<bool> _writeBackToPath(
    String root,
    List<String> segments,
    String name,
    List<int> bytes,
  ) async {
    try {
      final parentPath = segments.isEmpty
          ? root
          : '$root${Platform.pathSeparator}'
                '${segments.join(Platform.pathSeparator)}';
      // 不替用户在源侧重建目录结构：父目录没了就报失败，留给人工处理
      final parent = Directory(parentPath);
      if (!parent.existsSync()) return false;
      final target = File('$parentPath${Platform.pathSeparator}$name');
      await target.writeAsBytes(bytes, flush: true);
      return true;
    } on Object {
      return false;
    }
  }

  // ---- 新建/重命名笔记（镜像 + 原文件夹同步） -------------------------

  /// 校验并规范化相对镜像根的笔记路径（`/` 分隔）。
  ///
  /// 拒绝绝对路径、`..`/`.`、隐藏段与跨平台非法字符；返回 null 表示无效。
  static String? normalizeRelativeNotePath(String input) {
    final raw = input.trim().replaceAll('\\', '/');
    if (raw.isEmpty || raw.startsWith('/')) return null;
    final parts = raw.split('/');
    for (final part in parts) {
      if (part.isEmpty || part == '.' || part == '..') return null;
      if (part.startsWith('.') || part.endsWith('.')) return null;
      if (RegExp(r'[\x00-\x1F:*?"<>|]').hasMatch(part)) return null;
    }
    return parts.join('/');
  }

  /// 规范化新建/重命名对话框输入的文件名：无 Markdown 扩展名时自动补 `.md`。
  /// 无效（空、隐藏、含路径分隔符或非法字符）返回 null。
  static String? normalizeNoteFileName(String input) {
    var name = input.trim();
    if (name.isEmpty || name == '.' || name == '..') return null;
    if (RegExp(r'[/\\\x00-\x1F:*?"<>|]').hasMatch(name)) return null;
    if (name.startsWith('.') || name.endsWith('.')) return null;
    final lower = name.toLowerCase();
    if (!lower.endsWith('.md') &&
        !lower.endsWith('.markdown') &&
        !lower.endsWith('.mdx')) {
      name = '$name.md';
    }
    return name;
  }

  /// 新建本地笔记：先写镜像，再写原文件夹（必要时创建父目录）。
  /// 原文件夹失败时保留镜像并记入待写回队列，下次同步重试。
  static Future<LocalNoteResult> createNote({
    required LocalFolder? folder,
    required String mirrorRoot,
    required String relativePath,
    List<int> bytes = const [],
    AppStrings strings = AppStrings.en,
  }) async {
    final rel = normalizeRelativeNotePath(relativePath);
    if (rel == null) {
      return LocalNoteResult(error: strings('localNote.error.filenameInvalid'));
    }
    final mirror = Directory(mirrorRoot);
    final target = File(_abs(mirror, rel));
    if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      return LocalNoteResult(error: strings('localNote.error.alreadyExists'));
    }
    if (folder != null && await _sourceExists(folder, rel)) {
      return LocalNoteResult(
        error: strings('localNote.error.sourceAlreadyExists'),
      );
    }
    try {
      await target.create(recursive: true);
      await target.writeAsBytes(bytes, flush: true);
    } on Object catch (e) {
      return LocalNoteResult(
        error: strings('localNote.error.createFailed', args: {'error': e}),
      );
    }
    var sourceOk = false;
    String? error;
    if (folder == null) {
      error = strings('localNote.error.noFolderSavedToMirror');
    } else {
      sourceOk = await _createInSource(folder, rel, bytes);
      if (!sourceOk) error = strings('localNote.error.writeSourceFailed');
    }
    if (sourceOk) {
      clearPending(mirrorRoot, rel);
    } else {
      markPending(mirrorRoot, rel);
    }
    return LocalNoteResult(
      mirrorOk: true,
      sourceOk: sourceOk,
      pending: !sourceOk,
      error: error,
    );
  }

  /// 重命名本地笔记（同目录内）：镜像与原文件夹一起改名。
  ///
  /// 原文件夹重命名失败时回滚镜像改名，避免镜像与源侧路径分叉。
  static Future<LocalNoteResult> renameNote({
    required LocalFolder? folder,
    required String mirrorRoot,
    required String fromRelativePath,
    required String toRelativePath,
    AppStrings strings = AppStrings.en,
  }) async {
    final from = normalizeRelativeNotePath(fromRelativePath);
    final to = normalizeRelativeNotePath(toRelativePath);
    if (from == null || to == null) {
      return LocalNoteResult(error: strings('localNote.error.filenameInvalid'));
    }
    if (from == to) {
      return const LocalNoteResult(mirrorOk: true, sourceOk: true);
    }
    if (_parentOf(from) != _parentOf(to)) {
      return LocalNoteResult(
        error: strings('localNote.error.renameSameDirOnly'),
      );
    }
    if (folder == null) {
      return LocalNoteResult(error: strings('localNote.error.noFolderReadd'));
    }
    final mirror = Directory(mirrorRoot);
    final oldFile = File(_abs(mirror, from));
    final newFile = File(_abs(mirror, to));
    if (!oldFile.existsSync()) {
      return LocalNoteResult(error: strings('localNote.error.sourceMissing'));
    }
    if (FileSystemEntity.typeSync(newFile.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      return LocalNoteResult(error: strings('localNote.error.alreadyExists'));
    }
    if (await _sourceExists(folder, to)) {
      return LocalNoteResult(
        error: strings('localNote.error.sourceAlreadyExists'),
      );
    }
    final manifest = _readManifest(mirror);
    final pending = _readPending(mirror);
    final stamp = manifest.stampOf(from);
    final oldPending = pending[from];
    try {
      oldFile.renameSync(newFile.path);
    } on Object catch (e) {
      return LocalNoteResult(
        error: strings(
          'localNote.error.mirrorRenameFailed',
          args: {'error': e},
        ),
      );
    }
    final sourceFromExists = await _sourceExists(folder, from);
    var pendingResolved = false;
    var sourceRenamed = false;
    bool sourceOk;
    if (sourceFromExists) {
      sourceOk = await _renameSource(folder, from, to);
      sourceRenamed = sourceOk;
      // 重命名前有未写回的编辑：源侧改名后立即把镜像内容写到新名字，
      // 否则旧内容会一直留在源侧，直到下次重试写回。
      if (sourceOk && oldPending != null) {
        sourceOk = await writeBack(folder, to, newFile.readAsBytesSync());
        if (sourceOk) pendingResolved = true;
      }
    } else if (oldPending != null) {
      // 之前新建时源侧写入失败：直接把镜像内容写到新路径。
      sourceOk = await _createInSource(folder, to, newFile.readAsBytesSync());
      pendingResolved = sourceOk;
    } else {
      sourceOk = false;
    }
    if (!sourceOk) {
      if (sourceRenamed) {
        try {
          await _renameSource(folder, to, from);
        } on Object {
          // 源侧回滚失败只能留给用户处理，镜像仍回滚保持原名
        }
      }
      try {
        if (newFile.existsSync() && !oldFile.existsSync()) {
          newFile.renameSync(oldFile.path);
        }
      } on Object {
        // 回滚失败也尽量返回错误；下次同步会按清单处理
      }
      return LocalNoteResult(
        error: strings('localNote.error.sourceRenameFailed'),
      );
    }
    if (stamp != null) {
      manifest.remove(from);
      manifest.record(to, stamp.size, stamp.mtimeMs);
    } else {
      manifest.remove(from);
      manifest.remove(to);
    }
    _writeManifest(mirror, manifest);
    if (oldPending != null && !pendingResolved) {
      pending.remove(from);
      pending.put(
        PendingEdit(
          relativePath: to,
          base: oldPending.base,
          conflict: oldPending.conflict,
        ),
      );
    } else {
      pending.remove(from);
      pending.remove(to);
    }
    _writePending(mirror, pending);
    return const LocalNoteResult(mirrorOk: true, sourceOk: true);
  }

  static String _parentOf(String relativePath) {
    final slash = relativePath.lastIndexOf('/');
    return slash < 0 ? '' : relativePath.substring(0, slash);
  }

  static Future<bool> _sourceExists(
    LocalFolder folder,
    String relativePath,
  ) async {
    final segments = relativePath.split('/');
    if (Platform.isAndroid) {
      try {
        return await Saf().child(folder.uri, segments) != null;
      } on Object {
        return false;
      }
    }
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null) return false;
      try {
        return _pathExists(scoped.path, segments);
      } finally {
        await IosFolderAccess.stopAccess(scoped.path);
      }
    }
    return _pathExists(folder.uri, segments);
  }

  static bool _pathExists(String root, List<String> segments) {
    final path =
        '$root${Platform.pathSeparator}'
        '${segments.join(Platform.pathSeparator)}';
    return FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound;
  }

  static Future<bool> _createInSource(
    LocalFolder folder,
    String relativePath,
    List<int> bytes,
  ) async {
    final segments = relativePath.split('/');
    final name = segments.removeLast();
    if (Platform.isAndroid) {
      try {
        final saf = Saf();
        String dirUri;
        if (segments.isEmpty) {
          dirUri = folder.uri;
        } else {
          final existing = await saf.child(folder.uri, segments);
          if (existing != null) {
            if (!existing.isDir) return false;
            dirUri = existing.uri;
          } else {
            dirUri = (await saf.mkdirp(folder.uri, segments)).uri;
          }
        }
        if (await saf.child(dirUri, [name]) != null) return false;
        final written = await saf.writeFileBytes(
          dirUri,
          name,
          _mimeOf(name),
          Uint8List.fromList(bytes),
          overwrite: false,
        );
        if (written.name != name) {
          // Provider auto-renamed on a race: don't leave a stray copy.
          try {
            await saf.delete(written.uri);
          } on Object {
            // 忽略清理失败
          }
          return false;
        }
        return true;
      } on Object {
        return false;
      }
    }
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null) return false;
      try {
        return _createAtPath(scoped.path, segments, name, bytes);
      } finally {
        await IosFolderAccess.stopAccess(scoped.path);
      }
    }
    return _createAtPath(folder.uri, segments, name, bytes);
  }

  static bool _createAtPath(
    String root,
    List<String> segments,
    String name,
    List<int> bytes,
  ) {
    try {
      final parentPath = segments.isEmpty
          ? root
          : '$root${Platform.pathSeparator}'
                '${segments.join(Platform.pathSeparator)}';
      final parent = Directory(parentPath);
      if (FileSystemEntity.typeSync(parentPath) !=
          FileSystemEntityType.notFound) {
        if (!parent.existsSync()) return false;
      } else {
        parent.createSync(recursive: true);
      }
      final target = File('$parentPath${Platform.pathSeparator}$name');
      if (target.existsSync()) return false;
      target.writeAsBytesSync(bytes, flush: true);
      return true;
    } on Object {
      return false;
    }
  }

  static Future<bool> _renameSource(
    LocalFolder folder,
    String fromRelativePath,
    String toRelativePath,
  ) async {
    final segments = fromRelativePath.split('/');
    final toName = toRelativePath.split('/').last;
    if (Platform.isAndroid) {
      try {
        final saf = Saf();
        final parentSegments = segments.sublist(0, segments.length - 1);
        String dirUri;
        if (parentSegments.isEmpty) {
          dirUri = folder.uri;
        } else {
          final dir = await saf.child(folder.uri, parentSegments);
          if (dir == null || !dir.isDir) return false;
          dirUri = dir.uri;
        }
        final doc = await saf.child(dirUri, [segments.last]);
        if (doc == null || doc.isDir) return false;
        if (await saf.child(dirUri, [toName]) != null) return false;
        final renamed = await saf.rename(doc.uri, toName);
        return renamed.name == toName;
      } on Object {
        return false;
      }
    }
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null) return false;
      try {
        return _renameAtPath(scoped.path, segments, toName);
      } finally {
        await IosFolderAccess.stopAccess(scoped.path);
      }
    }
    return _renameAtPath(folder.uri, segments, toName);
  }

  static bool _renameAtPath(
    String root,
    List<String> segments,
    String newName,
  ) {
    try {
      final parentPath = segments.length == 1
          ? root
          : '$root${Platform.pathSeparator}'
                '${segments.sublist(0, segments.length - 1).join(Platform.pathSeparator)}';
      final oldFile = File(
        '$parentPath${Platform.pathSeparator}${segments.last}',
      );
      final newFile = File('$parentPath${Platform.pathSeparator}$newName');
      if (!oldFile.existsSync() || newFile.existsSync()) return false;
      oldFile.renameSync(newFile.path);
      return true;
    } on Object {
      return false;
    }
  }

  static String _mimeOf(String name) {
    final ext = _ext(name);
    return switch (ext) {
      '.md' || '.markdown' || '.mdx' => 'text/markdown',
      '.txt' || '.log' => 'text/plain',
      '.json' => 'application/json',
      _ => 'application/octet-stream',
    };
  }

  // ---- 镜像文件写入与状态文件 ----------------------------------------

  static Future<void> _writeMirror(
    Directory target,
    String relative,
    List<int> bytes,
  ) async {
    final out = File(_abs(target, relative));
    await out.create(recursive: true);
    await out.writeAsBytes(bytes, flush: true);
  }

  static void _writeMarker(Directory target) {
    try {
      File('${target.path}${Platform.pathSeparator}$markerName')
          .writeAsStringSync('1');
    } on Object {
      // 标记写失败只会让 RepoPage 当普通目录处理，不影响阅读
    }
  }

  static File _stateFile(Directory mirror, String name) =>
      File('${mirror.path}${Platform.pathSeparator}$name');

  static String _readState(File file) {
    try {
      return file.existsSync() ? file.readAsStringSync() : '';
    } on Object {
      return '';
    }
  }

  static void _writeState(File file, String text) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
    } on Object {
      // 状态文件损坏最坏只是多做一次全量镜像，不丢内容
    }
  }

  static MirrorManifest _readManifest(Directory mirror) =>
      MirrorManifest.decode(_readState(_stateFile(mirror, manifestName)));

  static void _writeManifest(Directory mirror, MirrorManifest manifest) =>
      _writeState(_stateFile(mirror, manifestName), manifest.encode());

  static PendingEdits _readPending(Directory mirror) =>
      PendingEdits.decode(_readState(_stateFile(mirror, pendingName)));

  static void _writePending(Directory mirror, PendingEdits pending) =>
      _writeState(_stateFile(mirror, pendingName), pending.encode());

  /// 清单/待写回里的相对路径统一用 `/`；落盘时再转平台分隔符。
  static String _key(String path) => path.replaceAll('\\', '/');

  static String _abs(Directory root, String relative) =>
      '${root.path}${Platform.pathSeparator}'
      '${relative.replaceAll('/', Platform.pathSeparator)}';

  static String _ext(String path) {
    final base = path.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(dot).toLowerCase() : '';
  }

  static bool _isMirrorable(String ext) =>
      NoteScanner.mdExtensions.contains(ext) ||
      NoteScanner.codeExtensions.contains(ext) ||
      NoteScanner.imageExtensions.contains(ext) ||
      NoteScanner.binaryExtensions.contains(ext);
}
