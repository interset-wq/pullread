import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../git/sync_policy.dart';
import '../i18n/app_locale.dart';
import '../platforms/git_platform.dart';
import '../reader/reader_typography.dart';
import '../search/saved_search.dart';
import '../ui/code_font.dart' show kCodeFontChoices, kCodeFontJetBrains;

/// 应用级用户偏好：主题模式（跟随系统/浅/暗，持久化 + 应用内即时切换）、
/// 阅读字号（持久化）与克隆偏好（默认平台 + 默认用户名，
/// 供克隆时用短输入 `repo` / `owner/repo` 自动拼接完整 URL）。
class AppPrefs extends ChangeNotifier {
  AppPrefs._(
    this._mode,
    this._platform,
    this._defaultOwner,
    this._codeFont,
    this._keepScreenOn,
    this._codeLineNumbers,
    this._codeFoldThreshold,
    this._codeFoldEnabled,
  );

  static const _modeKey = 'themeMode';
  static const _appLanguageKey = 'appLanguage';
  static const _fontKey = 'fontIndex';
  static const _platformKey = 'gitPlatform';
  static const _ownerKey = 'defaultOwner';
  static const _codeFontKey = 'codeFont';
  static const _keepScreenOnKey = 'keepScreenOn';
  static const _codeLineNumbersKey = 'codeLineNumbers';
  static const _codeFoldThresholdKey = 'codeFoldThreshold';
  static const _lineHeightKey = 'lineHeight';
  static const _pageMarginKey = 'pageMargin';
  static const _codeFoldEnabledKey = 'codeFoldEnabled';
  static const _appIconKey = 'appIcon';
  static const _swipePagingKey = 'swipePaging';
  static const _wideTableKey = 'wideTable';
  static const _readerChapterPagingKey = 'readerChapterPaging';
  static const _ignoreDefaultsKey = 'ignoreDefaults';
  static const _ignoreRulesKey = 'ignoreRules';
  static const _detailsExpandedKey = 'detailsExpanded';
  static const _silentPullKey = 'silentPull';
  static const _syncFrequencyKey = 'syncFrequency';
  static const _lastAutoSyncAtKey = 'lastAutoSyncAt';
  static const _treeModeKey = 'treeMode';
  static const _searchHistoryKey = 'searchHistory';
  static const _savedSearchesKey = 'savedSearches';
  static const _dirTagsKey = 'dirTags';
  static const _tocNumberingKey = 'tocNumbering';
  static const _paperLightKey = 'paperLight';
  static const _paperDarkKey = 'paperDark';
  static const _obsidianCompatKey = 'obsidianCompat';
  static const _tapFeedbackKey = 'tapFeedback';
  static const _bodyFontKey = 'bodyFont';
  static const _readerTextAlignKey = 'readerTextAlign';
  static const _paragraphSpacingKey = 'paragraphSpacing';
  static const _paragraphIndentKey = 'paragraphIndent';
  static const _textScaleMultiplierKey = 'textScaleMultiplier';
  static const _autoBackupKey = 'autoBackupEnabled';
  static const _showRepoBooksKey = 'showRepoBooks';
  static const _showBooksTabKey = 'showBooksTab';
  static const _readAloudRateKey = 'readAloudRate';
  static const _autoHideChromeKey = 'autoHideChrome';

  /// 备份包中导出的设置白名单（不含本地文件夹授权等设备绑定信息）。
  static const kBackupPreferenceKeys = <String>{
    _modeKey,
    _appLanguageKey,
    _fontKey,
    _platformKey,
    _ownerKey,
    _codeFontKey,
    _keepScreenOnKey,
    _codeLineNumbersKey,
    _codeFoldThresholdKey,
    _lineHeightKey,
    _pageMarginKey,
    _codeFoldEnabledKey,
    _appIconKey,
    _swipePagingKey,
    _wideTableKey,
    _readerChapterPagingKey,
    _ignoreDefaultsKey,
    _ignoreRulesKey,
    _detailsExpandedKey,
    _silentPullKey,
    _syncFrequencyKey,
    _treeModeKey,
    _searchHistoryKey,
    _savedSearchesKey,
    _dirTagsKey,
    _tocNumberingKey,
    _paperLightKey,
    _paperDarkKey,
    _obsidianCompatKey,
    _tapFeedbackKey,
    'hapticFeedback',
    _bodyFontKey,
    _readerTextAlignKey,
    _paragraphSpacingKey,
    _paragraphIndentKey,
    _textScaleMultiplierKey,
    _autoBackupKey,
    _showRepoBooksKey,
    _showBooksTabKey,
    _readAloudRateKey,
    _autoHideChromeKey,
  };

