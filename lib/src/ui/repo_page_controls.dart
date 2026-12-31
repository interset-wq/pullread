part of 'repo_page.dart';

extension _RepoPageControls on _RepoPageState {
  Directory get _currentDir => Directory(
    '${widget.repoDir.path}${Platform.pathSeparator}'
            '${widget.subPath.replaceAll('/', Platform.pathSeparator)}'
        .replaceAll(RegExp(r'[/\\]+$'), ''),
  );

  void _focusSearch() {
    _searchFocus.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _contentSeq++;
    _setStateInPart(() {
      _query = '';
      _rawQuery = '';
      _contentResults = null;
      _contentTotal = 0;
      _contentSearching = false;
      _contentLoadingMore = false;
      _contentInvalidQuery = false;
    });
  }

  /// 供重新克隆（part 文件）清空当前列表：setState 是 State 的受保护成员。
  void _clearNotesForReclone() {
    _setStateInPart(() {
      _allNotes = const [];
      _bookCandidates = const [];
      _recentChanges = const {};
      _syncIssue = null;
    });
  }

  /// 搜索框输入：文件名模式同步过滤；正文模式防抖后跑后台检索。
  void _onQueryChanged(String value) {
    final q = value.toLowerCase();
    _contentSeq++; // 作废仍在途的旧查询/加载更多
    _setStateInPart(() {
      _query = q;
      _rawQuery = value.trim();
      _contentResults = null;
      _contentTotal = 0;
      _contentLoadingMore = false;
      _contentInvalidQuery = false;
    });
    _searchDebounce?.cancel();
    if (!_contentMode) return;
    if (_rawQuery.length < 2) {
      _setStateInPart(() => _contentSearching = false);
      return;
    }
    _setStateInPart(() => _contentSearching = true);
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      _runContentSearch,
    );
  }

  /// 切换「文件名 / 正文」搜索。
  void _toggleContentMode() {
    _searchDebounce?.cancel();
    _contentSeq++;
    _setStateInPart(() {
      _contentMode = !_contentMode;
      _contentResults = null;
      _contentTotal = 0;
      _contentSearching = false;
      _contentLoadingMore = false;
      _contentInvalidQuery = false;
    });
    if (_contentMode && _rawQuery.length >= 2) {
      _setStateInPart(() => _contentSearching = true);
      _runContentSearch();
    }
  }

  /// [append] 为 true 时按当前已显示数量请求下一页并追加；首屏/重搜重置列表。
  Future<void> _runContentSearch({bool append = false}) async {
    final q = _rawQuery.trim();
    if (q.length < 2) return;
    if (append &&
        (_contentLoadingMore ||
            _contentResults == null ||
            _contentResults!.length >= _contentTotal)) {
      return;
    }
    final seq = ++_contentSeq;
    final offset = append ? _contentResults!.length : 0;
    _setStateInPart(() {
      if (append) {
        _contentLoadingMore = true;
      } else {
        _contentSearching = true;
      }
    });
    try {
      final page = await RepoSearchService.searchPage(
        repoRoot: widget.repoDir.path,
        query: q,
        files: _allNotes,
        useDefaults: _scanner.useDefaults,
        customRules: _scanner.customRules,
        offset: offset,
        strings: context.strings,
      );
      if (!mounted || seq != _contentSeq) return;
      _setStateInPart(() {
        if (!append) _contentInvalidQuery = page.invalidQuery;
        _contentTotal = page.totalHitFiles;
        if (append) {
          _contentResults = [...?_contentResults, ...page.results];
          _contentLoadingMore = false;
        } else {
          _contentResults = page.results;
          _contentSearching = false;
        }
      });
    } on Object {
      if (!mounted || seq != _contentSeq) return;
      _setStateInPart(() {
        if (append) {
          _contentLoadingMore = false;
        } else {
          _contentSearching = false;
          _contentResults = const [];
          _contentTotal = 0;
        }
      });
    }
  }

  /// 检查远端是否有新提交：先告知数量，再决定是否 pull（不改本地分支）。
  Future<void> _checkUpdates() async {
    if (!mounted) return;
    final strings = context.strings;
    final RemoteStatus status;
    final credential = await credentialForRepo(widget.repoDir.path);
    if (!mounted) return;
    try {
      status = await runWithPullProgress<RemoteStatus>(
        context,
        title: strings('repo.checkingRemoteTitle'),
        action: (onProgress) async {
          onProgress(strings('repo.connectingRemoteRefs'), null);
          return GitSyncService().checkRemote(
            repoDir: widget.repoDir,
            credential: credential,
            strings: strings,
          );
        },
      );
    } on SyncException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings('repo.checkFailed', args: {'error': e.message}),
            ),
          ),
        );
      }
      return;
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings('repo.checkFailed', args: {'error': e})),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (status.upToDate) {
      messenger.showSnackBar(SnackBar(content: Text(strings('repo.upToDate'))));
      return;
    }
    if (status.diverged && mounted) {
      // 远端改写了提交历史：pull 必然失败，直接询问是否重新克隆
      await _offerReclone(behind: status.behind);
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('repo.updateAvailableTitle')),
        content: Text(
          status.behind > 100
              ? dialogContext.s('repo.updateAvailableMany')
              : dialogContext.s(
                  'repo.updateAvailableCount',
                  args: {'count': status.behind},
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.s('repo.later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.s('repo.updateNow')),
          ),
        ],
      ),
    );
    if (go == true && mounted) await _pull();
  }

  /// 检查仓库内相对链接/图片是否仍然存在（只读，不改任何文件）。
  /// 从仓库目录树创建电子书：勾选文章/目录生成用户书单，
  /// 创建后进入书籍详情页继续调整层级与顺序。
  Future<void> _createBookFromTree() async {
    final files = _allNotes ?? const <NoteFile>[];
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            BookCreateFromTreePage(repoRoot: widget.repoDir, files: files),
      ),
    );
    _refresh();
  }

  Future<void> _checkLinks() async {
    if (_linkChecking) return;
    _setStateInPart(() => _linkChecking = true);
    try {
      final broken = await LinkChecker.check(
        repoRoot: widget.repoDir.path,
        files: _allNotes,
        useDefaults: _scanner.useDefaults,
        customRules: _scanner.customRules,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _BrokenLinksSheet(broken: broken),
      );
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.s('repo.checkFailed', args: {'error': e})),
          ),
        );
      }
    } finally {
      if (mounted) _setStateInPart(() => _linkChecking = false);
    }
  }

  /// 经典模式：当前目录下的子文件夹（应用 ignore 规则），排序后返回名称。
  List<String> _subDirs() {
    if (!mounted) return const [];
    final dir = _currentDir;
    if (!dir.existsSync()) return const [];
    return dir
        .listSync(followLinks: false)
        .whereType<Directory>()
        .map((d) => d.path.split(Platform.pathSeparator).last)
        .where((name) => !_scanner.isIgnored(name))
        .toList()
      ..sort(compareNatural);
  }

  /// 文件排序：名称（自然序）或最近修改（新的在前）。
  int _compareNotes(NoteFile a, NoteFile b) {
    if (!_sortByModified) return compareNatural(a.fileName, b.fileName);
    final byTime = b.modified.compareTo(a.modified);
    return byTime != 0 ? byTime : compareNatural(a.fileName, b.fileName);
  }

  /// 「仅看未读」只藏掉**有阅读记录**的文件：读到一半的也算读过，
  /// 不然筛选结果和「未读」的字面意思对不上。
  bool _hiddenByUnreadFilter(NoteFile note) =>
      _unreadOnly && _progress.containsKey(note.relativePath);

  /// 经典模式：当前目录下的 Markdown 笔记。
  List<NoteFile> _localNotes() {
    final prefix = widget.subPath.isEmpty ? '' : '${widget.subPath}/';
    return (_allNotes ?? const <NoteFile>[])
        .where((n) => n.relativePath.startsWith(prefix))
        .where((n) => !n.relativePath.substring(prefix.length).contains('/'))
        .where((n) => !_hiddenByUnreadFilter(n))
        .toList()
      ..sort(_compareNotes);
  }

  /// 构建目录树条目：目录行就地展开/折叠（_expandedDirs 控制），
  /// 文件行点击打开。展开的目录递归展开下一层（缩进按层级递增）。
  List<_TreeEntry> _treeEntries() {
    final entries = <_TreeEntry>[];
    final allNotes = _allNotes ?? const <NoteFile>[];

    void walk(String dirRel, int depth) {
      final dir = dirRel.isEmpty
          ? _currentDir
          : Directory(
              '${widget.repoDir.path}${Platform.pathSeparator}'
              '${dirRel.replaceAll('/', Platform.pathSeparator)}',
            );
      if (!dir.existsSync()) return;
      final prefix = dirRel.isEmpty ? '' : '$dirRel/';
      // 子目录（应用 ignore 规则），自然排序
      final dirs =
          dir
              .listSync(followLinks: false)
              .whereType<Directory>()
              .map((d) => d.path.split(Platform.pathSeparator).last)
              .where((name) => !_scanner.isIgnored(name))
              .toList()
            ..sort(compareNatural);
      // 当前层的文件（来自全仓库扫描结果，按前缀取本层）
      final files =
          allNotes
              .where((n) => n.relativePath.startsWith(prefix))
              .where(
                (n) => !n.relativePath.substring(prefix.length).contains('/'),
              )
              .where((n) => !_hiddenByUnreadFilter(n))
              .toList()
            ..sort(_compareNotes);

      for (final name in dirs) {
        final rel = '$prefix$name';
        entries.add(_TreeEntry.dir(rel, name, depth));
        if (_expandedDirs.contains(rel)) {
          final before = entries.length;
          walk(rel, depth + 1);
          // 目录展开后没有任何可见内容时给出占位，避免"点了没反应"
          if (entries.length == before) {
            entries.add(_TreeEntry.placeholder(depth + 1));
          }
        }
      }
      for (final note in files) {
        entries.add(_TreeEntry.file(note, depth));
      }
    }

    walk(widget.subPath, 0);
    return entries;
  }

  Widget? _recentChangeBadge(String relativePath, ThemeData theme) {
    final kind = _recentChanges[relativePath];
    if (kind == null) return null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(30),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        context.s(
          kind == 'a'
              ? 'repo.recentChangeAdded'
              : kind == 'd'
              ? 'repo.recentChangeDeleted'
              : 'repo.recentChangeUpdated',
        ),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  /// 打开文件时清除它的更新标记（阅读过即不再提示）。
  void _markOpened(NoteFile note) {
    if (!_recentChanges.containsKey(note.relativePath)) return;
    RepoMeta.clearRecentChange(widget.repoDir.path, note.relativePath);
    _setStateInPart(() {
      _recentChanges = Map.of(_recentChanges)..remove(note.relativePath);
    });
  }

  /// 文件行尾部：更新角标 + 阅读状态。
  /// 未读不单独标注（否则每行都是「未读」），用「仅看未读」筛选表达。
  Widget? _fileTrailing(NoteFile note, ThemeData theme) {
    final badge = _recentChangeBadge(note.relativePath, theme);
    final progress = _progress[note.relativePath];
    String? label;
    if (progress != null && progress > 0.005) {
      label = progress >= 0.98
          ? context.s('repo.readFinished')
          : context.s(
              'repo.readProgress',
              args: {'percent': (progress * 100).round()},
            );
    }
    if (badge == null && label == null) return null;
    final children = <Widget>[];
    if (badge != null) children.add(badge);
    if (label != null) {
      if (badge != null) children.add(const SizedBox(width: 6));
      children.add(
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}
