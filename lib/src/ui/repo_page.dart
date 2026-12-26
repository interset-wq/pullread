import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../books/book.dart';
import '../books/book_index.dart';
import '../books/book_outline.dart';
import '../books/book_shelf.dart';
import '../books/user_books.dart';
import '../diagnostics/app_log.dart';
import '../git/git_credentials.dart';
import '../git/repo_auth.dart';
import '../git/repo_capabilities.dart';
import '../git/repo_meta.dart';
import '../git/sync_service.dart';
import '../i18n/app_strings.dart';
import '../local/local_folder_service.dart';
import 'books/book_candidate_card.dart';
import 'books/book_create_from_tree_page.dart';
import '../notes/link_check.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import '../platforms/git_platform.dart';
import '../platforms/repo_info.dart';
import '../platforms/repo_url.dart';
import '../search/repo_search.dart';
import '../search/text_search.dart';
import '../theme/app_prefs.dart';
import 'clone_task.dart';
import 'desktop_shortcuts.dart';
import 'markdown_editor.dart';
import 'image_prefetch_dialog.dart';
import 'artifact_icon.dart';
import 'open_note.dart';
import 'reader/book_reader_page.dart';
import 'pull_progress.dart';
import 'repo_capability_dialogs.dart';
import 'search_snippet_text.dart';
import 'search_syntax_dialog.dart';

part 'repo_page_blocks.dart';

class RepoPage extends StatefulWidget {
  const RepoPage({required this.repoDir, this.subPath = '', super.key});

  final Directory repoDir;

  /// 相对仓库根的当前目录（'' = 根目录）。
  final String subPath;

  @override
  State<RepoPage> createState() => _RepoPageState();
}

class _RepoPageState extends State<RepoPage> {
  late final NoteScanner _scanner = () {
    final prefs = AppPrefs.instance;
    return NoteScanner(
      useDefaults: prefs?.ignoreDefaults ?? true,
      customRules: prefs?.ignoreRules ?? const [],
    );
  }();
  List<NoteFile>? _allNotes;
  List<BookRoot> _bookCandidates = const [];
  String _query = '';
  String _rawQuery = '';
  bool _scanning = false;
  int _scanSeq = 0;

  /// 上次 pull 之后新增/修改且尚未打开过的文件（path → 'a'/'m'）。
  Map<String, String> _recentChanges = const {};

  /// Last persisted sync failure for this repository, if any.
  SyncIssue? _syncIssue;

  /// 阅读进度（相对路径 → 0~1），仓库页展示「读到 N% / 已读完」。
  Map<String, double> _progress = const {};

  /// 仅显示没有阅读记录的文件（有进度就算读过）。
  bool _unreadOnly = false;

