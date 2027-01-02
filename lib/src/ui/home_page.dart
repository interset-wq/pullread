import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path_provider/path_provider.dart';

import '../ai/ai_settings.dart';
import '../books/book_index.dart';
import '../diagnostics/app_log.dart';
import '../git/git_credentials.dart';
import '../git/repo_auth.dart';
import '../git/repo_meta.dart';
import '../i18n/app_strings.dart';
import '../git/sync_policy.dart';
import '../git/sync_service.dart';
import '../books/book_cover_style.dart';
import '../books/book_shelf.dart';
import '../local/local_folder_service.dart';
import '../local/loose_file_service.dart';
import '../notes/note_index.dart';
import '../notes/note_scanner.dart';
import '../platforms/git_platform.dart';
import '../platforms/native_integration.dart';
import '../platforms/repo_info.dart';
import '../platforms/repo_url.dart';
import '../theme/app_prefs.dart';
import 'annotations_page.dart';
import 'bookmarks_page.dart';
import 'brand_splash.dart';
import 'desktop_shortcuts.dart';
import 'dialog_lifecycle_scope.dart';
import 'global_search_page.dart';
import 'home_feed.dart';
import 'lumi_page.dart';
import 'books/books_home_page.dart';
import 'clone_credential_hint.dart';
import 'clone_task.dart';
import 'collections_page.dart';
import 'open_note.dart';
import 'reading_queue_page.dart';
import 'pull_progress.dart';
import 'reader/book_reader_page.dart';
import 'reader/reader_tab_controller.dart';
import 'reader/reader_tabs_page.dart';
import 'repo_page.dart';
import 'settings/repo_settings_page.dart';
import 'settings/settings_page.dart';
import 'settings/theme_mode_selector.dart';
import 'tag_page.dart';
import 'update/update_check.dart';
import 'updates_page.dart';

part 'home_page_blocks.dart';
part 'home_page_clone_dialog.dart';

