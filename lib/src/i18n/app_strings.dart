import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// In-app localization layer.
///
/// Every user-facing string must come from this layer so the interface can be
/// shown in English or Simplified Chinese at runtime. Keys
/// must exist in both tables; `AppStrings` falls back to English if a
/// translation is missing and asserts in debug builds.
class AppStrings {
  const AppStrings._(this.locale, this._values);

  final Locale locale;
  final Map<String, String> _values;

  static const supportedLocales = <Locale>[Locale('en'), Locale('zh', 'CN')];

  static const delegate = _AppStringsDelegate();

  static const localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];

  static AppStrings forLocale(Locale? locale) =>
      locale != null && locale.languageCode == 'zh' ? zh : en;

  /// The active strings for [context], falling back to English when no
  /// localization scope is present (for example in isolated widget tests).
  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ?? en;

  /// Looks up [key] and substitutes `{name}` placeholders from [args].
  String get(String key, {Map<String, Object?>? args}) {
    final template = _values[key] ?? _enValues[key];
    assert(template != null, 'Missing AppStrings key: $key');
    if (template == null) return key;
    if (args == null || args.isEmpty) return template;
    var out = template;
    for (final entry in args.entries) {
      out = out.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return out;
  }

  @visibleForTesting
  static const Map<String, String> enValues = _enValues;

  @visibleForTesting
  static const Map<String, String> zhValues = _zhValues;

  static const en = AppStrings._(Locale('en'), _enValues);
  static const zh = AppStrings._(Locale('zh', 'CN'), _zhValues);
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'zh';

  @override
  Future<AppStrings> load(Locale locale) =>
      SynchronousFuture(AppStrings.forLocale(locale));

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

extension AppStringsContext on BuildContext {
  AppStrings get strings => AppStrings.of(this);

  String s(String key, {Map<String, Object?>? args}) =>
      AppStrings.of(this).get(key, args: args);
}

const _enValues = <String, String>{
  'app.title': 'PullRead',
  'startup.failed': 'Startup failed',
  'startup.retry': 'Retry',
  'common.cancel': 'Cancel',
  'common.delete': 'Delete',
  'common.save': 'Save',

  'nav.repos': 'Repositories',
  'nav.books': 'Bookshelf',
  'nav.tabs': 'Tabs',
  'nav.settings': 'Settings',

  'books.title': 'Bookshelf',
  'books.createTooltip': 'Create ebook',
  'books.noSources': 'No repositories or local folders available yet',
  'books.emptyTitle': 'No ebooks yet',
  'books.emptyHint':
      'Tap + to create a book from a repository tree, or add a detected book '
      'below.',
  'books.shelfSearchHint': 'Search bookshelf',
  'books.clearSearch': 'Clear search',
  'books.filterAll': 'All',
  'books.filterRepo': 'Repository',
  'books.filterFormat': 'Format',
  'books.filterStatus': 'Status',
  'books.filterValue': '{label}: {value}',
  'books.sort': 'Sort',
  'books.sortRecent': 'Recently read',
  'books.sortTitle': 'Title',
  'books.sortAdded': 'Date added',
  'books.statusReading': 'Reading',
  'books.statusUnread': 'Unread',
  'books.statusFinished': 'Finished',
  'books.continueHeroTitle': 'Continue reading',
  'books.progressPercent': '{percent}% read',
  'books.recentSection': 'Recently read',
  'books.shelfSection': 'On shelf ({count})',
  'books.filterNoMatchTitle': 'No books match your filters',
  'books.filterNoMatchHint': 'Try clearing the search or filters.',
  'books.clearFilters': 'Clear filters',
  'books.pinTooltip': 'Pin to top',
  'books.unpinTooltip': 'Unpin',
  'books.pinnedBadge': 'Pinned',
  'books.detailTitle': 'Book details',
  'books.markFinished': 'Mark as finished',
  'books.markReading': 'Mark as reading',
  'books.markUnread': 'Mark as unread',
  'books.openContents': 'Open contents',
  'books.removeFromShelf': 'Remove from shelf',
  'books.removeFromShelfTitle': 'Remove from bookshelf',
  'books.removeFromShelfBody':
      'Remove “{title}” from the bookshelf?\n'
      'Repository files are not deleted.',
  'books.removedFromShelf': 'Removed “{title}” from the bookshelf',
  'books.sourceRepo': 'Source repository',
  'books.openRepository': 'Open repository',
  'books.detailChapters': 'Chapters',
  'books.noChapters': 'No chapters',
  'books.formatBook': 'Book',
  'books.bookDetailsTooltip': 'Book details',
  'books.loadFailed': 'Could not load the bookshelf',
  'books.openBookFailed': 'Could not open this book',
  'books.chapterCountOne': '1 chapter',
  'books.chapterCount': '{count} chapters',
  'books.editTooltip': 'Edit',
  'books.selectRepo': 'Choose repository',
  'books.addToShelf': 'Add to shelf',
  'books.onShelf': 'On shelf',
  'books.startReading': 'Start reading',
  'books.openBook': 'Open',
  'books.inRepoSection': 'Books in this repository',
  'repo.missingCredential':
      'The saved credential for this private repository is missing. Add the '
      'token again in Settings, or remove and re-add the repository.',
  'books.detectedSection': 'Detected in repositories',
  'books.detectedHint':
      'Book-like repositories and docs sites found automatically.',
  'books.fromRepo': 'From {name}',
  'books.addedToShelf': 'Added “{title}” to the bookshelf',
  'books.addFailed': 'Could not save the book list',
  'books.source.user': 'User list',
  'books.source.manifest': 'Manifest',
  'books.source.summary': 'SUMMARY.md',
  'books.source.sidebar': '_sidebar.md',
  'books.source.inferred': 'Inferred',
  'books.source.config': 'Site config',
  'books.missingBannerOne': '1 chapter file is missing',
  'books.missingBanner': '{count} chapter files are missing',
  'books.refresh': 'Refresh',
  'books.removeMissing': 'Remove missing',
  'books.missingRemoved': 'Removed missing chapters from the book list',
  'books.readerTitle': 'Ebook',
  'books.saveFailed': 'Could not save the book list',
  'books.deleteChapterTitle': 'Remove chapter',
  'books.deleteChapterBody':
      'Remove “{title}” from this book list?\n'
      'Files in the repository are not deleted.',
  'books.chapterNotFound': 'Chapter file not found: {path}',
  'books.enableNumbering': 'Show chapter numbers',
  'books.disableNumbering': 'Hide chapter numbers',
  'books.switchRoot': 'Switch book',
  'books.resumeAfterMissing': 'Last chapter is missing, continue with {title}',
  'books.lastRead': 'Last read: {title}',
  'books.startFromBeginning': 'Start from the first chapter',
  'books.continueReading': 'Continue reading',
  'books.fromFirstChapter': 'First chapter',
  'books.toc': 'Contents',
  'books.editToc': 'Edit contents',
  'books.home': 'Home',
  'books.demote': 'Demote',
  'books.promote': 'Promote',
  'books.fileMissing': 'Missing file',
  'books.editChapter': 'Edit chapter',
  'books.moveUp': 'Move up',
  'books.moveDown': 'Move down',
  'books.promoteIndent': 'Promote (less indent)',
  'books.demoteIndent': 'Demote (more indent)',
  'books.emptyReaderTitle': 'No readable chapters in this directory',
  'books.emptyReaderHint':
      'Add Markdown files, or add .pullread-book.json, SUMMARY.md or '
      '_sidebar.md as a book list.',

  'clone.title': 'Add repository',
  'clone.urlLabel': 'Repository URL',
  'clone.urlHelper':
      'Short names expand with {platform} / {owner}; change this in Settings.',
  'clone.defaultOwnerPlaceholder': '<default username>',
  'clone.branchLabel': 'Branch (optional)',
  'clone.branchHint': 'Leave empty for the remote default branch',
  'clone.chooseBranchTooltip': 'Choose remote branch',
  'clone.privateToggle': 'Private repository',
  'clone.privateHint': 'Use a personal access token with read-only repo access',
  'clone.username': 'Username (optional)',
  'clone.usernameHint':
      'Leave blank for GitHub (x-access-token) or GitLab (oauth2); self-hosted '
      'servers usually need your username.',
  'clone.token': 'Token / password',
  'clone.tokenHelp':
      'Only read access is needed. The token is kept in system secure storage '
      'when “Remember credential” is on, never in the repository or backups.',
  'clone.remember': 'Remember credential',
  'clone.rememberHelp':
      'Stored in secure storage for future pull and sync; uncheck to keep it '
      'only for this session.',
  'clone.button': 'Clone',
  'clone.invalidUrl': 'Please enter a valid repository URL first',
  'clone.branchPickerTitle': 'Choose branch',
  'clone.noRemoteBranches': 'The remote has no branches',
  'clone.useDefaultBranch': 'Use default branch',
  'clone.unresolvedUrl':
      'Could not resolve the address: enter a full URL or owner/repo, or set '
      'a default username in Settings',
  'clone.urlCredentialsForbidden':
      'Do not put usernames or tokens in the repository URL; use the private '
      'repository credential fields instead',
  'clone.invalidRepoUrl':
      'Could not recognise the repository URL: the repository name must be '
      'non-empty, not start with a dot, and contain no path separators or '
      'invalid characters',
  'clone.invalidBranch':
      'Invalid branch name: it cannot contain spaces, .. or path-special '
      'characters',
  'clone.usernameRequired':
      'Enter a username for this private repository (GitHub and GitLab can use '
      'the default)',
  'clone.tokenRequired':
      'Enter a token or password for the private repository, or save one in '
      'Settings first',
  'clone.busy':
      'Another repository is already cloning; wait for it to finish or cancel '
      'it first',
  'clone.started': 'Background clone started for “{name}”; progress is shown in notifications',
  'clone.branchSwitchFailed':
      'Cloned, but switching to branch “{branch}” failed: {error} (currently '
      'on {current})',
  'clone.success': 'Cloned “{name}”',
  'clone.timeout': 'Clone timed out; check your network and try again',
  'clone.cancelled': 'Clone cancelled',
  'clone.failed': 'Clone failed: {message}',

  'tabs.new': 'New tab',
  'tabs.exit': 'Exit tabs',
  'tabs.allTooltip': 'All tabs',
  'tabs.title': 'Tabs',
  'tabs.readerTitle': 'Tab reading',
  'tabs.allTitle': 'All tabs ({count})',
  'tabs.closeTooltip': 'Close this tab',
  'tabs.noSources': 'No repositories or local folders available yet',

  'settings.title': 'Settings',
  'settings.searchTooltip': 'Search settings',
  'settings.tagline': 'PullRead · Clone once. Read, pull, repeat.',
  'settings.backTooltip': 'Back',
  'settings.readingDisplay.title': 'Reading & Display',
  'settings.readingDisplay.subtitle': 'Line height, margins & code blocks',
  'settings.recent.title': 'Recent Reading',
  'settings.recent.subtitle': 'Recently opened articles',
  'settings.appearance.title': 'Appearance & Icons',
  'settings.appearance.subtitleAndroid': 'Theme, icons & interaction',
  'settings.appearance.subtitleIos': 'Theme & interaction',
  'settings.repo.title': 'Repositories & Sync',
  'settings.repo.subtitle': 'Platform, username & sync',
  'settings.repo.credentials.title': 'Saved private repository credentials',
  'settings.repo.credentials.help':
      'Used for private repository clone, pull and update checks. Secrets are '
      'stored in the system secure storage and are never shown again.',
  'settings.repo.credentials.empty': 'No saved credentials',
  'settings.repo.credentials.add': 'Add credential',
  'settings.repo.credentials.addTitle': 'Add or update credential',
  'settings.repo.credentials.host': 'Host',
  'settings.repo.credentials.hostHint': 'github.com · git.example.com',
  'settings.repo.credentials.port': 'Port (optional)',
  'settings.repo.credentials.portInvalid': 'Port must be between 1 and 65535',
  'settings.repo.credentials.username': 'Username',
  'settings.repo.credentials.usernameHint':
      'x-access-token for GitHub, oauth2 for GitLab, or your self-hosted '
      'username',
  'settings.repo.credentials.token': 'Token / password',
  'settings.repo.credentials.required':
      'Host, username and token / password are required',
  'settings.repo.credentials.saved': 'Saved credential for {user} on {host}',
  'settings.repo.credentials.deleteTooltip': 'Delete credential',
  'settings.repo.credentials.deleteTitle': 'Delete credential',
  'settings.repo.credentials.deleteBody':
      'Delete the saved token for {user} on {host}? Existing private '
      'repositories will need a new token for future sync.',
  'settings.repo.credentials.deleted': 'Deleted saved credential for {user}',
  'settings.repo.syncSection': 'Sync & browsing',
  'settings.repo.showBooks.title': 'Books in repositories',
  'settings.repo.showBooks.subtitle': 'Show detected books on repository pages',
  'settings.repo.showBooks.help':
      'Off by default. Shows the “Books in this repository” section on '
      'repository roots. Detected books and docs sites still appear on the '
      'Bookshelf tab; changes take effect immediately.',
  'settings.reading.renderingSection': 'Rendering',
  'settings.reading.renderingHelp':
      'Web rendering uses the built-in markdown-it + KaTeX frontend for '
      'browser-accurate HTML, tables and formulas. The legacy native renderer '
      'is only kept for split view and .ipynb while those cases move to the '
      'WebView frontend; it is planned for removal before 3.0.',
  'settings.reading.renderingTitle': 'Body rendering',
  'settings.reading.renderingDetail':
      'Web rendering: offline WebView frontend for arbitrary HTML, KaTeX '
      'math, Mermaid diagrams and GitHub alerts; ebooks open as multi-page '
      'Pages sites in WebView.\n'
      'Legacy native renderer: older Flutter-widget renderer kept only for '
      'split view, .ipynb and remaining migration paths; planned for removal '
      'before 3.0 and receives no new features.',
  'settings.language.title': 'Language',
  'settings.language.subtitle': 'Interface language',
  'settings.fileDisplay.title': 'File Display',
  'settings.fileDisplay.subtitle': 'Hidden defaults & custom rules',
  'settings.fileDisplay.value': '{count} rules',
  'settings.data.title': 'Storage & Data',
  'settings.data.subtitle': 'Usage, pending writes, history & favourites',
  'settings.about.title': 'About PullRead',
  'settings.about.subtitle': 'Version, licenses & project home',

  'theme.title': 'Theme',
  'theme.system': 'Follow system',
  'theme.light': 'Light',
  'theme.dark': 'Dark',

  'language.title': 'Language',
  'language.system': 'Follow system',
  'language.english': 'English',
  'language.simplifiedChinese': '简体中文',
  'language.note':
      'Follows the system language by default. Changes apply immediately.',
  'reader.tocTooltip': 'Contents',
  'reader.bookToc': 'Book contents',
  'reader.bookSearch': 'Search book',
  'reader.pageToc': 'Page contents',
  'reader.find': 'Find',
  'reader.star': 'Add to favorites',
  'reader.unstar': 'Remove from favorites',
  'reader.rawSource': 'Raw source',
  'reader.fontSize': 'Font size',
  'reader.typography': 'Typography',
  'reader.sectionReading': 'Reading',
  'reader.sectionNavigation': 'Navigation',
  'reader.sectionBookmarks': 'Bookmarks',
  'reader.sectionAnnotations': 'Annotations',
  'reader.sectionExport': 'Export & share',
  'reader.sectionRendering': 'Rendering',
  'reader.top': 'Start of document',
  'reader.openFolder': 'Containing folder',
  'reader.addBookmark': 'Bookmark this position',
  'reader.bookmarkList': 'Bookmark list',
  'reader.noteAnnotations': 'Annotations in chapter',
  'reader.annotations': 'Annotations',
  'reader.copyFull': 'Copy full text',
  'reader.edit': 'Edit',
  'reader.nativeRender': 'Native renderer',
  'reader.reload': 'Reload',
  'reader.back': 'Back',
  'reader.more': 'More',
  'reader.pageLoadFailed': 'Page failed to load: {message}',
  'reader.pageLoadTimeout': 'Page load timed out. Please retry.',
  'reader.pagesOpenFailed': 'Could not open Pages reader: {message}',
  'reader.retry': 'Retry',
  'reader.webRender': 'Web render',
  'reader.tocTitle': 'Contents · {count}',
  'reader.untitledHeading': 'Untitled heading',
  'reader.noHeadings': 'This document has no headings',
  'reader.findHint': 'Find in document',
  'reader.findMatchLabel': 'Match {index} of {total}',
  'reader.previousMatch': 'Previous match',
  'reader.nextMatch': 'Next match',
  'reader.closeFind': 'Close find',
  'reader.appearance': 'Reading appearance',
  'reader.appearanceTheme': 'Theme',
  'reader.appearanceFontSize': 'Font size',
  'reader.appearanceLineHeight': 'Line height',
  'reader.appearanceMargin': 'Page margin',
  'reader.appearanceMore': 'Typography & layout',
  'reader.done': 'Done',
  'reader.starred': 'Added to favorites',
  'reader.unstarred': 'Removed from favorites',
  'reader.bookmarkAdded': 'Bookmark added: {title}',
  'reader.view': 'View',
  'reader.noBookmarks': 'No bookmarks here yet',
  'reader.noBookBookmarks': 'No bookmarks in this book yet',
  'reader.fileMissing': 'File not found: {path}',
  'reader.restoredHint': 'Resumed at about {percent}%',
  'reader.readFromTop': 'Start from top',
  'reader.chapterMissing': 'Chapter file missing',
  'reader.preCacheImages': 'Pre-cache book images',
  'reader.chapterUnavailable': 'Chapter not found: {path}',
  'reader.bookHeaderSemantics':
      '{book}, {chapter}, chapter {current} of {total}, {percent}% read',
  'reader.bookPages': '{count} pages',
  'reader.searchPlaceholder': 'Search book',
  'reader.searchResultsLabel': 'Search results',
  'reader.searching': 'Searching…',
  'reader.searchFound': '{count} pages found',
  'reader.searchNoResults': 'No matching chapters',
  'reader.searchFailed': 'Search failed',
  'reader.searchHits': '{count} hits',
  'reader.searchTitleMatch': 'Title match',
  'reader.closeContents': 'Close contents',
  'reader.loading': 'Rendering…',
  'reader.loadingChapter': 'Loading chapter…',
  'reader.loadChapterFailed': 'Could not load chapter (HTTP {status})',
  'reader.loadBookFailed': 'Could not load book contents (HTTP {status})',
  'reader.noChapters': 'No readable chapters in this book',
  'reader.renderFailed': 'Render failed',
  'reader.missingChapterTitle': 'Chapter file missing',
  'reader.missingChapterBody':
      'This chapter file is missing or was moved. Refresh the book list or '
      'choose another chapter.',
  'reader.missingRouteTitle': 'Chapter not found',
  'reader.missingRouteBody':
      'This route does not match any chapter in the book.',
  'reader.missingPathLabel': 'Missing file: {path}',
  'reader.openContents': 'Open contents',
  'reader.previousChapter': 'Previous chapter',
  'reader.nextChapter': 'Next chapter',
  'reader.bookBookmarks': 'Bookmarks · {count}',
  'reader.bookAnnotationsTitle': 'Annotations · {count}',
  'reader.deleteBookmark': 'Delete bookmark',
  'reader.deleteAnnotation': 'Delete annotation',
  'reader.editAnnotation': 'Edit annotation',
  'reader.exportAnnotations': 'Export annotations',
  'reader.annotationEmptyHint':
      'Long-press text and use the selection toolbar to add highlights or '
      'notes.',
  'reader.deleteAnnotationTitle': 'Delete annotation',
  'reader.deleteAnnotationBody':
      'This cannot be undone. Delete this annotation?',
  'reader.delete': 'Delete',
  'reader.cancel': 'Cancel',
};

const _zhValues = <String, String>{
  'app.title': 'PullRead',
  'startup.failed': '初始化失败',
  'startup.retry': '重试',
  'common.cancel': '取消',
  'common.delete': '删除',
  'common.save': '保存',

  'nav.repos': '仓库',
  'nav.books': '书架',
  'nav.tabs': '多开',
  'nav.settings': '设置',

  'books.title': '书架',
  'books.createTooltip': '创建电子书',
  'books.noSources': '还没有可用的仓库或本地文件夹',
  'books.emptyTitle': '还没有电子书',
  'books.emptyHint': '点 + 从仓库目录树创建电子书，或在下方添加自动识别的书。',
  'books.shelfSearchHint': '搜索书架',
  'books.clearSearch': '清除搜索',
  'books.filterAll': '全部',
  'books.filterRepo': '仓库',
  'books.filterFormat': '格式',
  'books.filterStatus': '状态',
  'books.filterValue': '{label}：{value}',
  'books.sort': '排序',
  'books.sortRecent': '最近阅读',
  'books.sortTitle': '标题',
  'books.sortAdded': '添加时间',
  'books.statusReading': '在读',
  'books.statusUnread': '未读',
  'books.statusFinished': '已读完',
  'books.continueHeroTitle': '继续阅读',
  'books.progressPercent': '已读 {percent}%',
  'books.recentSection': '最近阅读',
  'books.shelfSection': '已在书架（{count}）',
  'books.filterNoMatchTitle': '没有符合筛选条件的书',
  'books.filterNoMatchHint': '试试清空搜索或筛选条件。',
  'books.clearFilters': '清除筛选',
  'books.pinTooltip': '置顶',
  'books.unpinTooltip': '取消置顶',
  'books.pinnedBadge': '已置顶',
  'books.detailTitle': '书籍详情',
  'books.markFinished': '标记为已读完',
  'books.markReading': '标记为在读',
  'books.markUnread': '标记为未读',
  'books.openContents': '打开目录',
  'books.removeFromShelf': '从书架移除',
  'books.removeFromShelfTitle': '从书架移除',
  'books.removeFromShelfBody': '将「{title}」从书架移除？\n仓库里的文件不会被删除。',
  'books.removedFromShelf': '已将「{title}」从书架移除',
  'books.sourceRepo': '来源仓库',
  'books.openRepository': '打开仓库',
  'books.detailChapters': '章节',
  'books.noChapters': '暂无章节',
  'books.formatBook': '书籍',
  'books.bookDetailsTooltip': '书籍详情',
  'books.loadFailed': '无法加载书架',
  'books.openBookFailed': '无法打开这本书',
  'books.chapterCountOne': '1 章',
  'books.chapterCount': '{count} 章',
  'books.editTooltip': '编辑',
  'books.selectRepo': '选择仓库',
  'books.addToShelf': '加入书架',
  'books.onShelf': '已在书架',
  'books.startReading': '开始阅读',
  'books.openBook': '打开',
  'books.inRepoSection': '本仓库中的书',
  'repo.missingCredential': '缺少已保存的私有仓库凭据：请先在设置中重新保存 Token，或删除后重新添加仓库。',
  'books.detectedSection': '在仓库中发现的书',
  'books.detectedHint': '自动识别的书籍类仓库与文档站点。',
  'books.fromRepo': '来自 {name}',
  'books.addedToShelf': '已将「{title}」加入书架',
  'books.addFailed': '保存书单失败',
  'books.source.user': '用户创建',
  'books.source.manifest': '显式书单',
  'books.source.summary': 'SUMMARY.md',
  'books.source.sidebar': '_sidebar.md',
  'books.source.inferred': '目录推断',
  'books.source.config': '站点配置',
  'books.missingBannerOne': '1 个章节文件缺失',
  'books.missingBanner': '{count} 个章节文件缺失',
  'books.refresh': '刷新',
  'books.removeMissing': '移除缺失章节',
  'books.missingRemoved': '已从书单中移除缺失章节',
  'books.readerTitle': '电子书',
  'books.saveFailed': '保存失败：书单文件无法写入',
  'books.deleteChapterTitle': '删除章节',
  'books.deleteChapterBody': '将「{title}」从本书目录中移除？\n仓库里的文件不会被删除。',
  'books.chapterNotFound': '章节文件不存在：{path}',
  'books.enableNumbering': '开启目录编号',
  'books.disableNumbering': '关闭目录编号',
  'books.switchRoot': '切换书根',
  'books.resumeAfterMissing': '上次章节已缺失，继续读：{title}',
  'books.lastRead': '上次读到：{title}',
  'books.startFromBeginning': '从第一章开始阅读',
  'books.continueReading': '继续阅读',
  'books.fromFirstChapter': '从第一章',
  'books.toc': '目录',
  'books.editToc': '编辑目录',
  'books.home': '首页',
  'books.demote': '降级',
  'books.promote': '升级',
  'books.fileMissing': '文件缺失',
  'books.editChapter': '编辑章节',
  'books.moveUp': '上移',
  'books.moveDown': '下移',
  'books.promoteIndent': '升级（减少缩进）',
  'books.demoteIndent': '降级（增加缩进）',
  'books.emptyReaderTitle': '当前目录没有可读章节',
  'books.emptyReaderHint':
      '放入 Markdown 文件，或添加 .pullread-book.json、'
      'SUMMARY.md、_sidebar.md 作为书单。',

  'clone.title': '添加仓库',
  'clone.urlLabel': '仓库地址',
  'clone.urlHelper': '仅输仓库名时按 {platform} / {owner} 拼接（可在设置中修改）',
  'clone.defaultOwnerPlaceholder': '<默认用户名>',
  'clone.branchLabel': '分支（可选）',
  'clone.branchHint': '留空使用远端默认分支',
  'clone.chooseBranchTooltip': '选择远端分支',
  'clone.privateToggle': '私有仓库',
  'clone.privateHint': '使用仅授予仓库只读权限的个人访问令牌（PAT）',
  'clone.username': '用户名（可选）',
  'clone.usernameHint':
      '留空时 GitHub 使用 x-access-token，GitLab 使用 oauth2；自建服务通常需要填写实际用户名。',
  'clone.token': 'Token / 密码',
  'clone.tokenHelp':
      '只需要只读仓库权限。开启「记住此凭据」时会保存到系统安全存储，'
      '不会写入仓库文件或备份。',
  'clone.remember': '记住此凭据',
  'clone.rememberHelp': '保存到安全存储，供后续拉取和同步使用；关闭后仅在本次运行期间有效。',
  'clone.button': '克隆',
  'clone.invalidUrl': '请先填写有效的仓库地址',
  'clone.branchPickerTitle': '选择分支',
  'clone.noRemoteBranches': '远端没有可选分支',
  'clone.useDefaultBranch': '使用默认分支',
  'clone.unresolvedUrl': '无法解析地址：可输入完整 URL、用户名/仓库名，或在设置中先填写默认用户名',
  'clone.urlCredentialsForbidden': '请勿在仓库地址中填写用户名或 Token，请改用私有仓库凭据字段',
  'clone.invalidRepoUrl': '无法识别仓库地址：仓库名不能为空、不能以点开头，也不能包含路径分隔符等非法字符',
  'clone.invalidBranch': '分支名不合法：不能包含空格、.. 或路径特殊字符',
  'clone.usernameRequired': '请输入该私有仓库的用户名（GitHub / GitLab 可使用默认用户名）',
  'clone.tokenRequired': '请输入私有仓库的 Token 或密码，或先在设置中保存凭据',
  'clone.busy': '已有仓库正在克隆，请等待完成或取消后再试',
  'clone.started': '已开始后台克隆「{name}」，进度显示在通知栏',
  'clone.branchSwitchFailed': '已克隆，但切换到分支“{branch}”失败：{error}（当前为 {current}）',
  'clone.success': '已克隆「{name}」',
  'clone.timeout': '克隆超时：请检查手机网络（Wi-Fi DNS / 移动数据）后重试',
  'clone.cancelled': '已取消克隆',
  'clone.failed': '克隆失败：{message}',

  'tabs.new': '新建标签',
  'tabs.exit': '退出多开',
  'tabs.allTooltip': '全部标签',
  'tabs.title': '多开',
  'tabs.readerTitle': '标签阅读',
  'tabs.allTitle': '全部标签（{count}）',
  'tabs.closeTooltip': '关闭此标签',
  'tabs.noSources': '还没有可用的仓库或本地文件夹',

  'settings.title': '设置',
  'settings.searchTooltip': '搜索设置',
  'settings.tagline': 'PullRead · 克隆一次，常读常新',
  'settings.backTooltip': '返回',
  'settings.readingDisplay.title': '阅读与显示',
  'settings.readingDisplay.subtitle': '行距、边距与代码块',
  'settings.recent.title': '最近阅读',
  'settings.recent.subtitle': '最近打开的文章',
  'settings.appearance.title': '外观与图标',
  'settings.appearance.subtitleAndroid': '主题、图标与交互',
  'settings.appearance.subtitleIos': '主题与交互',
  'settings.repo.title': '仓库与同步',
  'settings.repo.subtitle': '平台、用户名与同步',
  'settings.repo.credentials.title': '已保存的私有仓库凭据',
  'settings.repo.credentials.help':
      '用于私有仓库的克隆、拉取和检查更新。Token 保存在系统安全存储中，'
      '保存后不再回显。',
  'settings.repo.credentials.empty': '尚未保存凭据',
  'settings.repo.credentials.add': '添加凭据',
  'settings.repo.credentials.addTitle': '添加或更新凭据',
  'settings.repo.credentials.host': '域名',
  'settings.repo.credentials.hostHint': 'github.com · git.example.com',
  'settings.repo.credentials.port': '端口（可选）',
  'settings.repo.credentials.portInvalid': '端口需在 1–65535 之间',
  'settings.repo.credentials.username': '用户名',
  'settings.repo.credentials.usernameHint':
      'GitHub 可填 x-access-token，GitLab 可填 oauth2，自建服务填实际用户名',
  'settings.repo.credentials.token': 'Token / 密码',
  'settings.repo.credentials.required': '域名、用户名和 Token / 密码均为必填',
  'settings.repo.credentials.saved': '已保存 {host} 上用户 {user} 的凭据',
  'settings.repo.credentials.deleteTooltip': '删除凭据',
  'settings.repo.credentials.deleteTitle': '删除凭据',
  'settings.repo.credentials.deleteBody':
      '删除 {host} 上用户 {user} 的已保存 Token？之后同步现有私有仓库时'
      '需要重新填写 Token。',
  'settings.repo.credentials.deleted': '已删除 {user} 的已保存凭据',
  'settings.repo.syncSection': '同步与浏览',
  'settings.repo.showBooks.title': '仓库页书籍区',
  'settings.repo.showBooks.subtitle': '在仓库根目录显示自动识别的书籍',
  'settings.repo.showBooks.help':
      '默认关闭。开启后在仓库根目录显示「本仓库中的书」区块；自动识别的书籍与'
      '文档站点仍会出现在书架标签页，切换后立即生效。',
  'settings.reading.renderingSection': '渲染引擎',
  'settings.reading.renderingHelp':
      '网页渲染使用内置的 markdown-it + KaTeX 前端，复杂 HTML、表格与公式更接近'
      '浏览器效果；旧版原生渲染器仅用于分屏与 .ipynb 等尚未迁移的场景，计划在 '
      '3.0 前移除，不再新增功能。',
  'settings.reading.renderingTitle': '正文渲染',
  'settings.reading.renderingDetail':
      '网页渲染：离线 WebView 前端，兼容任意 HTML、KaTeX 公式、Mermaid 图表与 '
      'GitHub 提示块；电子书以 Pages 多页站点在 WebView 中打开。\n'
      '旧版原生渲染器：Flutter 组件绘制，仅保留给分屏、.ipynb 等尚未迁移的路径，'
      '计划在 3.0 前移除，不再新增功能。',
  'settings.language.title': '语言',
  'settings.language.subtitle': '界面语言',
  'settings.fileDisplay.title': '文件显示',
  'settings.fileDisplay.subtitle': '隐藏默认项与自定义规则',
  'settings.fileDisplay.value': '{count} 条规则',
  'settings.data.title': '存储与数据',
  'settings.data.subtitle': '占用、待写回、历史与收藏',
  'settings.about.title': '关于 PullRead',
  'settings.about.subtitle': '版本、许可证与项目主页',

  'theme.title': '主题',
  'theme.system': '跟随系统',
  'theme.light': '浅色',
  'theme.dark': '深色',

  'language.title': '语言',
  'language.system': '跟随系统',
  'language.english': 'English',
  'language.simplifiedChinese': '简体中文',
  'language.note': '默认跟随系统语言，切换后立即生效。',
  'reader.tocTooltip': '目录',
  'reader.bookToc': '书目录',
  'reader.bookSearch': '全书搜索',
  'reader.pageToc': '本页目录',
  'reader.find': '查找',
  'reader.star': '收藏',
  'reader.unstar': '取消收藏',
  'reader.rawSource': '原文源码',
  'reader.fontSize': '字号',
  'reader.typography': '排版',
  'reader.sectionReading': '阅读',
  'reader.sectionNavigation': '导航',
  'reader.sectionBookmarks': '书签',
  'reader.sectionAnnotations': '批注',
  'reader.sectionExport': '导出与分享',
  'reader.sectionRendering': '渲染',
  'reader.top': '从头读',
  'reader.openFolder': '所在目录',
  'reader.addBookmark': '在此处加书签',
  'reader.bookmarkList': '书签列表',
  'reader.noteAnnotations': '本文批注',
  'reader.annotations': '批注',
  'reader.copyFull': '复制全文',
  'reader.edit': '编辑',
  'reader.nativeRender': '原生渲染',
  'reader.reload': '重新加载',
  'reader.back': '返回',
  'reader.more': '更多',
  'reader.pageLoadFailed': '页面加载失败：{message}',
  'reader.pageLoadTimeout': '页面加载超时，请重试。',
  'reader.pagesOpenFailed': '无法打开 Pages 阅读器：{message}',
  'reader.retry': '重试',
  'reader.webRender': '网页渲染',
  'reader.tocTitle': '目录 · {count} 项',
  'reader.untitledHeading': '未命名标题',
  'reader.noHeadings': '这篇文档没有标题',
  'reader.findHint': '在正文中查找',
  'reader.findMatchLabel': '第 {index} 处，共 {total} 处',
  'reader.previousMatch': '上一处',
  'reader.nextMatch': '下一处',
  'reader.closeFind': '关闭查找',
  'reader.appearance': '阅读外观',
  'reader.appearanceTheme': '主题',
  'reader.appearanceFontSize': '字号',
  'reader.appearanceLineHeight': '行距',
  'reader.appearanceMargin': '页边距',
  'reader.appearanceMore': '排版与版式',
  'reader.done': '完成',
  'reader.starred': '已收藏',
  'reader.unstarred': '已取消收藏',
  'reader.bookmarkAdded': '已加书签：{title}',
  'reader.view': '查看',
  'reader.noBookmarks': '这篇还没有书签',
  'reader.noBookBookmarks': '这本书还没有书签',
  'reader.fileMissing': '文件不存在：{path}',
  'reader.restoredHint': '已回到上次位置（约 {percent}%）',
  'reader.readFromTop': '从头读',
  'reader.chapterMissing': '章节文件缺失',
  'reader.preCacheImages': '预缓存本书图片',
  'reader.chapterUnavailable': '章节不存在：{path}',
  'reader.bookHeaderSemantics':
      '{book}，{chapter}，第 {current}/{total} 章，已读 {percent}%',
  'reader.bookPages': '{count} 页',
  'reader.searchPlaceholder': '搜索全书',
  'reader.searchResultsLabel': '搜索结果',
  'reader.searching': '搜索中…',
  'reader.searchFound': '找到 {count} 个页面',
  'reader.searchNoResults': '没有匹配的章节',
  'reader.searchFailed': '搜索失败',
  'reader.searchHits': '{count} 处',
  'reader.searchTitleMatch': '标题匹配',
  'reader.closeContents': '关闭目录',
  'reader.loading': '正在渲染…',
  'reader.loadingChapter': '正在加载章节…',
  'reader.loadChapterFailed': '读取章节失败（HTTP {status}）',
  'reader.loadBookFailed': '读取书单失败（HTTP {status}）',
  'reader.noChapters': '书单没有可读章节',
  'reader.renderFailed': '渲染失败',
  'reader.missingChapterTitle': '章节文件缺失',
  'reader.missingChapterBody': '该章节文件缺失或已被移动。请刷新书单或选择其他章节。',
  'reader.missingRouteTitle': '章节不存在',
  'reader.missingRouteBody': '该地址没有对应的章节。',
  'reader.missingPathLabel': '缺失文件：{path}',
  'reader.openContents': '打开目录',
  'reader.previousChapter': '上一章',
  'reader.nextChapter': '下一章',
  'reader.bookBookmarks': '书签 · {count}',
  'reader.bookAnnotationsTitle': '批注 · {count}',
  'reader.deleteBookmark': '删除书签',
  'reader.deleteAnnotation': '删除批注',
  'reader.editAnnotation': '编辑批注',
  'reader.exportAnnotations': '导出批注',
  'reader.annotationEmptyHint': '长按选中正文，用上方工具条添加高亮或批注',
  'reader.deleteAnnotationTitle': '删除批注',
  'reader.deleteAnnotationBody': '删除后无法恢复，确定要删除这条批注吗？',
  'reader.delete': '删除',
  'reader.cancel': '取消',
};