  /// 浅色纸色可选值（白纸 / sepia 暖色），深色纸色（柔和暗 / OLED 纯黑）。
  static const kPaperLightKeys = ['white', 'sepia'];
  static const kPaperDarkKeys = ['soft', 'black'];

  /// 应用图标可选值（与 AndroidManifest activity-alias 对应）。
  static const kAppIconKeys = ['book', 'page', 'arrow', 'converge', 'tray'];

  ThemeMode _mode;
  ThemeMode get mode => _mode;

  /// Interface language. Follows the system by default; set in Settings → Language.
  AppLanguage _appLanguage = defaultAppLanguage;
  AppLanguage get appLanguage => _appLanguage;

  Future<void> setAppLanguage(AppLanguage v) async {
    if (v == _appLanguage) return;
    _appLanguage = v;
    notifyListeners();
    await _save(_appLanguageKey, v.name);
  }

  GitPlatform _platform;
  GitPlatform get platform => _platform;

  String _defaultOwner;
  String get defaultOwner => _defaultOwner;

  String _codeFont;
  String get codeFont => _codeFont;

  bool _keepScreenOn;
  bool get keepScreenOn => _keepScreenOn;

  // 新增字段声明为可空：热重载会保留旧实例，旧实例构造时没有这些
  // 参数（值为 null），getter 必须兜底默认值，否则整页崩溃。
  bool? _codeLineNumbers;
  bool get codeLineNumbers => _codeLineNumbers ?? true;

  int? _codeFoldThreshold;
  int get codeFoldThreshold => _codeFoldThreshold ?? 30;

  // 阅读排版：正文行距（倍数，默认 1.75）与水平页边距（逻辑像素，默认 16）。
  // 同 codeLineNumbers：热重载会保留无此参数的旧实例（字段为 null），
  // getter 兜底默认值，set 前用 getter 比较
  double? _lineHeight;
  double get lineHeight => _lineHeight ?? 1.75;

  double? _pageMargin;
  double get pageMargin => _pageMargin ?? 16;

  // 同 codeLineNumbers：热重载会保留无此参数的旧实例（字段为 null），
  // getter 兜底默认值，set 前用 getter 比较
  bool? _codeFoldEnabled;
  bool get codeFoldEnabled => _codeFoldEnabled ?? true;

  // 手势翻页开关：默认关闭（易与代码块/表格横滑混淆，交由用户显式开启）
  bool? _swipePaging;
  bool get swipePaging => _swipePaging ?? false;

  // 表格自然宽度开关：开启后表格始终按内容固有宽度渲染、超出视口横向
  // 滚动（v0.1.0 行为，单元格不换行）；默认开启——关闭时超宽表格自动
  // 切换为按比例分摊的换行档（7e42d04 行为）
  bool? _wideTable;
  bool get wideTable => _wideTable ?? true;

  /// 页脚翻页按文章内 `##` 标题分章，而不是在文件之间切换（默认关闭）。
  bool? _readerChapterPaging;
  bool get readerChapterPaging => _readerChapterPaging ?? false;

  // Ignore 配置（Ignore 配置）：默认隐藏规则开关
  // （点开头的文件/目录名，.git 恒忽略，见 NoteScanner）+
  // 自定义文件/目录名规则（按名字精确匹配，跨仓库生效）
  bool? _ignoreDefaults;
  bool get ignoreDefaults => _ignoreDefaults ?? true;

  List<String>? _ignoreRules;
  List<String> get ignoreRules => _ignoreRules ?? const [];

  // 折叠块（<details>）默认是否展开（未显式 open 时），默认展开
  bool? _detailsExpanded;
  bool get detailsExpanded => _detailsExpanded ?? true;

  // 启动时后台静默 pull 所有仓库：默认关闭——pull 逻辑简单，下拉刷新
  // 即可手动同步，自动 pull 意义不大
  bool? _silentPull;
  bool get silentPull => _silentPull ?? false;

  SyncFrequency? _syncFrequency;
  SyncFrequency get syncFrequency => _syncFrequency ?? SyncFrequency.launch;