/// 首页：已克隆仓库卡片 + 添加仓库（克隆）。
/// 移动端优先：大卡片、下拉刷新、底部导航结构。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _sync = GitSyncService();
  bool _autoSyncing = false;
  List<Directory>? _repos;
  List<LocalFolder>? _localFolders;

  /// 本地文件夹的镜像根目录（与 [_localFolders] 同步刷新）。首页聚合、
  /// 全局搜索和续读卡都需要真实目录，提前解析好避免每帧 await。
  List<Directory> _localMirrors = const [];
  bool _cloning = false;
  bool _addingLocal = false;
  bool _launchUpdateChecked = false;
  // 克隆通知：监听 CloneTaskController 后按其版本号刷新仓库列表。
  int _seenReposRevision = 0;

  /// Native launcher shortcuts / home screen widget actions.
  StreamSubscription<NativeShortcutAction>? _nativeActionSub;
  NativeShortcutAction? _pendingNativeAction;

  /// 供克隆对话框 extension（part 文件）刷新状态：setState 是 State 的
  /// 受保护成员，extension 不能直接调用。
  void _setCloning(bool value) {
    if (mounted) setState(() => _cloning = value);
  }

  /// 供布局 extension（part 文件）切换底部 tab：setState 是 State 的
  /// 受保护成员，extension 不能直接调用。
  void _selectTab(bool local) =>
      setState(() => _tab = local ? _HomeTab.locals : _HomeTab.repos);
  bool _updatingAll = false;

  /// 各仓库/镜像里尚未读的「新增/更新」条目总数（更新收件箱的角标）。
  int _updateCount = 0;

  /// 仓库 / 本地文件夹互斥切换（默认仓库）。
  _HomeTab _tab = _HomeTab.repos;

  /// 底部导航：0 = 仓库（原有首页），1 = 书架（用户书单），2 = 多开，
  /// 3 = 设置，4 = Lumi（仅在启用 AI 时显示）。
  int _footerTab = 0;
  AiSettings? _aiSettings;

  /// 进入「多开」前的底部 tab，退出多开时恢复。
  int _previousFooterTab = 0;

  /// Opened-files folder keeps files shared/opened from other apps.
  final LooseFileInbox _looseInbox = const LooseFileInbox();
  Directory? _openedFilesDir;
  int _openedFilesCount = 0;
  bool _drainingLooseFiles = false;
  bool _looseFilesDirty = false;
  bool _looseUiReady = false;
  bool _looseStartScheduled = false;
  Future<void>? _looseCleanup;

  Future<Directory> get _reposRoot async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}repos');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final cloneTasks = CloneTaskController.instance;
    _cloning = cloneTasks.isCloning;
    _seenReposRevision = cloneTasks.reposRevision;
    cloneTasks.addListener(_onCloneTaskChanged);
    _loadRepos();
    _loadLocals();
    _silentPullAll();
    // 多开 tab 隐藏了底栏：监听总览页的「退出多开」请求，
    // 恢复进入多开之前的底部 tab。
    ReaderTabController.instance.addListener(_onTabControllerChanged);
    _looseInbox.listen(_onLooseFileAvailable);
    _looseCleanup = cleanupStaleLooseFileSessions();
    NativeIntegration.instance.attach();
    AppPrefs.instance?.addListener(_onPrefsChanged);
    unawaited(_loadAiSettings());
    _nativeActionSub = NativeIntegration.instance.actions.listen(
      _onNativeShortcut,
    );
    unawaited(_consumePendingNativeShortcut());
  }

  Future<void> _activateLooseFiles() async {
    await _looseCleanup;
    if (!mounted) return;
    _looseUiReady = true;
    _looseFilesDirty = true;
    await _drainPendingLooseFiles();
  }

  void _onLooseFileAvailable() {
    if (!mounted) return;
    _looseFilesDirty = true;
    if (!_looseUiReady) return;
    unawaited(_drainPendingLooseFiles());
  }

  Future<void> _drainPendingLooseFiles() async {
    if (!mounted || !_looseUiReady) return;
    if (_drainingLooseFiles) {
      _looseFilesDirty = true;
      return;
    }
    _drainingLooseFiles = true;
    try {
      while (mounted) {
        final pending = await _looseInbox.takePending();
        if (!mounted) return;
        if (pending == null) {
          if (_looseFilesDirty) {
            _looseFilesDirty = false;
            continue;
          }
          break;
        }
        final problem = pending.problem;
        if (problem != null) {
          _showLooseProblem(problem);
          continue;
        }
        final incoming = pending.file;
        if (incoming != null) await _openLooseFile(incoming);
      }
    } on Object catch (e) {
      if (mounted) {
        _showLooseProblem(
          LooseFileProblem(
            LooseFileProblemKind.readFailed,
            message: e.toString(),
          ),
        );
      }
    } finally {
      _drainingLooseFiles = false;
    }
  }

  Future<void> _openLooseFile(IncomingLooseFile incoming) async {
    try {
      final stored = await storeIncomingLooseFile(incoming);
      if (!mounted) return;
      await _refreshOpenedFilesMeta();
      if (!mounted) return;
      await openNoteFile(context, repoRoot: stored.repoRoot, note: stored.note);
      if (mounted) {
        await _refreshOpenedFilesMeta();
        setState(() {});
      }
    } on LooseFileProblem catch (e) {
      if (mounted) _showLooseProblem(e);
    } on Object catch (e) {
      if (mounted) {
        _showLooseProblem(
          LooseFileProblem(
            LooseFileProblemKind.readFailed,
            message: e.toString(),
          ),
        );
      }
    }
  }

  Future<void> _refreshOpenedFilesMeta() async {
    Directory? dir;
    int count = 0;
    try {
      dir = await openedFilesDir();
      count = countOpenedFiles(dir);
    } on Object {
      dir = null;
      count = 0;
    }
    if (!mounted) return;
    final mirrors = _localMirrors;
    setState(() {
      _openedFilesDir = dir;
      _openedFilesCount = count;
      if (dir != null && !mirrors.any((entry) => entry.path == dir!.path)) {
        _localMirrors = [...mirrors, dir];
      }
    });
  }

  Future<void> _openOpenedFiles() async {
    Directory? dir;
    try {
      final cached = _openedFilesDir;
      dir = cached != null && cached.existsSync()
          ? cached
          : await openedFilesDir();
    } on Object catch (e) {
      if (mounted) {
        _showLooseProblem(
          LooseFileProblem(
            LooseFileProblemKind.readFailed,
            message: e.toString(),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    final target = dir;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(repoDir: target),
        settings: const RouteSettings(name: 'repo-root'),
      ),
    );
    if (mounted) {
      await _refreshOpenedFilesMeta();
      setState(() {});
    }
  }

  String _localFolderLabel(String name) =>
      openedFilesDisplayName(name, context.strings);

  String _localSourceName(Directory dir) =>
      _localFolderLabel(dir.path.split(Platform.pathSeparator).last);

  void _showLooseProblem(LooseFileProblem problem) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(problem.localized(context.strings))),
      );
  }

  void _onTabControllerChanged() {
    if (!mounted || !ReaderTabController.instance.takeExitRequest()) return;
    setState(() => _footerTab = _previousFooterTab);
  }

  void _onPrefsChanged() {
    if (!mounted) return;
    final showBooks = AppPrefs.instance?.showBooksTab ?? true;
    setState(() {
      if (!showBooks) {
        if (_footerTab == 1) _footerTab = 0;
        if (_previousFooterTab == 1) _previousFooterTab = 0;
      }
    });
  }

  Future<void> _loadAiSettings() async {
    final settings = AiSettings.instance ?? await AiSettings.load();
    if (!mounted) return;
    settings.addListener(_onAiSettingsChanged);
    setState(() => _aiSettings = settings);
  }

  void _onAiSettingsChanged() {
    if (!mounted) return;
    final enabled = _aiSettings?.enabled ?? false;
    setState(() {
      if (!enabled) {
        if (_footerTab == 3) _footerTab = 0;
        if (_previousFooterTab == 3) _previousFooterTab = 0;
      }
    });
  }

  void _onCloneTaskChanged() {
    if (!mounted) return;
    final cloneTasks = CloneTaskController.instance;
    if (cloneTasks.reposRevision != _seenReposRevision) {
      _seenReposRevision = cloneTasks.reposRevision;
      unawaited(_loadRepos());
    }
    if (cloneTasks.isCloning != _cloning) {
      _setCloning(cloneTasks.isCloning);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_silentPullAll(startup: false));
      _refreshNativeSummary();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CloneTaskController.instance.removeListener(_onCloneTaskChanged);
    ReaderTabController.instance.removeListener(_onTabControllerChanged);
    AppPrefs.instance?.removeListener(_onPrefsChanged);
    _aiSettings?.removeListener(_onAiSettingsChanged);
    _nativeActionSub?.cancel();
    _looseInbox.cancel();
    super.dispose();
  }

  /// Refreshes persisted book indexes from existing note-index caches after
  /// repository or mirror lists reload, without rescanning large repositories.
  Future<void> _refreshBookIndexesFromCache(Iterable<Directory> dirs) async {
    for (final dir in dirs) {
      await Future<void>.delayed(Duration.zero);
      final cached = NoteIndexCache.read(dir.path);
      if (cached == null) continue;
      try {
        BookIndex.refreshFromFiles(dir.path, cached);
      } on Object {
        // Index refresh is best-effort.
      }
    }
  }

  Future<void> _loadLocals() async {
    final folders = await LocalFolderService.listFolders();
    final mirrors = <Directory>[];
    for (final folder in folders) {
      try {
        mirrors.add(await LocalFolderService.mirrorDir(folder.name));
      } on Object {
        // 单个镜像目录不可用不影响其他来源
      }
    }
    Directory? openedDir;
    try {
      openedDir = await openedFilesDir();
    } on Object {
      openedDir = null;
    }
    final localSources = <Directory>[...mirrors, ?openedDir];
    if (!mounted) return;
    setState(() {
      _localFolders = folders;
      _localMirrors = localSources;
      _openedFilesDir = openedDir;
      _openedFilesCount = openedDir == null ? 0 : countOpenedFiles(openedDir);
    });
    unawaited(_refreshUpdateCount());
    unawaited(_refreshBookIndexesFromCache([...?_repos, ...localSources]));
    _flushPendingNativeShortcut();
  }

  /// 重新统计更新收件箱的未读数（仓库 + 本地镜像的 recentChanges）。
  Future<void> _refreshUpdateCount() async {
    var total = 0;
    for (final dir in _repos ?? const <Directory>[]) {
      total += RepoMeta.readRecentChanges(dir.path).length;
    }
    for (final folder in _localFolders ?? const <LocalFolder>[]) {
      final dir = await LocalFolderService.mirrorDir(folder.name);
      total += RepoMeta.readRecentChanges(dir.path).length;
    }
    if (!mounted || total == _updateCount) return;
    setState(() => _updateCount = total);
  }

  /// 打开更新收件箱：一次性汇总所有来源的未读更新。
  Future<void> _openUpdates() async {
    final sources = <({String name, Directory root})>[];
    for (final dir in _repos ?? const <Directory>[]) {
      sources.add((
        name: dir.path.split(Platform.pathSeparator).last,
        root: dir,
      ));
    }
    for (final folder in _localFolders ?? const <LocalFolder>[]) {
      sources.add((
        name: folder.name,
        root: await LocalFolderService.mirrorDir(folder.name),
      ));
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => UpdatesPage(sources: sources)),
    );
    if (!mounted) return;
    await _refreshUpdateCount();
  }

  /// 添加本地文件夹（系统选择器授权 + 首次镜像）。
  Future<void> _addLocalFolder() async {
    if (_addingLocal) return;
    final messenger = ScaffoldMessenger.of(context);
    final strings = context.strings;
    setState(() => _addingLocal = true);
    try {
      final folder = await LocalFolderService.addFolder();
      if (folder != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              strings('home.localAdded', args: {'name': folder.name}),
            ),
          ),
        );
      }
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings('home.addFailure', args: {'error': e}))),
      );
    } finally {
      if (mounted) setState(() => _addingLocal = false);
    }
    await _loadLocals();
  }

  /// 打开本地文件夹：先重镜像拿到最新内容，再进仓库页（复用）。
  Future<void> _openLocal(LocalFolder folder) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = context.strings;
    try {
      await LocalFolderService.syncFolder(folder);
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('home.refreshFailure', args: {'error': e})),
        ),
      );
      // 镜像失败仍打开旧内容
    }
    final dir = await LocalFolderService.mirrorDir(folder.name);
    if (!mounted) return;
    // 增量同步会跳过「编辑器保存过但没写回源文件夹」的文件；这里明确
    // 提示，避免用户以为源文件夹已经是最新
    final pending = LocalFolderService.pendingCount(dir.path);
    if (pending > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings('home.pendingWritesHint', args: {'count': pending}),
          ),
        ),
      );
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(repoDir: dir),
        settings: const RouteSettings(name: 'repo-root'),
      ),
    );
  }

  /// 仅重镜像（本地卡片上的刷新按钮）。
  Future<void> _syncLocal(LocalFolder folder) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = context.strings;
    try {
      await LocalFolderService.syncFolder(folder);
      final dir = await LocalFolderService.mirrorDir(folder.name);
      final pending = LocalFolderService.pendingCount(dir.path);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            pending > 0
                ? strings('home.refreshedPending', args: {'count': pending})
                : strings('home.refreshed'),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings('home.refreshFailure', args: {'error': e})),
        ),
      );
    }
  }

  Future<void> _confirmRemoveLocal(LocalFolder folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.strings;
        return AlertDialog(
          title: Text(strings('home.removeLocalFolderTitle')),
          content: Text(
            strings('home.removeLocalFolderBody', args: {'name': folder.name}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings('common.remove')),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    await LocalFolderService.removeFolder(folder);
    await _loadLocals();
  }

  /// 启动时或回到前台到达同步间隔后，后台静默更新所有仓库：不转圈、
  /// 不弹提示，完成后仅刷新列表。失败持久化到仓库 meta，便于卡片与仓库
  /// 页提示冲突或失败原因；离线时本地内容仍可正常阅读。
  Future<void> _silentPullAll({bool startup = true}) async {
    if (_autoSyncing || _updatingAll || _cloning) return;
    final prefs = AppPrefs.instance;
    if (!(prefs?.silentPull ?? false)) return;
    final now = DateTime.now();
    if (!startup &&
        !isAutoSyncDue(
          frequency: prefs!.syncFrequency,
          lastAttemptAt: prefs.lastAutoSyncAt,
          now: now,
        )) {
      return;
    }
    _autoSyncing = true;
    try {
      // 等首轮仓库列表就绪再更新，避免与克隆/手动更新并发
      await _loadRepos();
      if (!mounted) return;
      final repos = _repos;
      if (repos == null || repos.isEmpty) return;
      final strings = context.strings;
      await prefs?.markAutoSyncAttempt(now);
      final sync = GitSyncService();
      for (final repo in repos) {
        try {
          final credential = await credentialForRepo(repo.path);
          final outcome = await sync.pull(
            repoDir: repo,
            credential: credential,
            strings: strings,
          );
          RepoMeta.touchSynced(repo.path);
          if (outcome.result != PullResult.upToDate) {
            RepoMeta.setRecentChanges(
              repo.path,
              outcome.changes,
              fromCommit: outcome.fromCommit,
              toCommit: outcome.toCommit,
            );
            await BookIndex.refresh(repo.path);
          }
        } on SyncException catch (e) {
          RepoMeta.recordSyncFailure(
            repo.path,
            message: e.message,
            diverged: e.diverged,
          );
        } on Object catch (e) {
          RepoMeta.recordSyncFailure(repo.path, message: '$e', diverged: false);
        }
      }
      if (mounted) await _loadRepos();
    } finally {
      _autoSyncing = false;
    }
  }

  /// 打开标签页：仓库 + 本地文件夹镜像一起聚合（跨来源）。
  Future<void> _openTags(List<Directory> repos) async {
    final roots = <Directory>[...repos, ..._localMirrors];
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => TagPage(roots: roots)),
    );
  }

  /// 全部收藏页（首页不再放横滑条，入口收进 ⋮ 菜单）。
  Future<void> _openStarred() async {
    final repos = _repos ?? const <Directory>[];
    final locals = _localMirrors;
    final entries = <HomeRecentEntry>[
      for (final (source, rel) in collectHomeStarred(repos, locals))
        HomeRecentEntry(
          source: source,
          relativePath: rel,
          isLocal: locals.any((dir) => dir.path == source.path),
        ),
    ];
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _FileListPage(
          title: context.s('home.starredTitle'),
          emptyText: context.s('home.starredEmpty'),
          entries: entries,
          onOpen: _openRecentEntry,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// 全部批注页（跨仓库/本地文件夹）。
  Future<void> _openAnnotations() async {
    final sources = <AnnotationSource>[];
    for (final dir in _repos ?? const <Directory>[]) {
      sources.add(
        AnnotationSource(
          name: dir.path.split(Platform.pathSeparator).last,
          root: dir,
        ),
      );
    }
    for (final dir in _localMirrors) {
      sources.add(AnnotationSource(name: _localSourceName(dir), root: dir));
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AnnotationsPage(sources: sources),
      ),
    );
  }

  /// 稍后阅读队列页（跨仓库/本地文件夹）。
  Future<void> _openReadingQueue() async {
    final sources = <ReadingQueueSource>[];
    for (final dir in _repos ?? const <Directory>[]) {
      sources.add(
        ReadingQueueSource(
          name: dir.path.split(Platform.pathSeparator).last,
          root: dir,
        ),
      );
    }
    for (final dir in _localMirrors) {
      sources.add(ReadingQueueSource(name: _localSourceName(dir), root: dir));
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReadingQueuePage(sources: sources),
      ),
    );
  }

  /// 合集页（跨仓库/本地文件夹）。
  Future<void> _openCollections() async {
    final sources = <CollectionSource>[];
    for (final dir in _repos ?? const <Directory>[]) {
      sources.add(
        CollectionSource(
          name: dir.path.split(Platform.pathSeparator).last,
          root: dir,
        ),
      );
    }
    for (final dir in _localMirrors) {
      sources.add(CollectionSource(name: _localSourceName(dir), root: dir));
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CollectionsPage(sources: sources),
      ),
    );
  }

  /// 全部书签页（跨仓库/本地文件夹）。
  Future<void> _openBookmarks() async {
    final sources = <BookmarkSource>[];
    for (final dir in _repos ?? const <Directory>[]) {
      sources.add(
        BookmarkSource(
          name: dir.path.split(Platform.pathSeparator).last,
          root: dir,
        ),
      );
    }
    for (final dir in _localMirrors) {
      sources.add(BookmarkSource(name: _localSourceName(dir), root: dir));
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => BookmarksPage(sources: sources)),
    );
  }

  Future<void> _loadRepos() async {
    List<Directory> dirs;
    try {
      final root = await _reposRoot;
      dirs = root
          .listSync(followLinks: false)
          .whereType<Directory>()
          .where(
            (d) =>
                Directory('${d.path}${Platform.pathSeparator}.git')
                    .existsSync(),
          )
          .toList();
    } on Object {
      // 取不到文档目录（权限异常/测试环境）时不要永远转圈，按空列表展示
      dirs = const [];
    }
    if (!mounted) return;
    // 置顶（仓库置顶）固定在最前，其余保持原顺序
    dirs.sort((a, b) {
      final pa = RepoMeta.isPinned(a.path) ? 0 : 1;
      final pb = RepoMeta.isPinned(b.path) ? 0 : 1;
      return pa.compareTo(pb);
    });
    setState(() => _repos = dirs);
    if (!_launchUpdateChecked) {
      _launchUpdateChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(checkForUpdateOnLaunch(context));
      });
    }
    unawaited(_refreshUpdateCount());
    unawaited(_refreshBookIndexesFromCache(dirs));
    _flushPendingNativeShortcut();
  }

  Future<void> _consumePendingNativeShortcut() async {
    final action = await NativeIntegration.instance.takePendingAction();
    if (!mounted || action == null) return;
    _onNativeShortcut(action);
  }

  void _onNativeShortcut(NativeShortcutAction action) {
    if (!mounted) return;
    if (_repos == null || _localFolders == null) {
      _pendingNativeAction = action;
      return;
    }
    _performNativeShortcut(action);
  }

  void _flushPendingNativeShortcut() {
    final action = _pendingNativeAction;
    if (!mounted || action == null || _repos == null || _localFolders == null) {
      return;
    }
    _pendingNativeAction = null;
    _performNativeShortcut(action);
  }

  void _performNativeShortcut(NativeShortcutAction action) {
    if (!mounted) return;
    final repos = _repos ?? const <Directory>[];
    final locals = _localFolders ?? const <LocalFolder>[];
    switch (action) {
      case NativeShortcutAction.bookshelf:
        setState(
          () => _footerTab = (AppPrefs.instance?.showBooksTab ?? true) ? 1 : 0,
        );
      case NativeShortcutAction.search:
        _openGlobalSearch(repos, locals);
      case NativeShortcutAction.updates:
        unawaited(_openUpdates());
      case NativeShortcutAction.continueReading:
        final recents = collectHomeRecentEntries(
          repos,
          _localMirrors,
          limit: 50,
        );
        final resume = _continueEntry(recents);
        if (resume != null) {
          _openRecentEntry(resume.entry);
          return;
        }
        final shelfBook = _shelfContinueBook(repos, _localMirrors);
        if (shelfBook != null) {
          unawaited(_openBookFromNative(shelfBook));
          return;
        }
        setState(() => _footerTab = 0);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.s('native.noContinue'))),
        );
    }
  }

  Future<void> _openBookFromNative(ShelfBook book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            BookReaderPage(repoRoot: book.repoRoot, rootPath: book.rootPath),
      ),
    );
    if (mounted) setState(() {});
  }

  void _refreshNativeSummary() {
    if (!mounted || _repos == null) return;
    final repos = _repos!;
    final recentsAll = collectHomeRecentEntries(
      repos,
      _localMirrors,
      limit: 50,
    );
    final resume = _continueEntry(recentsAll);
    final shelfContinue = resume == null
        ? _shelfContinueBook(repos, _localMirrors)
        : null;
    _emitNativeIntegration(resume?.entry, resume?.fraction, shelfContinue);
  }

  ShelfBook? _shelfContinueBook(
    List<Directory> repos,
    List<Directory> localMirrors,
  ) {
    final candidates = <ShelfBook>[];
    for (final source in [...repos, ...localMirrors]) {
      try {
        for (final book in BookShelf.shelfBooks(source.path)) {
          if (!book.isUser) continue;
          if (book.status != BookReadingStatus.reading) continue;
          if (book.progress <= 0 || book.progress >= 1) continue;
          candidates.add(book);
        }
      } on Object {
        // Individual repositories should never block the native summary.
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final ao = a.lastOpenedAt;
      final bo = b.lastOpenedAt;
      if (ao == null && bo == null) return 0;
      if (ao == null) return 1;
      if (bo == null) return -1;
      return bo.compareTo(ao);
    });
    return candidates.first;
  }

  void _syncNativeIntegration(
    HomeRecentEntry? resumeEntry,
    double? fraction,
    ShelfBook? shelfBook,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _emitNativeIntegration(resumeEntry, fraction, shelfBook);
    });
  }

  void _emitNativeIntegration(
    HomeRecentEntry? resumeEntry,
    double? fraction,
    ShelfBook? shelfBook,
  ) {
    final strings = context.strings;
    final header =
        '${strings('about.appName')} · ${strings('books.continueReading')}';
    final hasContinue = resumeEntry != null || shelfBook != null;
    final shortcuts = <NativeShortcutItem>[
      if (hasContinue)
        NativeShortcutItem(
          action: NativeShortcutAction.continueReading,
          label: strings('books.continueReading'),
        ),
      if (AppPrefs.instance?.showBooksTab ?? true)
        NativeShortcutItem(
          action: NativeShortcutAction.bookshelf,
          label: strings('nav.books'),
        ),
      NativeShortcutItem(
        action: NativeShortcutAction.search,
        label: strings('native.shortcutSearch'),
      ),
      NativeShortcutItem(
        action: NativeShortcutAction.updates,
        label: strings('native.shortcutUpdates'),
      ),
    ];
    final progress =
        (resumeEntry != null ? fraction ?? 0 : shelfBook?.progress ?? 0)
            .clamp(0.0, 1.0)
            .toDouble();
    final percentLabel = strings(
      'books.progressPercent',
      args: {'percent': (progress * 100).round()},
    );
    final continueTitle = resumeEntry?.fileName ?? shelfBook?.title;
    final coverStyle = generatedBookCoverStyle(
      continueTitle ?? strings('native.widgetEmptyTitle'),
    );
    final coverJson = coverStyle.toJson();
    NativeWidgetPayload buildPayload({
      required String title,
      required String subtitle,
      required double widgetProgress,
      required String cta,
    }) {
      return NativeWidgetPayload(
        header: header,
        title: title,
        subtitle: subtitle,
        progress: widgetProgress,
        cta: cta,
        coverBase: coverJson['base']! as String,
        coverSecond: coverJson['second']! as String,
        coverAccent: coverJson['accent']! as String,
        coverInitial: coverJson['initial']! as String,
      );
    }

    final payload = resumeEntry != null
        ? buildPayload(
            title: resumeEntry.fileName,
            subtitle: '${_sourceLabel(resumeEntry)} · $percentLabel',
            widgetProgress: progress,
            cta: strings('books.continueReading'),
          )
        : shelfBook != null
        ? buildPayload(
            title: shelfBook.title,
            subtitle: '${shelfBook.repoName} · $percentLabel',
            widgetProgress: progress,
            cta: strings('books.continueReading'),
          )
        : buildPayload(
            title: strings('native.widgetEmptyTitle'),
            subtitle: strings('native.widgetEmptySubtitle'),
            widgetProgress: -1,
            cta: strings('native.widgetOpen'),
          );
    unawaited(
      NativeIntegration.instance.sync(shortcuts: shortcuts, widget: payload),
    );
  }

  void _showThemeSheet(AppPrefs prefs) {
    showThemeModeSheet(context, prefs);
  }

  /// Footer tab indices stay stable across optional tabs:
  /// 0 repositories, 1 bookshelf, 2 tabs, 3 Lumi, 4 settings.
  int _footerDestinationIndex(
    int logical, {
    required bool showBooksTab,
    required bool aiEnabled,
  }) {
    if (logical == 0) return 0;
    if (logical == 1) return showBooksTab ? 1 : 0;
    var index = showBooksTab ? 2 : 1;
    if (logical == 2) return index;
    index++;
    if (aiEnabled) {
      if (logical == 3) return index;
      index++;
    }
    return index;
  }

  int _footerLogicalTab(
    int destinationIndex, {
    required bool showBooksTab,
    required bool aiEnabled,
  }) {
    var cursor = 0;
    if (destinationIndex == cursor) return 0;
    cursor++;
    if (showBooksTab) {
      if (destinationIndex == cursor) return 1;
      cursor++;
    }
    if (destinationIndex == cursor) return 2;
    cursor++;
    if (aiEnabled) {
      if (destinationIndex == cursor) return 3;
      cursor++;
    }
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    // 首屏仓库列表由 _loadRepos 直接读目录，通常一两帧内就绪。这里继续显示
    // 品牌闪屏（与 main.dart 的初始化页同一实现），而不是转圈；进入首页后
    // 使用静态终态，避免重播启动时的入场动画。
    if (_repos == null) return const BrandSplash(animate: false);
    if (!_looseUiReady && !_looseStartScheduled) {
      _looseStartScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_activateLooseFiles());
      });
    }
    final tokens = HomeTokens.of(context);
    final repos = _repos ?? const <Directory>[];
    final locals = _localFolders ?? const <LocalFolder>[];
    final recentsAll = collectHomeRecentEntries(
      repos,
      _localMirrors,
      limit: 50,
    );
    final resume = _continueEntry(recentsAll);
    final shelfContinue = resume == null
        ? _shelfContinueBook(repos, _localMirrors)
        : null;
    _syncNativeIntegration(resume?.entry, resume?.fraction, shelfContinue);
    final width = MediaQuery.sizeOf(context).width;
    final isLandscape = width >= 1000;
    final showBooksTab = AppPrefs.instance?.showBooksTab ?? true;
    final aiEnabled = _aiSettings?.enabled ?? false;
    var footerTab = _footerTab;
    if (!showBooksTab && footerTab == 1) footerTab = 0;
    if (!aiEnabled && footerTab == 3) footerTab = 0;
    final useRail = width >= 720 && footerTab != 2;

    Widget content = footerTab == 3
        ? const LumiPage()
        : footerTab == 4
        ? AppPrefs.instance != null
              ? SettingsPage(prefs: AppPrefs.instance!)
              : const SizedBox.shrink()
        : footerTab == 2
        ? ReaderTabsPage(sources: [...repos, ..._localMirrors], embedded: true)
        : footerTab == 1
        ? BooksHomePage(
            sources: [...repos, ..._localMirrors],
            onOpenRepository: _openRepo,
          )
        : isLandscape
        ? _buildLandscape(context, tokens, repos, locals, resume)
        : _buildPortrait(context, tokens, repos, locals, resume);

    if (useRail) {
      content = Row(
        children: [
          NavigationRail(
            selectedIndex: _footerDestinationIndex(
              footerTab,
              showBooksTab: showBooksTab,
              aiEnabled: aiEnabled,
            ),
            onDestinationSelected: (index) => setState(() {
              final logical = _footerLogicalTab(
                index,
                showBooksTab: showBooksTab,
                aiEnabled: aiEnabled,
              );
              if (logical == 2 && _footerTab != 2) {
                _previousFooterTab = _footerTab;
              }
              _footerTab = logical;
            }),
            labelType: NavigationRailLabelType.all,
            backgroundColor: tokens.paper,
            indicatorColor: tokens.greenTint,
            selectedIconTheme: IconThemeData(color: tokens.green),
            selectedLabelTextStyle: TextStyle(
              color: tokens.green,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
            unselectedIconTheme: IconThemeData(color: tokens.secondary),
            unselectedLabelTextStyle: TextStyle(
              color: tokens.secondary,
              fontSize: 12,
            ),
            destinations: [
              NavigationRailDestination(
                icon: const Icon(Icons.menu_book_outlined),
                selectedIcon: const Icon(Icons.menu_book),
                label: Text(context.s('nav.repos')),
              ),
              if (showBooksTab)
                NavigationRailDestination(
                  icon: const Icon(Icons.auto_stories_outlined),
                  selectedIcon: const Icon(Icons.auto_stories),
                  label: Text(context.s('nav.books')),
                ),
              NavigationRailDestination(
                icon: const Icon(Icons.tab_outlined),
                selectedIcon: const Icon(Icons.tab),
                label: Text(context.s('nav.tabs')),
              ),
              if (aiEnabled)
                NavigationRailDestination(
                  icon: const Icon(Icons.auto_awesome_outlined),
                  selectedIcon: const Icon(Icons.auto_awesome),
                  label: Text(context.s('nav.lumi')),
                ),
              NavigationRailDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings),
                label: Text(context.s('nav.settings')),
              ),
            ],
          ),
          VerticalDivider(width: 1, thickness: 1, color: tokens.heroDivider),
          Expanded(child: content),
        ],
      );
    }

    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _openGlobalSearch(repos, locals),
      },
      child: Scaffold(
        backgroundColor: tokens.paper,
        appBar: footerTab != 0 || isLandscape
            ? null
            : _buildAppBar(tokens, repos, locals),
        floatingActionButton: footerTab == 0
            ? FloatingActionButton(
                tooltip: context.s(
                  _tab == _HomeTab.repos
                      ? 'home.addRepo'
                      : 'home.addLocalFolder',
                ),
                backgroundColor: tokens.green,
                foregroundColor: tokens.paper,
                onPressed: (_tab == _HomeTab.repos ? _cloning : _addingLocal)
                    ? null
                    : (_tab == _HomeTab.repos
                          ? _showCloneDialog
                          : _addLocalFolder),
                child: (_tab == _HomeTab.repos ? _cloning : _addingLocal)
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.paper,
                        ),
                      )
                    : const Icon(Icons.add),
              )
            : null,
        body: content,
        // 多开 tab 全屏（隐藏底栏，浏览器体验）；通过总览页的
        // 「退出多开」返回之前的 tab。
        bottomNavigationBar: (footerTab == 2 || useRail)
            ? null
            : NavigationBar(
                selectedIndex: _footerDestinationIndex(
                  footerTab,
                  showBooksTab: showBooksTab,
                  aiEnabled: aiEnabled,
                ),
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.menu_book_outlined),
                    selectedIcon: const Icon(Icons.menu_book),
                    label: context.s('nav.repos'),
                  ),
                  if (showBooksTab)
                    NavigationDestination(
                      icon: const Icon(Icons.auto_stories_outlined),
                      selectedIcon: const Icon(Icons.auto_stories),
                      label: context.s('nav.books'),
                    ),
                  NavigationDestination(
                    icon: const Icon(Icons.tab_outlined),
                    selectedIcon: const Icon(Icons.tab),
                    label: context.s('nav.tabs'),
                  ),
                  if (aiEnabled)
                    NavigationDestination(
                      icon: const Icon(Icons.auto_awesome_outlined),
                      selectedIcon: const Icon(Icons.auto_awesome),
                      label: context.s('nav.lumi'),
                    ),
                  NavigationDestination(
                    icon: const Icon(Icons.settings_outlined),
                    selectedIcon: const Icon(Icons.settings),
                    label: context.s('nav.settings'),
                  ),
                ],
                onDestinationSelected: (index) => setState(() {
                  final logical = _footerLogicalTab(
                    index,
                    showBooksTab: showBooksTab,
                    aiEnabled: aiEnabled,
                  );
                  if (logical == 2 && _footerTab != 2) {
                    _previousFooterTab = _footerTab;
                  }
                  _footerTab = logical;
                }),
              ),
      ),
    );
  }

  Widget _buildPortrait(
    BuildContext context,
    HomeTokens tokens,
    List<Directory> repos,
    List<LocalFolder> locals,
    _ContinueTarget? resume,
  ) {
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = isTablet
            ? math.min(constraints.maxWidth, 720.0)
            : constraints.maxWidth;
        final horizontal = isTablet ? 24.0 : 20.0;
        final innerWidth = contentWidth - horizontal * 2;
        // 内容列限宽但滚动条贴边：ListView 铺满全宽，内容用 padding 缩进，
        // 否则桌面滚动条贴着限宽列的内缘而不是窗口边缘
        final sideInset = math.max(
          horizontal,
          (constraints.maxWidth - contentWidth) / 2 + horizontal,
        );
        return Column(
          children: [
            const CloneProgressBanner(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadRepos,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(sideInset, 6, sideInset, 96),
                  children: [
                    if (resume != null)
                      isTablet
                          ? HomeContinueHero(
                              title: resume.entry.fileName,
                              repo: _sourceLabel(resume.entry),
                              fraction: resume.fraction,
                              headingIndex: resume.headingIndex,
                              remainingMinutes: resume.remainingMinutes,
                              onTap: () => _openRecentEntry(resume.entry),
                            )
                          : HomeContinueRow(
                              title: resume.entry.fileName,
                              repo: _sourceLabel(resume.entry),
                              fraction: resume.fraction,
                              onTap: () => _openRecentEntry(resume.entry),
                            ),
                    const SizedBox(height: 16),
                    HomeSegmentedTabs(
                      repoCount: repos.length,
                      localCount: locals.length,
                      localSelected: _tab == _HomeTab.locals,
                      onChanged: (local) => setState(
                        () => _tab = local ? _HomeTab.locals : _HomeTab.repos,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._tabContent(
                      repos,
                      locals,
                      isTablet: isTablet,
                      contentWidth: innerWidth,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openHotDirectory(Directory repo, String subPath) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(repoDir: repo, subPath: subPath),
        settings: const RouteSettings(name: 'repo-root'),
      ),
    );
    if (!mounted) return;
    await _refreshUpdateCount();
  }

  void _openRecentEntry(HomeRecentEntry entry) {
    _openRecentFile(entry.source, entry.relativePath);
  }

  /// 打开最近阅读的文章（统一走 [openNoteFile]：清除更新标记、记录最近打开；
  /// 文件已删除时忽略）。
  Future<void> _openRecentFile(Directory repo, String relPath) async {
    final file = File(
      '${repo.path}${Platform.pathSeparator}'
      '${relPath.replaceAll('/', Platform.pathSeparator)}',
    );
    if (!file.existsSync()) return;
    final stat = file.statSync();
    await openNoteFile(
      context,
      repoRoot: repo.path,
      note: NoteFile(
        relativePath: relPath,
        absolutePath: file.path,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
    // 阅读页会更新进度：回到首页刷新「继续阅读」
    if (mounted) setState(() {});
  }

  Future<void> _openRepo(Directory repoDir) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepoPage(repoDir: repoDir),
        settings: const RouteSettings(name: 'repo-root'),
      ),
    );
    if (!mounted) return;
    // 仓库页里打开文件会清掉更新标记、拉取会新增标记
    await _refreshUpdateCount();
    await _loadRepos();
    await _loadLocals();
  }

  Future<void> _confirmDelete(Directory repo) async {
    final pageStrings = context.strings;
    final name = repo.path.split(Platform.pathSeparator).last;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final strings = dialogContext.strings;
        return AlertDialog(
          title: Text(strings('home.deleteRepo')),
          content: Text(strings('home.deleteRepoBody', args: {'name': name})),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings('common.delete')),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    try {
      final root = await _reposRoot;
      await _sync.deleteRepo(
        repo.path,
        reposRoot: root.path,
        strings: pageStrings,
      );
      RepoMeta.remove(repo.path);
      NoteIndexCache.remove(repo.path);
      BookIndex.remove(repo.path);
      await _loadRepos();
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.s('home.deleteFailure', args: {'error': e})),
          ),
        );
      }
    }
  }

  /// 顺序 pull 所有本地仓库，汇总结果提示。
  Future<void> _pullAll() async {
    final repos = _repos;
    if (repos == null || repos.isEmpty) return;
    final strings = context.strings;
    setState(() => _updatingAll = true);
    var updated = 0;
    var failed = 0;
    String? firstFailure;
    final sync = GitSyncService();
    try {
      await runWithPullProgress<void>(
        context,
        title: strings('home.updatingAllTitle'),
        action: (onProgress) async {
          for (var i = 0; i < repos.length; i++) {
            final repo = repos[i];
            final name = repo.path.split(Platform.pathSeparator).last;
            final label = '(${i + 1}/${repos.length}) $name';
            onProgress(label, null);
            try {
              final credential = await credentialForRepo(repo.path);
              final outcome = await sync.pull(
                repoDir: repo,
                credential: credential,
                strings: strings,
                onProgress: (p) => onProgress(
                  strings('home.pullingRepo', args: {'label': label}),
                  p,
                ),
              );
              RepoMeta.touchSynced(repo.path);
              if (outcome.result != PullResult.upToDate) {
                RepoMeta.setRecentChanges(
                  repo.path,
                  outcome.changes,
                  fromCommit: outcome.fromCommit,
                  toCommit: outcome.toCommit,
                );
                await BookIndex.refresh(repo.path);
                updated++;
              }
            } on SyncException catch (e) {
              RepoMeta.recordSyncFailure(
                repo.path,
                message: e.message,
                diverged: e.diverged,
              );
              failed++;
              firstFailure ??= '$name: $e';
            } on Object catch (e) {
              RepoMeta.recordSyncFailure(
                repo.path,
                message: '$e',
                diverged: false,
              );
              failed++;
              firstFailure ??= '$name: $e';
            }
          }
        },
      );
      await _loadRepos();
    } finally {
      if (mounted) {
        setState(() => _updatingAll = false);
        final detail = firstFailure == null
            ? ''
            : strings('home.failureDetail', args: {'failure': firstFailure});
        final msg = failed > 0
            ? strings(
                'home.updateSummaryMixed',
                args: {'updated': updated, 'failed': failed, 'detail': detail},
              )
            : updated > 0
            ? strings('home.updateSummaryUpdated', args: {'count': updated})
            : strings('home.updateSummaryUpToDate');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }
}
