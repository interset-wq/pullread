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
import '../share/file_share.dart';
import 'search_snippet_text.dart';
import 'search_syntax_dialog.dart';

part 'repo_page_blocks.dart';
part 'repo_page_actions.dart';
part 'repo_page_controls.dart';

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
}