  /// 文件行尾部的「新增/更新」标记（pull 后未打开过的文件）。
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
    setState(() {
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

  // 正文搜索（全文）：文件名搜索是同步过滤，正文搜索走后台 isolate + 防抖
  bool _contentMode = false;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _searchDebounce;
  List<FileSearchResult>? _contentResults;
  int _contentTotal = 0;
  bool _contentSearching = false;
  bool _contentLoadingMore = false;
  bool _contentInvalidQuery = false;
  int _contentSeq = 0;

  /// 断链检查进行中（只读检查，不修改仓库）。
  bool _linkChecking = false;

  /// 仓库能力提示（未初始化子模块 / Git LFS），只在仓库根目录加载展示。
  RepoCapabilities _capabilities = RepoCapabilities.empty;

  /// 文件排序：按名称（自然序，默认）或按修改时间（新的在前）。
  bool _sortByModified = false;

  // 就地展开的目录（相对仓库根路径集合），会话内保持；默认全部折叠
  final Set<String> _expandedDirs = <String>{};

  Directory get _currentDir => Directory(
    '${widget.repoDir.path}${Platform.pathSeparator}'
            '${widget.subPath.replaceAll('/', Platform.pathSeparator)}'
        .replaceAll(RegExp(r'[/\\]+$'), ''),
  );

  /// 供 part 文件里的 extension 触发重建（setState 是受保护成员）。
  void _setStateInPart(VoidCallback fn) => setState(fn);

  @override
  void initState() {
    super.initState();
    // 先用磁盘缓存渲染首帧（大仓库不必等递归扫描），后台再重扫校正
    _allNotes = NoteIndexCache.read(widget.repoDir.path);
    _bookCandidates = BookIndex.read(widget.repoDir.path);
    _loadRecentChanges();
    _progress = RepoMeta.readAllProgress(widget.repoDir.path);
    _scanNotes();
    if (widget.subPath.isEmpty) unawaited(_loadCapabilities());
  }

  Future<void> _refresh() => _scanNotes();

  /// 后台 isolate 扫描：UI 线程不做递归 listSync；更新的扫描会顶掉旧结果。
  Future<void> _scanNotes() async {
    final seq = ++_scanSeq;
    if (mounted) setState(() => _scanning = true);
    try {
      final files = await scanNotesInBackground(
        widget.repoDir.path,
        useDefaults: _scanner.useDefaults,
        customRules: _scanner.customRules,
      );
      if (!mounted || seq != _scanSeq) return;
      setState(() => _allNotes = files);
      await NoteIndexCache.write(widget.repoDir.path, files);
      final candidates = BookIndex.refreshFromFiles(widget.repoDir.path, files);
      if (mounted && seq == _scanSeq) {
        setState(() => _bookCandidates = candidates);
      }
    } on Object {
      // 扫描失败保留缓存/旧列表，不打断阅读
    } finally {
      if (mounted && seq == _scanSeq) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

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
    setState(() {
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
    setState(() {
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
    setState(() {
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
      setState(() => _contentSearching = false);
      return;
    }
    setState(() => _contentSearching = true);
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      _runContentSearch,
    );
  }

  /// 切换「文件名 / 正文」搜索。
  void _toggleContentMode() {
    _searchDebounce?.cancel();
    _contentSeq++;
    setState(() {
      _contentMode = !_contentMode;
      _contentResults = null;
      _contentTotal = 0;
      _contentSearching = false;
      _contentLoadingMore = false;
      _contentInvalidQuery = false;
    });
    if (_contentMode && _rawQuery.length >= 2) {
      setState(() => _contentSearching = true);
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
    setState(() {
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
      setState(() {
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
      setState(() {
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
    setState(() => _linkChecking = true);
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
      if (mounted) setState(() => _linkChecking = false);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final searching = _query.isNotEmpty;
    // 正文搜索：搜索框输入的内容去 md/ipynb/txt 正文里找（后台 isolate）
    final contentSearch = _contentMode && searching;
    final repoName = widget.repoDir.path.split(Platform.pathSeparator).last;
    final title = widget.subPath.isEmpty
        ? repoName
        : widget.subPath.split('/').last;

    // 树模式（设置开关，默认关）：目录就地展开/折叠；经典模式（默认）：
    // 点目录进入下一页（类似文件资源管理器），目录保留独立路由，
    // 指向目录的本地链接可正常跳转
    final treeMode = !searching && (AppPrefs.instance?.treeMode ?? false);
    final notes = searching && !_contentMode ? _searchAll() : _localNotes();
    final dirs = treeMode ? const <String>[] : _subDirs();
    final entries = treeMode ? _treeEntries() : null;
    final isEmpty = treeMode ? entries!.isEmpty : dirs.isEmpty && notes.isEmpty;

    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_query.isNotEmpty) {
            _clearSearch();
          } else {
            _searchFocus.unfocus();
          }
        },
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            IconButton(
              onPressed: () {
                Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => BookReaderPage(
                      repoRoot: widget.repoDir.path,
                      rootPath: widget.subPath,
                      files: _allNotes,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.menu_book_outlined),
              tooltip: strings('repo.ebookModeTooltip'),
            ),
            IconButton(
              onPressed: _pull,
              icon: const Icon(Icons.sync),
              tooltip: strings('repo.syncTooltip'),
            ),
            IconButton(
              tooltip: strings(
                _sortByModified ? 'repo.sortByName' : 'repo.sortByModified',
              ),
              icon: Icon(
                _sortByModified ? Icons.sort_by_alpha : Icons.schedule,
              ),
              onPressed: () =>
                  setState(() => _sortByModified = !_sortByModified),
            ),
            PopupMenuButton<String>(
              tooltip: strings('common.more'),
              onSelected: (value) {
                switch (value) {
                  case 'new-note':
                    _createLocalNote();
                  case 'unread':
                    setState(() => _unreadOnly = !_unreadOnly);
                  case 'home':
                    Navigator.popUntil(
                      context,
                      (route) =>
                          route.settings.name == 'repo-root' || route.isFirst,
                    );
                  case 'updates':
                    _checkUpdates();
                  case 'branch':
                    _switchBranch();
                  case 'links':
                    _checkLinks();
                  case 'create-book':
                    _createBookFromTree();
                  case 'precache':
                    _precacheImages();
                }
              },
              itemBuilder: (_) => [
                if (LocalFolderService.isLocalMirror(widget.repoDir.path))
                  PopupMenuItem(
                    value: 'new-note',
                    child: Row(
                      children: [
                        const Icon(Icons.note_add_outlined, size: 20),
                        const SizedBox(width: 12),
                        Text(strings('repo.menuNewNote')),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: 'create-book',
                  child: Row(
                    children: [
                      const Icon(Icons.menu_book_outlined, size: 20),
                      const SizedBox(width: 12),
                      Text(strings('repo.menuCreateBook')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'precache',
                  child: Row(
                    children: [
                      const Icon(Icons.download_for_offline_outlined, size: 20),
                      const SizedBox(width: 12),
                      Text(strings('repo.menuPrecacheImages')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'unread',
                  child: Row(
                    children: [
                      Icon(
                        _unreadOnly
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        strings(
                          _unreadOnly ? 'repo.showAllFiles' : 'repo.unreadOnly',
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.subPath.isNotEmpty)
                  PopupMenuItem(
                    value: 'home',
                    child: Row(
                      children: [
                        const Icon(Icons.home_outlined, size: 20),
                        const SizedBox(width: 12),
                        Text(strings('repo.backToRoot')),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
                if (!LocalFolderService.isLocalMirror(widget.repoDir.path))
                  PopupMenuItem(
                    value: 'updates',
                    child: Row(
                      children: [
                        const Icon(Icons.system_update_alt, size: 20),
                        const SizedBox(width: 12),
                        Text(strings('repo.menuCheckUpdates')),
                      ],
                    ),
                  ),
                if (!LocalFolderService.isLocalMirror(widget.repoDir.path))
                  PopupMenuItem(
                    value: 'branch',
                    child: Row(
                      children: [
                        const Icon(Icons.alt_route, size: 20),
                        const SizedBox(width: 12),
                        Text(strings('repo.switchBranch')),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: 'links',
                  child: Row(
                    children: [
                      const Icon(Icons.link_off, size: 20),
                      const SizedBox(width: 12),
                      Text(strings('repo.menuCheckLinks')),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SearchBar(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    hintText: _contentMode
                        ? (searching
                              ? strings('repo.searchContentActive')
                              : strings('repo.searchContent'))
                        : (searching
                              ? strings('repo.searching')
                              : strings('repo.searchFiles')),
                    leading: const Icon(Icons.search),
                    elevation: const WidgetStatePropertyAll(0),
                    constraints: const BoxConstraints(minHeight: 44),
                    trailing: [
                      if (_contentMode)
                        IconButton(
                          tooltip: strings('search.syntaxHelp'),
                          icon: const Icon(Icons.help_outline, size: 20),
                          onPressed: () => showSearchSyntaxHelp(context),
                        ),
                      IconButton(
                        tooltip: strings(
                          _contentMode
                              ? 'repo.searchFilesTooltip'
                              : 'repo.searchContent',
                        ),
                        icon: Icon(
                          _contentMode ? Icons.title : Icons.subject,
                          size: 20,
                        ),
                        onPressed: _toggleContentMode,
                      ),
                      if (searching)
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: _clearSearch,
                        ),
                    ],
                    onChanged: _onQueryChanged,
                  ),
                ),
                if (_scanning || _linkChecking)
                  const LinearProgressIndicator(minHeight: 2),
                if (widget.subPath.isEmpty) _buildCapabilityHints(theme),
                if (widget.subPath.isEmpty && !searching)
                  _buildDetectedBooks(theme),
                Expanded(
                  child: contentSearch
                      ? _buildContentResults(theme)
                      : RefreshIndicator(
                          onRefresh: _pull,
                          child: isEmpty
                              ? ListView(
                                  children: [
                                    const SizedBox(height: 120),
                                    // 首次扫描（无缓存）时显示进度，而不是误报「这里没有文件」
                                    Center(
                                      child: _allNotes == null
                                          ? const CircularProgressIndicator()
                                          : Text(strings('repo.emptyFolder')),
                                    ),
                                  ],
                                )
                              : searching
                              // 搜索模式：扁平结果列表，显示相对路径
                              ? ListView(
                                  padding: const EdgeInsets.only(bottom: 32),
                                  children: [
                                    for (final note in notes)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 4,
                                        leading: Icon(
                                          note.isBinaryArtifact
                                              ? artifactIconForExtension(
                                                  note.extension,
                                                )
                                              : note.isMarkdown
                                              ? Icons.description_outlined
                                              : note.isImage
                                              ? Icons.image_outlined
                                              : Icons.code_outlined,
                                          color: note.isMarkdown
                                              ? theme
                                                    .colorScheme
                                                    .onSurfaceVariant
                                              : note.isImage
                                              ? theme.colorScheme.tertiary
                                              : theme.colorScheme.secondary,
                                          size: 22,
                                        ),
                                        title: Text(
                                          '${note.fileName}${note.extension}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                        subtitle: Text(
                                          note.relativePath,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                        trailing: _fileTrailing(note, theme),
                                        onTap: () => _openFile(note),
                                        onLongPress: () =>
                                            _onNoteLongPress(note),
                                      ),
                                  ],
                                )
                              // 树模式（设置开关开启时）：就地展开/折叠的目录树
                              : treeMode
                              ? ListView(
                                  padding: const EdgeInsets.only(bottom: 32),
                                  children: [
                                    for (final entry in entries!)
                                      if (entry.isDir)
                                        ListTile(
                                          dense: true,
                                          minVerticalPadding: 4,
                                          contentPadding: EdgeInsets.only(
                                            left: 16 + entry.depth * 20.0,
                                            right: 16,
                                          ),
                                          leading: Icon(
                                            _expandedDirs.contains(entry.dirRel)
                                                ? Icons.folder_open_outlined
                                                : Icons.folder_outlined,
                                            color: theme.colorScheme.primary,
                                            size: 22,
                                          ),
                                          title: Text(
                                            entry.name!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                          trailing: Icon(
                                            _expandedDirs.contains(entry.dirRel)
                                                ? Icons.expand_less
                                                : Icons.expand_more,
                                            size: 18,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                          onTap: () => setState(() {
                                            if (!_expandedDirs.remove(
                                              entry.dirRel!,
                                            )) {
                                              _expandedDirs.add(entry.dirRel!);
                                            }
                                          }),
                                        )
                                      else if (entry.isEmptyPlaceholder)
                                        Padding(
                                          padding: EdgeInsets.only(
                                            left: 16 + entry.depth * 20.0 + 46,
                                            top: 6,
                                            bottom: 6,
                                          ),
                                          child: Text(
                                            strings('repo.emptyDir'),
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        )
                                      else
                                        ListTile(
                                          dense: true,
                                          minVerticalPadding: 4,
                                          // 与同层目录行同缩进（不再额外 +22，
                                          // 保证"目录与文件混排"时左侧对齐）
                                          contentPadding: EdgeInsets.only(
                                            left: 16 + entry.depth * 20.0,
                                            right: 16,
                                          ),
                                          leading: Icon(
                                            entry.note!.isBinaryArtifact
                                                ? artifactIconForExtension(
                                                    entry.note!.extension,
                                                  )
                                                : entry.note!.isMarkdown
                                                ? Icons.description_outlined
                                                : entry.note!.isImage
                                                ? Icons.image_outlined
                                                : Icons.code_outlined,
                                            color: entry.note!.isMarkdown
                                                ? theme
                                                      .colorScheme
                                                      .onSurfaceVariant
                                                : entry.note!.isImage
                                                ? theme.colorScheme.tertiary
                                                : theme.colorScheme.secondary,
                                            size: 22,
                                          ),
                                          title: Text(
                                            '${entry.note!.fileName}${entry.note!.extension}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                          trailing: _fileTrailing(
                                            entry.note!,
                                            theme,
                                          ),
                                          onTap: () => _openFile(entry.note!),
                                          onLongPress: () =>
                                              _onNoteLongPress(entry.note!),
                                        ),
                                  ],
                                )
                              // 经典模式（默认）：点目录进入下一页，
                              // 类似文件资源管理器；目录保留独立路由
                              : ListView(
                                  padding: const EdgeInsets.only(bottom: 32),
                                  children: [
                                    for (final name in dirs)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 4,
                                        leading: Icon(
                                          Icons.folder_outlined,
                                          color: theme.colorScheme.primary,
                                          size: 22,
                                        ),
                                        title: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                        onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => RepoPage(
                                              repoDir: widget.repoDir,
                                              subPath: widget.subPath.isEmpty
                                                  ? name
                                                  : '${widget.subPath}/$name',
                                            ),
                                          ),
                                        ),
                                      ),
                                    for (final note in notes)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 4,
                                        leading: Icon(
                                          note.isBinaryArtifact
                                              ? artifactIconForExtension(
                                                  note.extension,
                                                )
                                              : note.isMarkdown
                                              ? Icons.description_outlined
                                              : note.isImage
                                              ? Icons.image_outlined
                                              : Icons.code_outlined,
                                          color: note.isMarkdown
                                              ? theme
                                                    .colorScheme
                                                    .onSurfaceVariant
                                              : note.isImage
                                              ? theme.colorScheme.tertiary
                                              : theme.colorScheme.secondary,
                                          size: 22,
                                        ),
                                        title: Text(
                                          '${note.fileName}${note.extension}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                        trailing: _fileTrailing(note, theme),
                                        onTap: () => _openFile(note),
                                        onLongPress: () =>
                                            _onNoteLongPress(note),
                                      ),
                                  ],
                                ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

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
        return ListTile(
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
    unawaited(
      openNoteFile(
        context,
        repoRoot: widget.repoDir.path,
        note: note,
        findQuery: findQuery,
      ).then((_) {
        // 从阅读页回来：刷新阅读状态（读到 N% / 已读完）
        if (!mounted) return;
        setState(() {
          _progress = RepoMeta.readAllProgress(widget.repoDir.path);
        });
      }),
    );
  }

  /// 长按本地镜像里的 Markdown 笔记：弹出重命名。
  Future<void> _onNoteLongPress(NoteFile note) async {
    if (!LocalFolderService.isLocalMirror(widget.repoDir.path)) return;
    if (!note.isMarkdown) return;
    await _renameLocalNote(note);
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
    setState(() {
      _allNotes = const [];
      _recentChanges = const {};
      _contentResults = null;
      _contentTotal = 0;
      _contentLoadingMore = false;
      _expandedDirs.clear();
    });
  }
}
