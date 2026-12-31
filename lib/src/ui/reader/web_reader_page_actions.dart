part of 'web_reader_page.dart';

extension _WebReaderPageActions on _WebReaderPageState {
  bool get _isLocalMirrorMd =>
      (_bookMode || widget.note.isMarkdown) &&
      LocalFolderService.isLocalMirror(widget.repoRoot);

  /// 音量键翻页：上下键滚动约一屏，返回 handled 阻止系统调音量。
  bool _handleVolumeKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_error != null) return false;
    final key = event.logicalKey;
    final up = key == LogicalKeyboardKey.audioVolumeUp;
    final down = key == LogicalKeyboardKey.audioVolumeDown;
    if (!up && !down) return false;
    unawaited(
      _evaluate(
        'window.reader && window.reader.scrollByScreens(${down ? 1 : -1})',
      ),
    );
    return true;
  }

  void _toggleStar() {
    final starred = RepoMeta.toggleStar(widget.repoRoot, _activePath);
    _updateUi(() => _starred = starred);
    _hint(context.s(starred ? 'reader.starred' : 'reader.unstarred'));
  }

  void _toggleQueue() {
    final queued = RepoMeta.toggleReadingQueue(
      widget.repoRoot,
      _activePath,
      title: _title.isEmpty ? _activeFileName : _title,
    );
    _updateUi(() => _queued = queued);
    _hint(
      context.s(queued ? 'reader.addedToQueue' : 'reader.removedFromQueue'),
    );
  }

  Future<void> _showCollectionPicker() async {
    await showCollectionPickerSheet(
      context,
      repoRoot: widget.repoRoot,
      relativePath: _activePath,
      title: _title.isEmpty ? _activeFileName : _title,
    );
  }

  /// 原文源码：复用代码查看页（行号/查找/复制都已具备）。
  void _openRawSource() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CodeViewerPage(
          path: _absolutePath,
          fileName: p.basename(_absolutePath),
        ),
      ),
    );
  }

  Future<void> _copyWithChoice() {
    return copyFullTextWithChoice(context, _rawMarkdown);
  }

  void _addBookmark() {
    final heading = _heading >= 0 && _heading < _toc.length ? _heading : null;
    final bookmark = createNoteBookmark(
      repoRoot: widget.repoRoot,
      relativePath: _activePath,
      fraction: _fraction,
      headingText: heading != null ? _toc[heading].text : null,
      fallbackTitle: _title.isEmpty ? _activeFileName : _title,
      headingIndex: heading,
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.requestBookmarkExcerpt('
        '${jsonEncode('${bookmark.createdAt.microsecondsSinceEpoch}')})',
      ),
    );
    if (!mounted) return;
    _updateUi(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            context.s('reader.bookmarkAdded', args: {'title': bookmark.title}),
          ),
          duration: const Duration(seconds: 2),
          persist: false,
          action: SnackBarAction(
            label: context.s('reader.view'),
            onPressed: () => unawaited(_showBookmarksSheet()),
          ),
        ),
      );
  }

  Future<void> _showBookmarksSheet() async {
    if (_bookMode) {
      await showBookBookmarksSheet(
        context,
        repoRoot: widget.repoRoot,
        chapterPaths: _bookChapterPaths,
        chapterTitles: _bookChapterTitles,
        onGo: (bookmark) => unawaited(_jumpToBookmark(bookmark)),
      );
      return;
    }
    if (_noteBookmarks.isEmpty) {
      _hint(context.s('reader.noBookmarks'));
      return;
    }
    await showNoteBookmarksSheet(
      context,
      repoRoot: widget.repoRoot,
      noteRelativePath: _activePath,
      onGo: (bookmark) => unawaited(
        _evaluate(
          'window.reader && window.reader.scrollToFraction('
          '${bookmark.fraction.toStringAsFixed(4)})',
        ),
      ),
    );
  }

  /// 编辑（仅本地镜像 md）：保存后重建服务与页面，让修改立即生效。
  Future<void> _openEditor() async {
    await _stopReadAloud();
    if (!mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => MarkdownEditorPage(
          filePath: _absolutePath,
          mirrorRoot: widget.repoRoot,
          displayTitle: _title.isEmpty ? _activeFileName : _title,
          relativePath: _activePath,
        ),
      ),
    );
    if (saved == true && mounted) await _retry();
  }

  /// 同目录文章列表：底部翻页条与「所在目录」共用。
  /// 与原生阅读页一样优先用文件索引缓存，缺失时才后台扫描并回写，
  /// 大仓库打开文章不会被全仓扫描拖慢首帧。
  void _setSiblingState(List<NoteFile> files) {
    final rel = widget.note.relativePath.replaceAll('\\', '/');
    final siblings = siblingsInDirectory(files, rel);
    _siblings = siblings;
    _siblingIndex = siblings.indexWhere(
      (note) => note.relativePath.replaceAll('\\', '/') == rel,
    );
  }

  Future<void> _rescanSiblings() async {
    try {
      final files = await scanNotesInBackground(widget.repoRoot);
      await NoteIndexCache.write(widget.repoRoot, files);
      BookIndex.refreshFromFiles(widget.repoRoot, files);
      if (!mounted) return;
      _updateUi(() => _setSiblingState(files));
    } on Object {
      // 扫描失败只影响翻页条，阅读本身不受影响。
    }
  }

  /// 上一篇/下一篇：用 pushReplacement 连续翻页不堆路由，返回时直接回到
  /// 打开阅读页的目录/列表；`.ipynb` 也经同一 WebView 阅读页打开。
  void _openSibling(NoteFile note) {
    if (!File(note.absolutePath).existsSync()) {
      _hint(context.s('reader.fileMissing', args: {'path': note.relativePath}));
      unawaited(_rescanSiblings());
      return;
    }
    Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            MarkdownViewerPage(note: note, repoRoot: widget.repoRoot),
      ),
    );
  }

  /// 从头读：回到文首，并把进度写成 0（否则退出后又会跳回原处）。
  void _scrollToTop() {
    unawaited(_evaluate('window.reader && window.reader.scrollToFraction(0)'));
    _fraction = 0;
    _heading = -1;
    _manualScroll = true;
    _saveProgress(force: true);
  }

  /// 打开笔记所在目录（原生阅读页的面包屑等价入口）。
  void _openRepoDir() {
    final rel = (_bookMode ? _activePath : widget.note.relativePath).replaceAll(
      '\\',
      '/',
    );
    final slash = rel.lastIndexOf('/');
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(
          repoDir: Directory(widget.repoRoot),
          subPath: slash <= 0 ? '' : rel.substring(0, slash),
        ),
      ),
    );
  }

  /// 续读提示：与原生一致给「从头读」撤销入口，不弹模态框打断。
  void _showRestoredHint(double fraction) {
    if (_bookMode || _restoredHinted || !mounted) return;
    // 从查找/书签/锚点进来时落点是明确的，不提示「回到上次位置」。
    final explicit =
        (widget.initialFindQuery ?? '').trim().isNotEmpty ||
        widget.initialFraction != null ||
        (widget.initialAnchor ?? '').isNotEmpty;
    if (explicit || fraction <= 0.005) return;
    _restoredHinted = true;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.s(
            'reader.restoredHint',
            args: {'percent': (fraction * 100).round()},
          ),
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        persist: false,
        action: SnackBarAction(
          label: context.s('reader.readFromTop'),
          onPressed: _scrollToTop,
        ),
      ),
    );
  }

  Widget? _buildFooterNav() {
    if (_bookMode) return null;
    final chapterNav = _buildChapterFooterNav();
    if (chapterNav != null) return _footerContainer(chapterNav);
    if (_siblings.length < 2 || _siblingIndex < 0) return null;
    return _footerContainer(
      ReaderPrevNextNav(
        siblings: _siblings,
        index: _siblingIndex,
        onOpen: _openSibling,
      ),
    );
  }

  Widget _footerContainer(Widget child) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: child,
    );
  }

  /// Effective chapter-paging mode for this single note: a per-note override
  /// falls back to the global setting.
  bool get _chapterPagingEnabled => _bookMode
      ? false
      : (_chapterPagingOverride ??
            (AppPrefs.instance?.readerChapterPaging ?? false));

  void _toggleChapterPaging() {
    final global = AppPrefs.instance?.readerChapterPaging ?? false;
    final next = !_chapterPagingEnabled;
    final override = next == global ? null : next;
    _chapterPagingOverride = override;
    RepoMeta.setChapterPagingOverride(widget.repoRoot, _activePath, override);
    _updateUi(() {});
    _hint(
      context.s(
        next ? 'reader.chapterPagingEnabled' : 'reader.chapterPagingDisabled',
      ),
    );
  }

  /// Optional in-article chapter paging: treat `##` headings as chapters for
  /// the footer buttons. Falls back to file paging when the setting is off or
  /// the article has fewer than two chapters.
  Widget? _buildChapterFooterNav() {
    if (!_chapterPagingEnabled) return null;
    final chapterIndexes = chapterHeadingIndexes([
      for (final entry in _toc) entry.level,
    ]);
    if (chapterIndexes.length < 2) return null;
    final current = currentChapterPosition(chapterIndexes, _heading);
    final strings = context.strings;
    final titles = <String>[
      for (final index in chapterIndexes)
        _toc[index].text.isEmpty
            ? strings('reader.untitledHeading')
            : _toc[index].text,
    ];
    return ReaderChapterNav(
      titles: titles,
      previousIndex: previousChapterPosition(current),
      nextIndex: nextChapterPosition(chapterIndexes.length, current),
      onSelect: (position) {
        if (position < 0 || position >= chapterIndexes.length) return;
        final id = _toc[chapterIndexes[position]].id;
        unawaited(
          _evaluate(
            'window.reader && window.reader.scrollToId(${jsonEncode(id)})',
          ),
        );
      },
    );
  }

  void _reload() {
    unawaited(_stopReadAloud());
    _readAloudNextChapter = false;
    _readyTimer?.cancel();
    _chrome.show();
    _updateUi(() {
      _loading = true;
      _error = null;
      _showFooterAtBottom = false;
    });
    _readyTimer = Timer(const Duration(seconds: 20), () {
      if (mounted && _loading) {
        _updateUi(() {
          _loading = false;
          _error = context.s('reader.pageLoadTimeout');
        });
      }
    });
    unawaited(_web?.reload() ?? Future<void>.value());
  }
}
