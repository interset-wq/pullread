part of 'local_folder_service.dart';

/// 拒绝绝对路径、`..`/`.`、隐藏段与跨平台非法字符；返回 null 表示无效。
String? _normalizeRelativeNotePath(String input) {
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
String? _normalizeNoteFileName(String input) {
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
Future<LocalNoteResult> _createNote({
  required LocalFolder? folder,
  required String mirrorRoot,
  required String relativePath,
  List<int> bytes = const [],
  AppStrings strings = AppStrings.en,
}) async {
  final rel = _normalizeRelativeNotePath(relativePath);
  if (rel == null) {
    return LocalNoteResult(error: strings('localNote.error.filenameInvalid'));
  }
  final mirror = Directory(mirrorRoot);
  final target = File(LocalFolderService._abs(mirror, rel));
  if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    return LocalNoteResult(error: strings('localNote.error.alreadyExists'));
  }
  FolderSession? session;
  try {
    if (folder != null) {
      try {
        session = await LocalFolderService._openSource(
          folder.toGrant(),
          preserveExistingParents: false,
        );
      } on Object {
        session = null;
      }
      if (session != null) {
        final existing = await LocalFolderService._safeSourceStamp(
          session.source,
          rel,
        );
        if (existing != null) {
          return LocalNoteResult(
            error: strings('localNote.error.sourceAlreadyExists'),
          );
        }
      }
    }
    final engine = LocalFolderService._engineForRoot(mirrorRoot);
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
    await LocalFolderService._closeSession(session);
  }
}

/// 重命名本地笔记（同目录内）：镜像与原文件夹一起改名。
///
/// 原文件夹重命名失败时回滚镜像改名，避免镜像与源侧路径分叉。
Future<LocalNoteResult> _renameNote({
  required LocalFolder? folder,
  required String mirrorRoot,
  required String fromRelativePath,
  required String toRelativePath,
  AppStrings strings = AppStrings.en,
}) async {
  final from = _normalizeRelativeNotePath(fromRelativePath);
  final to = _normalizeRelativeNotePath(toRelativePath);
  if (from == null || to == null) {
    return LocalNoteResult(error: strings('localNote.error.filenameInvalid'));
  }
  if (from == to) {
    return const LocalNoteResult(mirrorOk: true, sourceOk: true);
  }
  if (_parentOf(from) != _parentOf(to)) {
    return LocalNoteResult(error: strings('localNote.error.renameSameDirOnly'));
  }
  if (folder == null) {
    return LocalNoteResult(error: strings('localNote.error.noFolderReadd'));
  }
  final mirror = Directory(mirrorRoot);
  final oldFile = File(LocalFolderService._abs(mirror, from));
  final newFile = File(LocalFolderService._abs(mirror, to));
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
      session = await LocalFolderService._openSource(
        folder.toGrant(),
        preserveExistingParents: false,
      );
    } on Object {
      session = null;
    }
    if (session != null) {
      final existing = await LocalFolderService._safeSourceStamp(
        session.source,
        to,
      );
      if (existing != null) {
        return LocalNoteResult(
          error: strings('localNote.error.sourceAlreadyExists'),
        );
      }
    }
    final engine = LocalFolderService._engineForRoot(mirrorRoot);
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
    await LocalFolderService._closeSession(session);
  }
}

String _parentOf(String relativePath) {
  final slash = relativePath.lastIndexOf('/');
  return slash < 0 ? '' : relativePath.substring(0, slash);
}

/// 将 Git 仓库转换为托管本地文件夹（不可逆）。
Future<LocalFolder> _convertRepoToLocalFolderImpl(Directory repoDir) async {
  final repoName = repoDir.path.split(Platform.pathSeparator).last;
  final existing = (await LocalFolderService.listFolders())
      .map((f) => f.name)
      .toSet();
  var name = repoName;
  var i = 2;
  while (existing.contains(name)) {
    final candidate = await LocalFolderService.mirrorDir(name);
    if (!candidate.existsSync()) break;
    name = '$repoName-$i';
    i++;
  }
  final target = await LocalFolderService.mirrorDir(name);
  if (target.existsSync()) {
    target.deleteSync(recursive: true);
  }

  try {
    repoDir.renameSync(target.path);
  } on FileSystemException {
    // Cross-device move fallback.
    _copyDirectorySync(repoDir, target);
    repoDir.deleteSync(recursive: true);
  }

  final gitDir = Directory('${target.path}${Platform.pathSeparator}.git');
  if (gitDir.existsSync()) {
    gitDir.deleteSync(recursive: true);
  }
  LocalFolderService._writeMarker(target);

  final folder = LocalFolder(uri: 'managed://$name', name: name);
  await LocalFolderService._saveFolders([
    ...await LocalFolderService.listFolders(),
    folder,
  ]);

  try {
    RepoMeta.remove(repoDir.path);
    NoteIndexCache.remove(repoDir.path);
    BookIndex.remove(repoDir.path);
    LocalFolderService._engines.remove(
      LocalFolderService._normalizeRoot(repoDir.path),
    );
  } on Object {
    // Best-effort cleanup.
  }

  try {
    await BookIndex.refresh(target.path);
  } on Object {
    // Best-effort index refresh.
  }
  return folder;
}

void _copyDirectorySync(Directory source, Directory destination) {
  if (!destination.existsSync()) {
    destination.createSync(recursive: true);
  }
  for (final entity in source.listSync(recursive: false, followLinks: false)) {
    final name = entity.path.split(Platform.pathSeparator).last;
    final newPath = '${destination.path}${Platform.pathSeparator}$name';
    if (entity is Directory) {
      _copyDirectorySync(entity, Directory(newPath));
    } else if (entity is File) {
      entity.copySync(newPath);
    } else if (entity is Link) {
      Link(newPath).createSync(entity.targetSync());
    }
  }
}

Future<int> _syncIntoImpl(LocalFolder folder, Directory target) async {
  if (folder.isManaged) {
    LocalFolderService._writeMarker(target);
    await LocalFolderService._refreshBookIndex(target.path);
    return 0;
  }
  final engine = LocalFolderService._engineForRoot(target.path);
  FolderSession? session;
  try {
    session = await LocalFolderService._openSource(folder.toGrant());
  } on Object {
    session = null;
  }
  try {
    final report = await engine.sync(session?.source, retryPending: false);
    LocalFolderService._writeMarker(target);
    await LocalFolderService._refreshBookIndex(target.path);
    return report.copied;
  } finally {
    await LocalFolderService._closeSession(session);
  }
}
