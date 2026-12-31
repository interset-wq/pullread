part of 'local_folder_service.dart';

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
