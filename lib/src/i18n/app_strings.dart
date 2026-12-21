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

  'nav.repos': 'Repositories',
  'nav.books': 'Bookshelf',
  'nav.tabs': 'Tabs',
  'nav.settings': 'Settings',

  'books.title': 'Bookshelf',
  'books.createTooltip': 'Create ebook',
  'books.noSources': 'No repositories or local folders available yet',
  'books.emptyTitle': 'No ebooks yet',
  'books.emptyHint':
      'Tap + and pick notes from a repository tree to create one',
  'books.chapterCountOne': '1 chapter',
  'books.chapterCount': '{count} chapters',
  'books.editTooltip': 'Edit',
  'books.selectRepo': 'Choose repository',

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

  'nav.repos': '仓库',
  'nav.books': '书架',
  'nav.tabs': '多开',
  'nav.settings': '设置',

  'books.title': '书架',
  'books.createTooltip': '创建电子书',
  'books.noSources': '还没有可用的仓库或本地文件夹',
  'books.emptyTitle': '还没有电子书',
  'books.emptyHint': '点 + 从仓库目录树勾选文章创建电子书',
  'books.chapterCountOne': '1 章',
  'books.chapterCount': '{count} 章',
  'books.editTooltip': '编辑',
  'books.selectRepo': '选择仓库',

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
