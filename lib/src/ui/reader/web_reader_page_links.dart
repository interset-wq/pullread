part of 'web_reader_page.dart';

extension _WebReaderPageLinks on _WebReaderPageState {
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
      _hint('链接目标不在当前仓库内');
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
      _hint('链接目标不存在：${p.basename(target)}');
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
        _hint('当前设备没有能打开此链接的应用');
      }
    } on Object {
      _hint('打开链接失败');
    }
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
