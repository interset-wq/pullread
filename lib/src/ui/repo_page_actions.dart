part of 'repo_page.dart';

extension _RepoPageActions on _RepoPageState {
  /// 正文搜索结果：文件分组 + 命中摘要 + 命中次数。
  Widget _buildContentResults(ThemeData theme) {
    final strings = context.strings;
    if (_rawQuery.trim().length < 2) {
      return Center(child: Text(strings('repo.contentSearchMinChars')));
    }
    if (_contentSearching && _contentResults == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_contentInvalidQuery) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            strings('search.invalidQuery'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      );
    }
    final results = _contentResults ?? const <FileSearchResult>[];
    final total = _contentTotal > results.length
        ? _contentTotal
        : results.length;
    if (results.isEmpty) {
      return Center(
        child: Text(
          strings(
            _contentSearching ? 'repo.searching' : 'repo.contentNoMatches',
          ),
        ),
      );
    }
    final hasMore = results.length < total;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 32),
      itemCount: 1 + results.length + (hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Text(
              hasMore
                  ? strings(
                      'repo.contentHitFilesShown',
                      args: {'total': total, 'shown': results.length},
                    )
                  : strings('repo.contentHitFiles', args: {'total': total}),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        if (i > results.length) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Center(
              child: _contentLoadingMore
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : OutlinedButton.icon(
                      onPressed: () => _runContentSearch(append: true),
                      icon: const Icon(Icons.expand_more),
                      label: Text(
                        strings(
                          'repo.loadMore',
                          args: {'shown': results.length, 'total': total},
                        ),
                      ),
                    ),
            ),
          );
        }
        final result = results[i - 1];
        final name = result.relativePath.split('/').last;
        final selected = _selectedNote?.relativePath == result.relativePath;
        return ListTile(
          selected: selected,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              Text(
                strings('repo.matchCount', args: {'count': result.matches}),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                result.relativePath,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              for (final snippet in result.snippets)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: SearchSnippetText(snippet: snippet),
                ),
            ],
          ),
          onTap: () => _openByRelativePath(result.relativePath),
        );
      },
    );
  }

  /// 正文结果点击：优先复用已扫描的 NoteFile，冷启动时按路径现造一个。
  /// 从正文搜索进入时带上检索词，阅读页会自动定位到第一处命中。
  void _openByRelativePath(String relativePath) {
    String? findQuery;
    if (_contentMode && _rawQuery.trim().length >= 2) {
      try {
        findQuery = SearchQuery.parse(_rawQuery).findSuggestion;
      } on FormatException {
        findQuery = null;
      }
    }
    for (final note in _allNotes ?? const <NoteFile>[]) {
      if (note.relativePath == relativePath) {
        _openFile(note, findQuery: findQuery);
        return;
      }
    }
    final file = File(
      '${widget.repoDir.path}${Platform.pathSeparator}'
      '${relativePath.replaceAll('/', Platform.pathSeparator)}',
    );
    if (!file.existsSync()) return;
    final stat = file.statSync();
    _openFile(
      NoteFile(
        relativePath: relativePath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
      findQuery: findQuery,
    );
  }

  /// 全仓库扁平搜索（仅搜索模式使用）。
  List<NoteFile> _searchAll() {
    return (_allNotes ?? const <NoteFile>[])
        .where(
          (n) =>
              n.fileName.toLowerCase().contains(_query) ||
              n.relativePath.toLowerCase().contains(_query),
        )
        .toList();
  }

  void _openFile(NoteFile note, {String? findQuery}) {
    _markOpened(note);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    if (wide) {
      RepoMeta.touchLastOpened(widget.repoDir.path, note.relativePath);
      RepoMeta.clearRecentChange(widget.repoDir.path, note.relativePath);
      _setStateInPart(() {
        _selectedNote = note;
        _selectedFindQuery = findQuery;
        _progress = RepoMeta.readAllProgress(widget.repoDir.path);
      });
      return;
    }
    unawaited(
      openNoteFile(
        context,
        repoRoot: widget.repoDir.path,
        note: note,
        findQuery: findQuery,
      ).then((_) {
        // 从阅读页回来：刷新阅读状态（读到 N% / 已读完）
        if (!mounted) return;
        _setStateInPart(() {
          _progress = RepoMeta.readAllProgress(widget.repoDir.path);
        });
      }),
    );
  }

  Future<void> _convertToLocalFolder() async {
    final strings = context.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings('repo.convertToLocalTitle')),
        content: Text(strings('repo.convertToLocalBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings('repo.convertToLocalConfirm')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await LocalFolderService.convertRepoToLocalFolder(widget.repoDir);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings('repo.convertToLocalFailed', args: {'error': '$e'}),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings('repo.convertToLocalDone'))));
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _buildRepoScaffoldBody({
    required BuildContext context,
    required AppStrings strings,
    required ThemeData theme,
    required bool searching,
    required bool contentSearch,
    required bool treeMode,
    required bool isEmpty,
    required List<String> dirs,
    required List<_TreeEntry>? entries,
    required List<NoteFile> notes,
  }) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final listColumn = Column(
      children: [
        const CloneProgressBanner(),
        if (_syncIssue != null)
          _SyncIssueBanner(
            issue: _syncIssue!,
            onRetry: _pull,
            onReclone: _offerReclone,
            onDismiss: () {
              RepoMeta.clearSyncIssue(widget.repoDir.path);
              _loadRecentChanges();
            },
          ),
        _buildSearchBar(context, strings, searching: searching),
        if (_scanning || _linkChecking)
          const LinearProgressIndicator(minHeight: 2),
        if (widget.subPath.isEmpty) _buildCapabilityHints(theme),
        if (widget.subPath.isEmpty && !searching) _buildDetectedBooks(theme),
        Expanded(
          child: contentSearch
              ? _buildContentResults(theme)
              : _buildRepoEntries(
                  context,
                  theme,
                  strings: strings,
                  searching: searching,
                  treeMode: treeMode,
                  isEmpty: isEmpty,
                  dirs: dirs,
                  entries: entries,
                  notes: notes,
                ),
        ),
      ],
    );

    if (!wide) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: listColumn,
        ),
      );
    }

    final listPaneWidth = (MediaQuery.sizeOf(context).width * 0.34).clamp(
      320.0,
      460.0,
    );
    return Row(
      children: [
        SizedBox(
          width: listPaneWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                right: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: listColumn,
          ),
        ),
        Expanded(child: _buildPreviewPane(context, strings)),
      ],
    );
  }

  void _openFileFullScreen(NoteFile note) {
    unawaited(
      openNoteFile(
        context,
        repoRoot: widget.repoDir.path,
        note: note,
        findQuery: _selectedFindQuery,
      ).then((_) {
        if (!mounted) return;
        _setStateInPart(() {
          _progress = RepoMeta.readAllProgress(widget.repoDir.path);
        });
      }),
    );
  }

  Widget _buildPreviewPane(BuildContext context, AppStrings strings) {
    final note = _selectedNote;
    Widget placeholder() => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.article_outlined,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              strings('reader.selectFileToPreview'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );

    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    note == null
                        ? strings('reader.selectFileToPreview')
                        : '${note.fileName}${note.extension}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (note != null) ...[
                  IconButton(
                    tooltip: strings('repo.openFullScreen'),
                    onPressed: () => _openFileFullScreen(note),
                    icon: const Icon(Icons.open_in_full),
                  ),
                  IconButton(
                    tooltip: strings('common.close'),
                    onPressed: () => _setStateInPart(() {
                      _selectedNote = null;
                      _selectedFindQuery = null;
                      _progress = RepoMeta.readAllProgress(widget.repoDir.path);
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ClipRect(
            child: Navigator(
              key: ValueKey<String>('preview-${note?.absolutePath ?? 'none'}'),
              onGenerateInitialRoutes: (_, _) {
                final current = _selectedNote;
                return [
                  MaterialPageRoute<void>(
                    builder: (_) => current == null
                        ? placeholder()
                        : buildNoteViewer(
                            repoRoot: widget.repoDir.path,
                            note: current,
                            findQuery: _selectedFindQuery,
                          ),
                  ),
                ];
              },
              onGenerateRoute: (_) => null,
            ),
          ),
        ),
      ],
    );
  }

  /// 长按文件：提供分享原文件，以及本地镜像 Markdown 的重命名。
  Future<void> _onNoteLongPress(NoteFile note) async {
    final canRename =
        note.isMarkdown &&
        LocalFolderService.isLocalMirror(widget.repoDir.path) &&
        !isOpenedFilesFolder(widget.repoDir.path);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final strings = sheetContext.strings;
        final displayName = '${note.fileName}${note.extension}';
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: Text(strings('share.file')),
                subtitle: Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(sheetContext, 'share'),
              ),
              if (canRename)
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline),
                  title: Text(strings('repo.renameNote')),
                  onTap: () => Navigator.pop(sheetContext, 'rename'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    if (choice == 'share') {
      await _shareNote(note);
    } else if (choice == 'rename') {
      await _renameLocalNote(note);
    }
  }

  Future<void> _shareNote(NoteFile note) async {
    final strings = context.strings;
    try {
      await FileShare.shareFile(
        path: note.absolutePath,
        fileName: '${note.fileName}${note.extension}',
      );
    } on Object catch (e) {
      AppLog.instance.warn('share', 'sharing repo file failed', details: '$e');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(fileShareErrorMessage(e, strings))),
      );
    }
  }

  /// 在本地文件夹镜像里新建笔记：镜像 + 原文件夹（SAF/路径）同步创建。
  Future<void> _createLocalNote() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _NoteNameDialog(
        title: dialogContext.s('repo.newNote'),
        confirmLabel: dialogContext.s('repo.create'),
      ),
    );
    if (!mounted || raw == null) return;
    final strings = context.strings;
    final name = LocalFolderService.normalizeNoteFileName(raw);
    if (name == null) return;
    final rel = widget.subPath.isEmpty ? name : '${widget.subPath}/$name';
    final mirroredRel = LocalFolderService.normalizeRelativeNotePath(rel);
    if (mirroredRel == null) return;
    final folder = await LocalFolderService.matchMirror(widget.repoDir.path);
    final title = name.replaceFirst(
      RegExp(r'\.(md|markdown|mdx)$', caseSensitive: false),
      '',
    );
    final bytes = utf8.encode('# $title\n\n');
    final result = await LocalFolderService.createNote(
      folder: folder,
      mirrorRoot: widget.repoDir.path,
      relativePath: mirroredRel,
      bytes: bytes,
      strings: strings,
    );
    if (!mounted) return;
    if (!result.mirrorOk) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.error ?? context.s('repo.newNoteFailed')),
        ),
      );
      return;
    }
    await _refresh();
    if (!mounted) return;
    if (result.error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error!)));
    }
    final file = File(
      '${widget.repoDir.path}${Platform.pathSeparator}'
      '${mirroredRel.replaceAll('/', Platform.pathSeparator)}',
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MarkdownEditorPage(
          filePath: file.path,
          mirrorRoot: widget.repoDir.path,
          displayTitle: title,
          relativePath: mirroredRel,
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  /// 重命名本地镜像笔记（镜像与原文件夹一起改名）。
  Future<void> _renameLocalNote(NoteFile note) async {
    final currentName = note.relativePath.split('/').last;
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _NoteNameDialog(
        title: dialogContext.s('repo.renameNote'),
        confirmLabel: dialogContext.s('repo.rename'),
        initialName: currentName,
      ),
    );
    if (!mounted || raw == null) return;
    final strings = context.strings;
    final name = LocalFolderService.normalizeNoteFileName(raw);
    if (name == null || name == currentName) return;
    final slash = note.relativePath.lastIndexOf('/');
    final parent = slash < 0 ? '' : note.relativePath.substring(0, slash);
    final to = parent.isEmpty ? name : '$parent/$name';
    final folder = await LocalFolderService.matchMirror(widget.repoDir.path);
    final result = await LocalFolderService.renameNote(
      folder: folder,
      mirrorRoot: widget.repoDir.path,
      fromRelativePath: note.relativePath,
      toRelativePath: to,
      strings: strings,
    );
    if (!mounted) return;
    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? context.s('repo.renameFailed'))),
      );
      return;
    }
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('repo.renamed', args: {'name': name})),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// 供 Git 操作 extension（part 文件）刷新状态：setState 是 State 的
  /// 受保护成员。分支切换后清掉文件索引缓存与「最近更新」打标。
  void _resetBranchView() {
    _setStateInPart(() {
      _allNotes = const [];
      _recentChanges = const {};
      _contentResults = null;
      _contentTotal = 0;
      _contentLoadingMore = false;
      _expandedDirs.clear();
    });
  }
}
