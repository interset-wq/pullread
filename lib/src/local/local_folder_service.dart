import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:local_folder_mirror/local_folder_mirror.dart'
    hide IosFolderAccess;
import 'package:path_provider/path_provider.dart';
import 'package:saf/saf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../books/book_index.dart';
import '../i18n/app_strings.dart';
import '../git/repo_meta.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import 'ios_folder_access.dart';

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

  LocalFolderGrant toGrant() =>
      LocalFolderGrant(uri: uri, name: name, bookmark: bookmark);

  static LocalFolder fromGrant(LocalFolderGrant grant) =>
      LocalFolder(uri: grant.uri, name: grant.name, bookmark: grant.bookmark);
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
/// 增量镜像、待写回队列和冲突保护由已发布的 `local_folder_mirror` 包
/// 提供；本服务只负责任务层适配：旧的 SharedPreferences 文件夹记录、
/// `<docs>/local/<name>` 镜像布局、`.pullread_*` 状态文件名、iOS 旧通道
/// 书签以及 PullRead 书架/索引清理。
class LocalFolderService {
  static const markerName = '.pullread_local';
  static const manifestName = '.pullread_manifest.json';
  static const pendingName = '.pullread_pending.json';

  /// 超大文件（>32MB）视为非笔记资产，不镜像。
  static const maxMirrorBytes = 32 * 1024 * 1024;

  static final _PrefsFolderStore _store = _PrefsFolderStore();
  static final _PullReadFolderAccess _access = _PullReadFolderAccess();
  static final _PullReadFolderAccess _creatingAccess = _PullReadFolderAccess(
    preserveExistingParents: false,
  );
  static final Map<String, LocalFolderMirror> _mirrors =
      <String, LocalFolderMirror>{};
  static final Map<String, MirrorEngine> _engines = <String, MirrorEngine>{};

  static final MirrorConfig _config = MirrorConfig(
    maxFileSizeBytes: maxMirrorBytes,
    includeHidden: true,
    pathFilter: _isMirrorablePath,
    manifestFileName: manifestName,
    pendingFileName: pendingName,
  );

  static Future<List<LocalFolder>> listFolders() =>
      _PrefsFolderStore.loadFolders();