  /// Wall-clock time of the last automatic background sync attempt.
  DateTime? _lastAutoSyncAt;
  DateTime? get lastAutoSyncAt => _lastAutoSyncAt;

  // 每周自动把 `.meta` 与设置备份到本地（保留最近 5 份）。
  bool? _autoBackupEnabled;
  bool get autoBackupEnabled => _autoBackupEnabled ?? false;

  // 仓库根目录是否显示「本仓库中的书」自动识别区块：默认关闭，避免普通
  // 仓库页被误判的书占位；可在设置 → 仓库与同步开启。
  bool? _showRepoBooks;
  bool get showRepoBooks => _showRepoBooks ?? false;

  /// Whether the bottom navigation shows the Bookshelf tab.
  bool? _showBooksTab;
  bool get showBooksTab => _showBooksTab ?? true;

  Future<void> setShowRepoBooks(bool v) async {
    if (v == showRepoBooks) return;
    _showRepoBooks = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_showRepoBooksKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setShowBooksTab(bool v) async {
    if (v == showBooksTab) return;
    _showBooksTab = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_showBooksTabKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  List<String> _searchHistory = const [];
  List<String> get searchHistory => _searchHistory;

  static const int maxSavedSearches = 20;
  List<SavedSearch> _savedSearches = const [];
  List<SavedSearch> get savedSearches => _savedSearches;

  bool? _dirTags;

  /// 目录名当隐式标签（标签页聚合用；没写 front-matter 的仓库也能导航）。
  bool get dirTags => _dirTags ?? true;

  // 目录章节自动编号（issue #13）：目录弹层与平板侧栏的章节标题前
  // 显示 `2.1.3` 层级编号。默认关闭——不是所有文档都适合编号。
  bool? _tocNumbering;
  bool get tocNumbering => _tocNumbering ?? true;

  Future<void> setTocNumbering(bool v) async {
    if (v == tocNumbering) return;
    _tocNumbering = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_tocNumberingKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  // 阅读纸色：浅色 'white'（默认白纸）| 'sepia'（暖色纸）；
  // 深色 'soft'（默认柔和暗）| 'black'（OLED 纯黑）。
  // 仅作用于阅读面（阅读页/代码页/编辑器），首页与设置保持品牌视觉。
  String? _paperLight;
  String get paperLight =>
      _paperLight != null && kPaperLightKeys.contains(_paperLight)
      ? _paperLight!
      : 'white';

  String? _paperDark;
  String get paperDark =>
      _paperDark != null && kPaperDarkKeys.contains(_paperDark)
      ? _paperDark!
      : 'soft';

  Future<void> setPaperLight(String v) async {
    if (!kPaperLightKeys.contains(v) || v == paperLight) return;
    _paperLight = v;
    notifyListeners();
    await _save(_paperLightKey, v);
  }

  Future<void> setPaperDark(String v) async {
    if (!kPaperDarkKeys.contains(v) || v == paperDark) return;
    _paperDark = v;
    notifyListeners();
    await _save(_paperDarkKey, v);
  }

  Future<void> setDirTags(bool v) async {
    if (_dirTags == v) return;
    _dirTags = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_dirTagsKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 记录一次搜索（去重、最新的在最前，最多 12 条）。
  Future<void> addSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final next = [q, ..._searchHistory.where((e) => e != q)];
    if (next.length > 12) next.removeRange(12, next.length);
    _searchHistory = next;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setStringList(_searchHistoryKey, next);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 删除一条搜索历史（长按历史标签）。
  Future<void> removeSearchHistory(String query) async {
    if (!_searchHistory.contains(query)) return;
    _searchHistory = List.of(_searchHistory)..remove(query);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setStringList(_searchHistoryKey, _searchHistory);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 清空全部搜索历史。
  Future<void> clearSearchHistory() async {
    if (_searchHistory.isEmpty) return;
    _searchHistory = const [];
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.remove(_searchHistoryKey);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 保存一条命名搜索（相同查询/模式/来源的旧记录会被替换并置顶）。
  Future<void> saveSearch(SavedSearch search) async {
    final query = search.query.trim();
    if (query.isEmpty) return;
    final sources = search.sources.toSet().toList()..sort();
    final normalized = SavedSearch(
      name: search.name.trim(),
      query: query,
      titleOnly: search.titleOnly,
      sources: List.unmodifiable(sources),
    );
    final next = [
      normalized,
      ..._savedSearches.where((item) => !item.sameTarget(normalized)),
    ];
    if (next.length > maxSavedSearches) {
      next.removeRange(maxSavedSearches, next.length);
    }
    _savedSearches = List.unmodifiable(next);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      if (_savedSearches.isEmpty) {
        await sp.remove(_savedSearchesKey);
      } else {
        await sp.setStringList(
          _savedSearchesKey,
          SavedSearch.encodeList(_savedSearches),
        );
      }
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 删除一条已保存的搜索。
  Future<void> removeSavedSearch(SavedSearch search) async {
    if (!_savedSearches.any(search.sameTarget)) return;
    _savedSearches = List.unmodifiable(
      _savedSearches.where((item) => !search.sameTarget(item)),
    );
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      if (_savedSearches.isEmpty) {
        await sp.remove(_savedSearchesKey);
      } else {
        await sp.setStringList(
          _savedSearchesKey,
          SavedSearch.encodeList(_savedSearches),
        );
      }
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  // 仓库页目录树模式：目录就地展开/折叠。默认关闭——经典模式（点目录
  // 进入下一页，类似文件资源管理器）才是主要导航方式，树模式下目录
  // 没有独立路由，指向目录的本地链接无法跳转
  bool? _treeMode;
  bool get treeMode => _treeMode ?? false;

  // 应用图标：'book'（摊开书，默认）/ 'page'（页即箭）/ 'arrow'（抽页成箭）
  String? _appIcon;
  String get appIcon =>
      _appIcon != null && kAppIconKeys.contains(_appIcon) ? _appIcon! : 'book';

  static AppPrefs? _instance;
  static AppPrefs? get instance => _instance;

  /// 仅测试用：清掉单例，让下一次 [load] 重新从 SharedPreferences 读取。
  @visibleForTesting
  static void resetForTest() {
    _instance = null;
  }

  /// 启动时读取持久化设置（幂等，重复调用返回同一实例）。
  /// 偏好只是"锦上添花"：读取失败或超时一律回退默认值，绝不阻塞启动。
  static Future<AppPrefs> load() async {
    if (_instance != null) return _instance!;
    return _instance = await _readFromPreferences();
  }

  static Future<AppPrefs> _readFromPreferences() async {
    ThemeMode mode = ThemeMode.system;
    var appLanguage = defaultAppLanguage;
    var platform = GitPlatform.gitcode;
    var owner = '';
    var codeFont = kCodeFontJetBrains;
    var keepScreenOn = true;
    var codeLineNumbers = true;
    var codeFoldThreshold = 30;
    var lineHeight = 1.75;
    var pageMargin = 16.0;
    var codeFoldEnabled = true;
    var appIcon = 'book';
    var swipePaging = false;
    var wideTable = true;
    var readerChapterPaging = false;
    var ignoreDefaults = true;
    var ignoreRules = const <String>[];
    var detailsExpanded = true;
    var silentPull = false;
    var syncFrequency = SyncFrequency.launch;
    int? lastAutoSyncAt;
    var autoBackupEnabled = false;
    var showRepoBooks = false;
    var showBooksTab = true;
    var treeMode = false;
    var searchHistory = const <String>[];
    var savedSearches = const <SavedSearch>[];
    var dirTags = true;
    var tocNumbering = true;
    var paperLight = 'white';
    var paperDark = 'soft';
    var obsidianCompat = false;
    var tapFeedback = true;
    var readingFontIndex = kDefaultReadingFontIndex;
    var bodyFont = ReaderFontFamily.system;
    var readerTextAlign = ReaderTextAlign.left;
    var paragraphSpacing = 0.9;
    var paragraphIndent = 0.0;
    var textScaleMultiplier = 1.0;
    var readAloudRate = 1.0;
    var autoHideChrome = true;
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      mode = switch (sp.getString(_modeKey)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      appLanguage = parseAppLanguage(sp.getString(_appLanguageKey));
      platform = GitPlatform.values.firstWhere(
        (p) => p.name == sp.getString(_platformKey),
        orElse: () => GitPlatform.gitcode,
      );
      owner = sp.getString(_ownerKey) ?? '';
      codeFont = kCodeFontChoices.contains(sp.getString(_codeFontKey))
          ? sp.getString(_codeFontKey)!
          : kCodeFontJetBrains;
      keepScreenOn = sp.getBool(_keepScreenOnKey) ?? true;
      // 旧版本曾用 setString 存 '1'/'0'，getBool 会抛类型异常被吞掉
      // 回退默认——兼容两种存量形态
      codeLineNumbers = switch (sp.get(_codeLineNumbersKey)) {
        final bool b => b,
        final String s => s != '0',
        _ => true,
      };
      codeFoldThreshold = sp.getInt(_codeFoldThresholdKey) ?? 30;
      lineHeight = (sp.getDouble(_lineHeightKey) ?? 1.75).clamp(1.4, 2.2);
      pageMargin = (sp.getDouble(_pageMarginKey) ?? 16.0).clamp(8.0, 32.0);
      codeFoldEnabled = sp.getBool(_codeFoldEnabledKey) ?? true;
      appIcon = sp.getString(_appIconKey) ?? 'book';
      swipePaging = sp.getBool(_swipePagingKey) ?? false;
      wideTable = sp.getBool(_wideTableKey) ?? true;
      readerChapterPaging = sp.getBool(_readerChapterPagingKey) ?? false;
      ignoreDefaults = sp.getBool(_ignoreDefaultsKey) ?? true;
      ignoreRules = sp.getStringList(_ignoreRulesKey) ?? const <String>[];
      detailsExpanded = sp.getBool(_detailsExpandedKey) ?? true;
      silentPull = sp.getBool(_silentPullKey) ?? false;
      syncFrequency = SyncFrequency.parse(sp.getString(_syncFrequencyKey));
      final lastAutoSync = sp.get(_lastAutoSyncAtKey);
      if (lastAutoSync is int) {
        lastAutoSyncAt = lastAutoSync;
      } else if (lastAutoSync is String) {
        lastAutoSyncAt = int.tryParse(lastAutoSync);
      }
      autoBackupEnabled = sp.getBool(_autoBackupKey) ?? false;
      showRepoBooks = sp.getBool(_showRepoBooksKey) ?? false;
      showBooksTab = sp.getBool(_showBooksTabKey) ?? true;
      treeMode = sp.getBool(_treeModeKey) ?? false;
      searchHistory = sp.getStringList(_searchHistoryKey) ?? const <String>[];
      savedSearches = SavedSearch.decodeList(
        sp.getStringList(_savedSearchesKey) ?? const <String>[],
      );
      dirTags = sp.getBool(_dirTagsKey) ?? true;
      tocNumbering = sp.getBool(_tocNumberingKey) ?? true;
      paperLight = sp.getString(_paperLightKey) ?? 'white';
      paperDark = sp.getString(_paperDarkKey) ?? 'soft';
      obsidianCompat = sp.getBool(_obsidianCompatKey) ?? false;
      tapFeedback =
          sp.getBool(_tapFeedbackKey) ?? sp.getBool('hapticFeedback') ?? true;
      readingFontIndex = sp.getInt(_fontKey) ?? kDefaultReadingFontIndex;
      bodyFont = ReaderFontFamily.normalize(sp.getString(_bodyFontKey));
      readerTextAlign = ReaderTextAlign.normalize(
        sp.getString(_readerTextAlignKey),
      );
      paragraphSpacing = (sp.getDouble(_paragraphSpacingKey) ?? 0.9).clamp(
        0.4,
        1.8,
      );
      paragraphIndent = (sp.getDouble(_paragraphIndentKey) ?? 0.0).clamp(
        0.0,
        2.5,
      );
      textScaleMultiplier = (sp.getDouble(_textScaleMultiplierKey) ?? 1.0)
          .clamp(0.8, 1.6);
      readAloudRate = (sp.getDouble(_readAloudRateKey) ?? 1.0).clamp(0.5, 2.0);
      autoHideChrome = sp.getBool(_autoHideChromeKey) ?? true;
    } on Object {
      // 保持默认（跟随系统 + GitCode）
    }
    final prefs = AppPrefs._(
      mode,
      platform,
      owner,
      codeFont,
      keepScreenOn,
      codeLineNumbers,
      codeFoldThreshold.clamp(10, 200),
      codeFoldEnabled,
    );
    prefs._appIcon = appIcon;
    prefs._appLanguage = appLanguage;
    prefs._lineHeight = lineHeight;
    prefs._pageMargin = pageMargin;
    prefs._swipePaging = swipePaging;
    prefs._wideTable = wideTable;
    prefs._readerChapterPaging = readerChapterPaging;
    prefs._ignoreDefaults = ignoreDefaults;
    prefs._ignoreRules = ignoreRules;
    prefs._detailsExpanded = detailsExpanded;
    prefs._silentPull = silentPull;
    prefs._syncFrequency = syncFrequency;
    prefs._lastAutoSyncAt = lastAutoSyncAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastAutoSyncAt);
    prefs._autoBackupEnabled = autoBackupEnabled;
    prefs._showRepoBooks = showRepoBooks;
    prefs._showBooksTab = showBooksTab;
    prefs._treeMode = treeMode;
    prefs._searchHistory = searchHistory;
    prefs._savedSearches = List.unmodifiable(savedSearches);
    prefs._dirTags = dirTags;
    prefs._tocNumbering = tocNumbering;
    if (kPaperLightKeys.contains(paperLight)) prefs._paperLight = paperLight;
    if (kPaperDarkKeys.contains(paperDark)) prefs._paperDark = paperDark;
    prefs._obsidianCompat = obsidianCompat;
    prefs._tapFeedback = tapFeedback;
    prefs._readingFontIndex = readingFontIndex;
    prefs._bodyFont = bodyFont;
    prefs._readerTextAlign = readerTextAlign;
    prefs._paragraphSpacing = paragraphSpacing;
    prefs._paragraphIndent = paragraphIndent;
    prefs._textScaleMultiplier = textScaleMultiplier;
    prefs._readAloudRate = readAloudRate;
    prefs._autoHideChrome = autoHideChrome;
    return prefs;
  }

  /// 从 SharedPreferences 重新读取并原位更新（备份导入后刷新界面与内存态）。
  Future<void> reloadFromPreferences() async {
    final fresh = await _readFromPreferences();
    _mode = fresh._mode;
    _appLanguage = fresh._appLanguage;
    _platform = fresh._platform;
    _defaultOwner = fresh._defaultOwner;
    _codeFont = fresh._codeFont;
    _keepScreenOn = fresh._keepScreenOn;
    _codeLineNumbers = fresh._codeLineNumbers;
    _codeFoldThreshold = fresh._codeFoldThreshold;
    _lineHeight = fresh._lineHeight;
    _pageMargin = fresh._pageMargin;
    _codeFoldEnabled = fresh._codeFoldEnabled;
    _swipePaging = fresh._swipePaging;
    _wideTable = fresh._wideTable;
    _readerChapterPaging = fresh._readerChapterPaging;
    _ignoreDefaults = fresh._ignoreDefaults;
    _ignoreRules = fresh._ignoreRules;
    _detailsExpanded = fresh._detailsExpanded;
    _silentPull = fresh._silentPull;
    _syncFrequency = fresh._syncFrequency;
    _lastAutoSyncAt = fresh._lastAutoSyncAt;
    _autoBackupEnabled = fresh._autoBackupEnabled;
    _showRepoBooks = fresh._showRepoBooks;
    _showBooksTab = fresh._showBooksTab;
    _treeMode = fresh._treeMode;
    _searchHistory = fresh._searchHistory;
    _savedSearches = fresh._savedSearches;
    _dirTags = fresh._dirTags;
    _tocNumbering = fresh._tocNumbering;
    _paperLight = fresh._paperLight;
    _paperDark = fresh._paperDark;
    _appIcon = fresh._appIcon;
    _obsidianCompat = fresh._obsidianCompat;
    _tapFeedback = fresh._tapFeedback;
    _bodyFont = fresh._bodyFont;
    _readerTextAlign = fresh._readerTextAlign;
    _paragraphSpacing = fresh._paragraphSpacing;
    _paragraphIndent = fresh._paragraphIndent;
    _textScaleMultiplier = fresh._textScaleMultiplier;
    _readAloudRate = fresh._readAloudRate;
    _autoHideChrome = fresh._autoHideChrome;
    _readingFontIndex = fresh._readingFontIndex;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode m) async {
    if (m == _mode) return;
    _mode = m;
    notifyListeners();
    await _save(_modeKey, m.name);
  }

  Future<void> setPlatform(GitPlatform p) async {
    if (p == _platform) return;
    _platform = p;
    notifyListeners();
    await _save(_platformKey, p.name);
  }

  Future<void> setDefaultOwner(String v) async {
    final value = v.trim();
    if (value == _defaultOwner) return;
    _defaultOwner = value;
    notifyListeners();
    await _save(_ownerKey, value);
  }

  Future<void> setCodeFont(String font) async {
    if (font == _codeFont) return;
    _codeFont = font;
    notifyListeners();
    await _save(_codeFontKey, font);
  }

  Future<void> setKeepScreenOn(bool v) async {
    if (v == _keepScreenOn) return;
    _keepScreenOn = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_keepScreenOnKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setCodeLineNumbers(bool v) async {
    if (v == codeLineNumbers) return;
    _codeLineNumbers = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_codeLineNumbersKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setCodeFoldThreshold(int lines) async {
    final value = lines.clamp(10, 200);
    if (value == codeFoldThreshold) return;
    _codeFoldThreshold = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setInt(_codeFoldThresholdKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setLineHeight(double v) async {
    final value = v.clamp(1.4, 2.2);
    if (value == lineHeight) return;
    _lineHeight = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_lineHeightKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setPageMargin(double v) async {
    final value = v.clamp(8.0, 32.0);
    if (value == pageMargin) return;
    _pageMargin = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_pageMarginKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setCodeFoldEnabled(bool v) async {
    if (v == codeFoldEnabled) return;
    _codeFoldEnabled = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_codeFoldEnabledKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setSwipePaging(bool v) async {
    if (v == swipePaging) return;
    _swipePaging = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_swipePagingKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setWideTable(bool v) async {
    if (v == wideTable) return;
    _wideTable = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_wideTableKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setReaderChapterPaging(bool v) async {
    if (v == readerChapterPaging) return;
    _readerChapterPaging = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_readerChapterPagingKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setIgnoreDefaults(bool v) async {
    if (v == ignoreDefaults) return;
    _ignoreDefaults = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_ignoreDefaultsKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setIgnoreRules(List<String> v) async {
    _ignoreRules = List.unmodifiable(v);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setStringList(_ignoreRulesKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 恢复默认：清空自定义规则并恢复默认隐藏规则开关。
  Future<void> resetIgnoreRules() async {
    _ignoreRules = const [];
    _ignoreDefaults = true;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.remove(_ignoreRulesKey);
      await sp.setBool(_ignoreDefaultsKey, true);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setDetailsExpanded(bool v) async {
    if (v == detailsExpanded) return;
    _detailsExpanded = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_detailsExpandedKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setSilentPull(bool v) async {
    if (v == silentPull) return;
    _silentPull = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_silentPullKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setSyncFrequency(SyncFrequency v) async {
    if (v == syncFrequency) return;
    _syncFrequency = v;
    notifyListeners();
    await _save(_syncFrequencyKey, v.storageKey);
  }

  /// Records an automatic sync attempt so interval policies can throttle
  /// foreground resumes. Never exported in backups.
  Future<void> markAutoSyncAttempt(DateTime at) async {
    _lastAutoSyncAt = at;
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setInt(_lastAutoSyncAtKey, at.millisecondsSinceEpoch);
    } on Object {
      // 保存失败只影响下次恢复时的节流判断
    }
  }

  Future<void> setAutoBackupEnabled(bool v) async {
    if (v == autoBackupEnabled) return;
    _autoBackupEnabled = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_autoBackupKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setTreeMode(bool v) async {
    if (v == treeMode) return;
    _treeMode = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_treeModeKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 切换应用图标（Android activity-alias，经原生通道）；
  /// 其他平台无原生实现，仅持久化偏好。
  Future<void> setAppIcon(String key) async {
    if (!kAppIconKeys.contains(key) || key == appIcon) return;
    _appIcon = key;
    notifyListeners();
    await _save(_appIconKey, key);
    try {
      await const MethodChannel('app_icon')
          .invokeMethod<bool>('setIcon', {'icon': key});
    } on Object {
      // Windows / 预览环境：通道不存在，忽略
    }
  }

  Future<void> _save(String key, String value) async {
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setString(key, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  /// 阅读字号可选值（阅读页与设置页共用同一档位，index 持久化）。
  static const kReadingFontSizes = [14.0, 16.0, 18.0, 20.0, 24.0];
  static const kDefaultReadingFontIndex = 1;

  /// 阅读字号档位索引（同 codeLineNumbers：热重载会保留旧实例，
  /// getter 兜底默认值；越界档位由 getter 拉回默认，避免崩溃）。
  int? _readingFontIndex;
  int get readingFontIndex {
    final i = _readingFontIndex ?? kDefaultReadingFontIndex;
    return i >= 0 && i < kReadingFontSizes.length
        ? i
        : kDefaultReadingFontIndex;
  }

  double get readingFontSize => kReadingFontSizes[readingFontIndex];

  Future<void> setReadingFontIndex(int index) async {
    if (index < 0 || index >= kReadingFontSizes.length) return;
    if (index == readingFontIndex) return;
    _readingFontIndex = index;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setInt(_fontKey, index);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  // Obsidian 兼容（可选）：[[笔记]] 双链、![[图片]] 嵌入、行内 #标签，
  // 以及标签页聚合行内标签。默认关闭，避免改变普通 Markdown 的显示。
  bool? _obsidianCompat;
  bool get obsidianCompat => _obsidianCompat ?? false;

  Future<void> setObsidianCompat(bool v) async {
    if (v == obsidianCompat) return;
    _obsidianCompat = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_obsidianCompatKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  // 点击反馈（振动 + 提示音）：默认开启，可在「外观与图标 → 交互」关闭；
  // 旧版本的 hapticFeedback 键作为迁移回退读取。热重载旧实例字段为 null 时
  // 由 getter 兜底为 true。
  bool? _tapFeedback;
  bool get tapFeedback => _tapFeedback ?? true;

  // 正文排版（全局默认）：字体族、对齐、段间距与首行缩进。
  // 仓库/单本书可在阅读页「排版」里局部覆盖，见 ReaderTypographyStore。
  String? _bodyFont;
  String get bodyFont => ReaderFontFamily.normalize(_bodyFont);

  String? _readerTextAlign;
  String get readerTextAlign => ReaderTextAlign.normalize(_readerTextAlign);

  double? _paragraphSpacing;
  double get paragraphSpacing => (_paragraphSpacing ?? 0.9).clamp(0.4, 1.8);

  double? _paragraphIndent;
  double get paragraphIndent => (_paragraphIndent ?? 0.0).clamp(0.0, 2.5);

  // 动态字号额外倍率：与系统字体缩放相乘，最终字号再限幅在可读范围。
  double? _textScaleMultiplier;
  double get textScaleMultiplier =>
      (_textScaleMultiplier ?? 1.0).clamp(0.8, 1.6);

  ReaderTypography get globalTypography => ReaderTypography(
    fontFamily: bodyFont,
    align: readerTextAlign,
    paragraphSpacing: paragraphSpacing,
    paragraphIndent: paragraphIndent,
  );

  Future<void> setBodyFont(String v) async {
    if (!ReaderFontFamily.keys.contains(v) || v == bodyFont) return;
    _bodyFont = v;
    notifyListeners();
    await _save(_bodyFontKey, v);
  }

  Future<void> setReaderTextAlign(String v) async {
    if (!ReaderTextAlign.keys.contains(v) || v == readerTextAlign) return;
    _readerTextAlign = v;
    notifyListeners();
    await _save(_readerTextAlignKey, v);
  }

  Future<void> setParagraphSpacing(double v) async {
    final value = v.clamp(0.4, 1.8);
    if (value == paragraphSpacing) return;
    _paragraphSpacing = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_paragraphSpacingKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setParagraphIndent(double v) async {
    final value = v.clamp(0.0, 2.5);
    if (value == paragraphIndent) return;
    _paragraphIndent = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_paragraphIndentKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setTextScaleMultiplier(double v) async {
    final value = v.clamp(0.8, 1.6);
    if (value == textScaleMultiplier) return;
    _textScaleMultiplier = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_textScaleMultiplierKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  // Read-aloud speed (0.5x–2.0x); shared by all reader sessions and included
  // in metadata backups.
  double? _readAloudRate;
  double get readAloudRate => (_readAloudRate ?? 1.0).clamp(0.5, 2.0);

  /// Whether scrolling hides the reader chrome (header/footer); false keeps
  /// the header permanently visible.
  bool? _autoHideChrome;
  bool get autoHideChrome => _autoHideChrome ?? true;

  Future<void> setReadAloudRate(double v) async {
    final value = v.clamp(0.5, 2.0).toDouble();
    if (value == readAloudRate) return;
    _readAloudRate = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setDouble(_readAloudRateKey, value);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setAutoHideChrome(bool v) async {
    if (v == autoHideChrome) return;
    _autoHideChrome = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_autoHideChromeKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }

  Future<void> setTapFeedback(bool v) async {
    if (v == tapFeedback) return;
    _tapFeedback = v;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(_tapFeedbackKey, v);
    } on Object {
      // 保存失败不影响本次会话
    }
  }
}
