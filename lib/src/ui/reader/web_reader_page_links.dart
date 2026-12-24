part of 'web_reader_page.dart';

extension _WebReaderPageLinks on _WebReaderPageState {
  /// 正文图片点击：映射回仓库相对路径（本地图）后打开图库，
  /// 复用原生图库的缩放、保存到相册与分享能力。
  void _openImageTap(Map<dynamic, dynamic> data) {
    final rawSrc = data['src'];
    if (rawSrc is! String || rawSrc.isEmpty) return;
    final sources = <String>[];
    final seen = <String>{};
    final rawList = data['sources'];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is! String || item.isEmpty) continue;
        final mapped = _gallerySource(item);
        if (seen.add(mapped)) sources.add(mapped);
      }
    }
    final mappedSrc = _gallerySource(rawSrc);
    var index = sources.indexOf(mappedSrc);
    if (index < 0) {
      sources.insert(0, mappedSrc);
      index = 0;
    }
    if (!mounted) return;
    unawaited(
      Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ImageGalleryPage(
            sources: sources,
            baseDir: widget.repoRoot,
            initialIndex: index,
          ),
        ),
      ),
    );
  }

  /// 把本地只读服务 URL 还原为仓库相对路径或 notebook 侧存储引用；
  /// 外链图片保持原样。
  String _gallerySource(String url) {
    final ipynbPrefix = '${_originPrefix}ipynb/';
    if (_originPrefix.isNotEmpty && url.startsWith(ipynbPrefix)) {
      var key = url.substring(ipynbPrefix.length);
      final query = key.indexOf('?');
      if (query >= 0) key = key.substring(0, query);
      final hash = key.indexOf('#');
      if (hash >= 0) key = key.substring(0, hash);
      return '${IpynbImageStore.scheme}$key';
    }
    final prefix = '${_originPrefix}repo/';
    if (_originPrefix.isEmpty || !url.startsWith(prefix)) return url;
    var rest = url.substring(prefix.length);
    final query = rest.indexOf('?');
    if (query >= 0) rest = rest.substring(0, query);
    final hash = rest.indexOf('#');
    if (hash >= 0) rest = rest.substring(0, hash);
    try {
      return rest
          .split('/')
          .where((segment) => segment.isNotEmpty)
          .map(Uri.decodeComponent)
          .join('/');
    } on Object {
      return rest;
    }
  }

  Future<void> _openLink(String href) async {
    final raw = href.trim();
    if (raw.isEmpty) return;
    if (raw.startsWith('#')) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(raw.substring(1))})',
      );
      return;
    }
    final uri = Uri.tryParse(raw);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (raw.startsWith('//')) {
      await _launchExternal(Uri.parse('https:$raw'));
      return;
    }
    if (scheme == 'http' || scheme == 'https') {
      await _launchExternal(uri!);
      return;
    }
    if (scheme == 'mailto' || scheme == 'tel' || scheme == 'sms') {
      await _launchExternal(uri!);
      return;
    }
    if (scheme == 'pullread-tag') {
      final tag = decodeUriPathLenient(raw.substring('pullread-tag:'.length));
      if (tag.isNotEmpty) unawaited(_openTag(tag));
      return;
    }
    if (scheme.isNotEmpty || raw.startsWith('data:')) return;

    final target = _resolveRepoPath(raw);
    if (target == null) {
      _hintKey('reader.linkOutsideRepo');
      return;
    }
    var file = File(target);
    if (!file.existsSync() && Directory(target).existsSync()) {
      for (final name in const ['README.md', 'index.md', 'readme.md']) {
        final candidate = File(p.join(target, name));
        if (candidate.existsSync()) {
          file = candidate;
          break;
        }
      }
    }
    if (!file.existsSync()) {
      _hintKey('reader.linkMissing', args: {'name': p.basename(target)});
      return;
    }
    final hash = raw.indexOf('#');
    final anchor = hash < 0
        ? null
        : decodeUriPathLenient(raw.substring(hash + 1));
    final ext = p.extension(file.path).toLowerCase();
    if (ext == '.md' ||
        ext == '.mdx' ||
        ext == '.markdown' ||
        ext == '.ipynb') {
      final stat = file.statSync();
      final noteRel = p
          .relative(file.path, from: widget.repoRoot)
          .replaceAll('\\', '/');
      if (_bookMode) {
        final page = widget.book!.pageForPath(noteRel);
        if (page != null) {
          await _evaluate(
            'window.reader && window.reader.loadRoute('
            '${jsonEncode(page.route)}, ${jsonEncode(anchor ?? '')})',
          );
          return;
        }
      }
      final note = NoteFile(
        relativePath: noteRel,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      );
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => WebReaderPage(
            note: note,
            repoRoot: widget.repoRoot,
            initialAnchor: anchor,
          ),
        ),
      );
      return;
    }
    final stat = file.statSync();
    final note = NoteFile(
      relativePath: p
          .relative(file.path, from: widget.repoRoot)
          .replaceAll('\\', '/'),
      absolutePath: file.path,
      modified: stat.modified,
      sizeBytes: stat.size,
    );
    if (!mounted) return;
    await openNoteFile(context, repoRoot: widget.repoRoot, note: note);
  }

  /// 打开标签页并预选指定标签（与首页标签页同一聚合口径：仓库 + 本地镜像）。
  Future<void> _openTag(String tag) async {
    final roots = <Directory>[Directory(widget.repoRoot)];
    try {
      for (final folder in await LocalFolderService.listFolders()) {
        roots.add(await LocalFolderService.mirrorDir(folder.name));
      }
    } on Object {
      // 镜像目录解析失败时只按当前仓库过滤
    }
    if (!mounted) return;
    unawaited(
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => TagPage(roots: roots, initialTags: [tag]),
        ),
      ),
    );
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _hintKey('reader.noAppForLink');
      }
    } on Object {
      _hintKey('reader.openLinkFailed');
    }
  }

  void _hintKey(String key, {Map<String, Object?>? args}) {
    if (!mounted) return;
    _hint(context.s(key, args: args));
  }

  void _hint(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String? _resolveRepoPath(String href) {
    var pathPart = href;
    final hash = pathPart.indexOf('#');
    if (hash >= 0) pathPart = pathPart.substring(0, hash);
    final query = pathPart.indexOf('?');
    if (query >= 0) pathPart = pathPart.substring(0, query);
    if (pathPart.isEmpty) return null;
    final decoded = decodeUriPathLenient(pathPart);
    final noteRel = (_bookMode ? _activePath : widget.note.relativePath)
        .replaceAll('\\', '/');
    final baseDir = decoded.startsWith('/') ? '' : p.url.dirname(noteRel);
    final rel = p.url.normalize(
      p.url.join(
        baseDir == '.' ? '' : baseDir,
        decoded.replaceFirst(RegExp(r'^/+'), ''),
      ),
    );
    if (rel == '..' || rel.startsWith('../')) return null;
    final root = p.normalize(widget.repoRoot);
    final target = p.normalize(
      p.joinAll([root, ...rel.split('/').where((s) => s.isNotEmpty)]),
    );
    final prefix = root.endsWith(p.separator) ? root : '$root${p.separator}';
    if (target != root && !target.startsWith(prefix)) return null;
    return target;
  }
}