  static Future<void> _saveFolders(List<LocalFolder> folders) =>
      _PrefsFolderStore.saveFolders(folders);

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
    final picked = await _access.pickFolder();
    if (picked == null) return null;
    final taken = (await listFolders()).map((f) => f.name).toSet();
    var name = picked.name;
    var i = 2;
    while (taken.contains(name)) {
      name = '${picked.name}-$i';
      i++;
    }
    final folder = LocalFolder(
      uri: picked.uri,
      name: name,
      bookmark: picked.bookmark,
    );
    await syncFolder(folder);
    await _saveFolders([...await listFolders(), folder]);
    return folder;
  }

  /// 移除授权与镜像（原文件夹不受影响）。
  static Future<void> removeFolder(LocalFolder folder) async {
    String? mirrorPath;
    try {
      mirrorPath = (await mirrorDir(folder.name)).path;
      final mirror = await _mirrorInstance();
      await mirror.removeFolder(folder.toGrant());
    } on Object {
      // 授权或镜像清理失败不应阻止移除本地记录。
    }
    try {
      await _saveFolders(
        (await listFolders()).where((x) => x.uri != folder.uri).toList(),
      );
    } on Object {
      // 记录保存失败不影响本次移除提示。
    }
    if (mirrorPath != null) {
      try {
        RepoMeta.remove(mirrorPath);
        NoteIndexCache.remove(mirrorPath);
        BookIndex.remove(mirrorPath);
        _engines.remove(_normalizeRoot(mirrorPath));
      } on Object {
        // 镜像清理失败无碍
      }
    }
  }

  /// 增量重建镜像（只重读源侧变化的文件），返回本次实际写入的文件数。
  ///
  /// 包内的 `sync` 会先尽力写回待写回编辑，再增量扫描源侧，避免源侧旧
  /// 内容覆盖镜像里尚未写回的修改。
  static Future<int> syncFolder(LocalFolder folder) async {
    final target = await mirrorDir(folder.name);
    final mirror = await _mirrorInstance();
    final report = await mirror.sync(folder.toGrant());
    _writeMarker(target);
    await _refreshBookIndex(target.path);
    return report.copied;
  }

  /// 把 [folder] 的源文件增量同步到 [target]，返回本次实际写入的文件数。
  /// 单独暴露镜像目录是为了让测试能直接指定临时目录（不经过 path_provider）。
  @visibleForTesting
  static Future<int> syncInto(LocalFolder folder, Directory target) async {
    final engine = _engineForRoot(target.path);
    FolderSession? session;
    try {
      session = await _openSource(folder.toGrant());
    } on Object {
      session = null;
    }
    try {
      final report = await engine.sync(session?.source, retryPending: false);
      _writeMarker(target);
      await _refreshBookIndex(target.path);
      return report.copied;
    } finally {
      await _closeSession(session);
    }
  }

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
    final existing = pending[rel];
    pending.put(
      PendingEdit(
        relativePath: rel,
        base: existing?.base ?? manifest.stampOf(rel),
        conflict: existing?.conflict ?? false,
        moveFrom: existing?.moveFrom,
      ),
    );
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
    final mirror = await _mirrorInstance();
    final report = await mirror.retryPending(folder.toGrant(), force: force);
    var failed = report.failed;
    if (!report.sourceAvailable && failed == 0) {
      // 源侧打不开时包里返回 (0, 0)；旧界面把待写回项都算作失败，
      // 避免设置页误报「没有需要写回的修改」。
      failed = (await mirror.pendingEdits(folder.toGrant())).length;
    }
    return (report.succeeded, failed);
  }

  /// 当前镜像的待写回文件数（首页/设置页展示用）。
  static int pendingCount(String mirrorPath) =>
      _readPending(Directory(mirrorPath)).length;

  /// 当前镜像的待写回明细。
  static List<PendingEdit> pendingEdits(String mirrorPath) =>
      _readPending(Directory(mirrorPath)).items;

  /// 所有本地文件夹的待写回明细（设置页汇总）。
  static Future<List<(LocalFolder, PendingEdit)>> allPending() async {
    final mirror = await _mirrorInstance();
    final items = await mirror.allPending();
    return <(LocalFolder, PendingEdit)>[
      for (final (grant, edit) in items) (LocalFolder.fromGrant(grant), edit),
    ];
  }

  /// 把镜像内容写回用户授权的原文件夹（保留给旧调用方）。
  static Future<bool> writeBack(
    LocalFolder folder,
    String relativePath,
    List<int> bytes,
  ) async {
    final rel = _key(relativePath);
    FolderSession? session;
    try {
      session = await _openSource(folder.toGrant());
      if (session == null) return false;
      return await session.source.writeBytes(rel, bytes, overwrite: true);
    } on Object {
      return false;
    } finally {
      await _closeSession(session);
    }
  }

  /// 编辑器保存：镜像原子落盘并尽量写回源文件夹；源侧失败时由包内
  /// 待写回队列记账（不再由编辑器手工 mark/clear pending）。
  static Future<SaveResult> saveEditInMirror({
    required String mirrorRoot,
    required String relativePath,
    required List<int> bytes,
  }) async {
    final rel = _key(relativePath);
    final folder = await matchMirror(mirrorRoot);
    if (folder != null) {
      final mirror = await _mirrorInstance();
      return mirror.saveEdit(folder.toGrant(), rel, bytes);
    }
    return _engineForRoot(mirrorRoot).saveEdit(null, rel, bytes);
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
    FolderSession? session;
    try {
      if (folder != null) {
        try {
          session = await _openSource(
            folder.toGrant(),
            preserveExistingParents: false,
          );
        } on Object {
          session = null;
        }
        if (session != null) {
          final existing = await _safeSourceStamp(session.source, rel);
          if (existing != null) {
            return LocalNoteResult(
              error: strings('localNote.error.sourceAlreadyExists'),
            );
          }
        }
      }
      final engine = _engineForRoot(mirrorRoot);
      final saved = await engine.saveEdit(session?.source, rel, bytes);
      if (!saved.mirrorOk) {
        return LocalNoteResult(
          error: strings(
            'localNote.error.createFailed',
            args: {'error': saved.error ?? ''},
          ),
        );
      }
      if (folder == null) {
        return LocalNoteResult(
          mirrorOk: true,
          sourceOk: false,
          pending: true,
          error: strings('localNote.error.noFolderSavedToMirror'),
        );
      }
      if (!saved.sourceOk) {
        return LocalNoteResult(
          mirrorOk: true,
          sourceOk: false,
          pending: true,
          error: strings('localNote.error.writeSourceFailed'),
        );
      }
      return const LocalNoteResult(mirrorOk: true, sourceOk: true);
    } finally {
      await _closeSession(session);
    }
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
    FolderSession? session;
    try {
      try {
        session = await _openSource(
          folder.toGrant(),
          preserveExistingParents: false,
        );
      } on Object {
        session = null;
      }
      if (session != null) {
        final existing = await _safeSourceStamp(session.source, to);
        if (existing != null) {
          return LocalNoteResult(
            error: strings('localNote.error.sourceAlreadyExists'),
          );
        }
      }
      final engine = _engineForRoot(mirrorRoot);
      final moved = await engine.rename(
        session?.source,
        from,
        to,
        rollbackOnSourceFailure: true,
      );
      if (moved.ok) {
        return const LocalNoteResult(mirrorOk: true, sourceOk: true);
      }
      if (moved.error == 'source_target_exists') {
        return LocalNoteResult(
          error: strings('localNote.error.sourceAlreadyExists'),
        );
      }
      if (moved.error?.startsWith('mirror_rename_failed') ?? false) {
        return LocalNoteResult(
          error: strings(
            'localNote.error.mirrorRenameFailed',
            args: {'error': moved.error},
          ),
        );
      }
      return LocalNoteResult(
        error: strings('localNote.error.sourceRenameFailed'),
      );
    } finally {
      await _closeSession(session);
    }
  }

  static String _parentOf(String relativePath) {
    final slash = relativePath.lastIndexOf('/');
    return slash < 0 ? '' : relativePath.substring(0, slash);
  }

  // ---- 包适配与状态文件 ------------------------------------------------

  static Future<LocalFolderMirror> _mirrorInstance() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = '${docs.path}${Platform.pathSeparator}local';
    return _mirrors.putIfAbsent(
      root,
      () => LocalFolderMirror(
        mirrorRoot: root,
        folderStore: _store,
        access: _access,
        config: _config,
        mirrorDirectoryName: (name) => name,
      ),
    );
  }

  static String _normalizeRoot(String path) =>
      path.replaceFirst(RegExp(r'[\\/]+$'), '');

  static MirrorEngine _engineForRoot(String mirrorRoot) {
    final normalized = _normalizeRoot(mirrorRoot);
    return _engines.putIfAbsent(
      normalized,
      () =>
          MirrorEngine(mirrorDirectory: Directory(normalized), config: _config),
    );
  }

  static Future<FolderSession?> _openSource(
    LocalFolderGrant grant, {
    bool preserveExistingParents = true,
  }) => (preserveExistingParents ? _access : _creatingAccess).open(grant);

  static Future<void> _closeSession(FolderSession? session) async {
    if (session == null) return;
    try {
      await session.close();
    } on Object {
      // Closing a scope must not mask the operation result.
    }
  }

  static Future<MirrorStamp?> _safeSourceStamp(
    FolderSource source,
    String relativePath,
  ) async {
    try {
      return await source.stamp(relativePath);
    } on Object {
      return null;
    }
  }

  static Future<void> _refreshBookIndex(String path) async {
    try {
      await BookIndex.refresh(path);
    } on Object {
      // Book index refresh is best-effort.
    }
  }

  static void _writeMarker(Directory target) {
    try {
      if (!target.existsSync()) target.createSync(recursive: true);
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

  static bool _isMirrorablePath(String relativePath) =>
      _isMirrorable(_ext(relativePath));
}

/// SharedPreferences 里的旧版本地文件夹记录（`uri||name[||bookmark]`）。
class _PrefsFolderStore implements FolderStore {
  static const _foldersKey = 'localFolders';

  static Future<List<LocalFolder>> loadFolders() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return (sp.getStringList(_foldersKey) ?? const <String>[])
          .map(LocalFolder.decode)
          .toList();
    } on Object {
      return const [];
    }
  }

  static Future<void> saveFolders(List<LocalFolder> folders) async {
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

  @override
  Future<List<LocalFolderGrant>> load() async => <LocalFolderGrant>[
    for (final folder in await loadFolders()) folder.toGrant(),
  ];

  @override
  Future<void> save(List<LocalFolderGrant> folders) => saveFolders(
    <LocalFolder>[for (final grant in folders) LocalFolder.fromGrant(grant)],
  );
}

