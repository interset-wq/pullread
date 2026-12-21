import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// In-app localization layer.
///
/// Every user-facing string must come from this layer so the interface can be
/// switched between English (default) and Simplified Chinese at runtime. Keys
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
  'language.note': 'English is the default. Changes apply immediately.',
};

const _zhValues = <String, String>{
  'app.title': 'PullRead',
  'startup.failed': '初始化失败',
  'startup.retry': '重试',
  'common.cancel': '取消',
  'common.delete': '删除',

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
  'language.note': '默认使用英文，切换后立即生效。',
};