/// 旧版 iOS 通道（`pullread/folder` + `pullread.folder.bookmark.*`）与包内
/// Android SAF / 桌面实现的桥梁，避免迁移既有文件夹记录时丢失书签授权。
class _PullReadFolderAccess implements FolderAccess {
  _PullReadFolderAccess({this.preserveExistingParents = true});

  final bool preserveExistingParents;
  final FolderAccess _android = AndroidSafFolderAccess();
  static const FolderAccess _desktop = DesktopFolderAccess();

  FolderAccess get _delegate {
    if (Platform.isAndroid) return _android;
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      return _desktop;
    }
    throw UnsupportedError(
      'local_folder_mirror does not support this platform.',
    );
  }

  FolderSession _wrap(FolderSession session) {
    if (!preserveExistingParents) return session;
    return FolderSession(
      grant: session.grant,
      source: _ParentPreservingSource(session.source),
      onClose: session.close,
    );
  }

  @override
  Future<LocalFolderGrant?> pickFolder() async {
    if (Platform.isIOS) {
      final picked = await IosFolderAccess.pickFolder();
      if (picked == null || picked.path.isEmpty) return null;
      final name = picked.path.split('/').last;
      return LocalFolderGrant(
        uri: picked.path,
        name: name.isEmpty ? 'folder' : name,
        bookmark: picked.bookmark,
      );
    }
    return _delegate.pickFolder();
  }

  @override
  Future<FolderSession?> open(LocalFolderGrant folder) async {
    if (Platform.isIOS) {
      final scoped = await IosFolderAccess.startAccess(
        name: folder.name,
        bookmark: folder.bookmark,
      );
      if (scoped == null || scoped.path.isEmpty) return null;
      final updated = folder.copyWith(
        uri: scoped.path,
        bookmark: scoped.bookmark ?? folder.bookmark,
      );
      return _wrap(
        FolderSession(
          grant: updated,
          source: PathFolderSource(scoped.path),
          onClose: () => IosFolderAccess.stopAccess(scoped.path),
        ),
      );
    }
    final session = await _delegate.open(folder);
    return session == null ? null : _wrap(session);
  }

  @override
  Future<void> release(LocalFolderGrant folder) async {
    if (Platform.isIOS) {
      await IosFolderAccess.release(folder.name);
      return;
    }
    await _delegate.release(folder);
  }
}

/// 写回编辑器修改时不替用户在源侧重建已删除的父目录：父目录必须已经
/// 存在，否则返回失败并留在待写回队列，交给用户处理。新建笔记和重命名
/// 仍使用不套此限制的访问实例，以便按原行为创建缺失目录。
class _ParentPreservingSource implements FolderSource {
  _ParentPreservingSource(this._inner);

  final FolderSource _inner;

  @override
  Future<List<SourceFile>> list() => _inner.list();

  @override
  Future<MirrorStamp?> stamp(String relativePath) => _inner.stamp(relativePath);

  @override
  Future<Uint8List> readBytes(String relativePath) =>
      _inner.readBytes(relativePath);

  @override
  Future<bool> writeBytes(
    String relativePath,
    List<int> bytes, {
    bool overwrite = true,
  }) async {
    if (!await _parentExists(relativePath)) return false;
    return _inner.writeBytes(relativePath, bytes, overwrite: overwrite);
  }

  @override
  Future<bool> rename(String fromRelativePath, String toRelativePath) =>
      _inner.rename(fromRelativePath, toRelativePath);

  @override
  Future<bool> delete(String relativePath) => _inner.delete(relativePath);

  Future<bool> _parentExists(String relativePath) async {
    final segments = relativePath.replaceAll('\\', '/').split('/');
    if (segments.any((part) => part.isEmpty || part == '.' || part == '..')) {
      return false;
    }
    final parents = segments.sublist(0, segments.length - 1);
    final inner = _inner;
    if (inner is PathFolderSource) {
      final root = inner.rootPath;
      final parentPath = parents.isEmpty
          ? root
          : '$root${Platform.pathSeparator}'
                '${parents.join(Platform.pathSeparator)}';
      // Follow links for the final parent check; PathFolderSource itself
      // rejects symlinked components below the caller-selected root.
      return FileSystemEntity.isDirectorySync(parentPath);
    }
    if (inner is SafFolderSource) {
      var dirUri = inner.rootUri;
      final saf = Saf();
      for (final segment in parents) {
        try {
          final doc = await saf.child(dirUri, [segment]);
          if (doc == null || !doc.isDir) return false;
          dirUri = doc.uri;
        } on Object {
          return false;
        }
      }
      return true;
    }
    return true;
  }
}
