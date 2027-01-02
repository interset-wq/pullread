import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';
import 'ai_settings_page.dart';
import 'appearance_settings_page.dart';
import 'data_settings_page.dart';
import 'file_display_settings_page.dart';
import 'language_settings_page.dart';
import 'reading_settings_page.dart';
import 'recent_settings_page.dart';
import 'repo_settings_page.dart';

/// 设置搜索可跳转的页面。
enum SettingsTarget {
  reading,
  recents,
  appearance,
  repo,
  fileDisplay,
  language,
  ai,
  data,
}

/// 一条可被搜索的设置项。`anchor` 与子页里的 [SettingsAnchor.id] 对应。
///
/// `titleKey` / `sectionKey` 指向 `AppStrings` 中的英文与中文文案；
/// 搜索索引同时包含两种语言的文案与别名，因此中英文查询都能命中。
class SettingsEntry {
  const SettingsEntry({
    required this.titleKey,
    required this.sectionKey,
    required this.target,
    required this.anchor,
    required this.icon,
    this.aliases = const [],
  });

  final String titleKey;
  final String sectionKey;
  final SettingsTarget target;
  final String anchor;
  final IconData icon;

  /// 别名覆盖口语、英文和常见同义词，例如「行距 / 行高 / 紧凑」。
  final List<String> aliases;

  String get pageTitleKey => switch (target) {
    SettingsTarget.reading => 'settings.readingDisplay.title',
    SettingsTarget.recents => 'settings.recent.title',
    SettingsTarget.appearance => 'settings.appearance.title',
    SettingsTarget.repo => 'settings.repo.title',
    SettingsTarget.fileDisplay => 'settings.fileDisplay.title',
    SettingsTarget.language => 'settings.language.title',
    SettingsTarget.ai => 'settings.ai.title',
    SettingsTarget.data => 'settings.data.title',
  };

  String displayTitle(AppStrings strings) => strings.get(titleKey);

  String displaySection(AppStrings strings) => strings.get(sectionKey);

  String pageTitle(AppStrings strings) => strings.get(pageTitleKey);

  String breadcrumbFor(AppStrings strings) =>
      '${pageTitle(strings)} · ${displaySection(strings)}';

  Iterable<String> get searchable sync* {
    for (final strings in const [AppStrings.en, AppStrings.zh]) {
      yield strings.get(titleKey);
      yield strings.get(sectionKey);
      yield strings.get(pageTitleKey);
    }
    yield* aliases;
  }
}

const List<SettingsEntry> kSettingsEntries = [
  SettingsEntry(
    titleKey: 'settings.search.entry.readingFontSize',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'readingFontSize',
    icon: Icons.text_fields_outlined,
    aliases: [
      '字号',
      '字体大小',
      '文字大小',
      '大字',
      '小字',
      'font',
      'font size',
      'text size',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.lineHeight',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'lineHeight',
    icon: Icons.format_line_spacing_outlined,
    aliases: [
      '行距',
      '行高',
      '间距',
      '紧凑',
      '宽松',
      '排版',
      'line height',
      'spacing',
      'leading',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.pageMargin',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'pageMargin',
    icon: Icons.padding_outlined,
    aliases: ['边距', '留白', '宽度', '排版', 'margin', 'padding'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.bodyFont',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'bodyFont',
    icon: Icons.font_download_outlined,
    aliases: ['字体', '衬线', '无衬线', 'serif', 'sans', 'font', 'typeface'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.readerTextAlign',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'readerTextAlign',
    icon: Icons.format_align_left_outlined,
    aliases: ['对齐', '两端对齐', '左对齐', 'justify', 'align', 'alignment'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.paragraphSpacing',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'paragraphSpacing',
    icon: Icons.format_line_spacing_outlined,
    aliases: ['段距', '段落', '间距', 'paragraph', 'spacing'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.paragraphIndent',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'paragraphIndent',
    icon: Icons.format_indent_increase_outlined,
    aliases: ['缩进', '首行', 'indent'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.textScaleMultiplier',
    sectionKey: 'settings.search.section.typography',
    target: SettingsTarget.reading,
    anchor: 'textScaleMultiplier',
    icon: Icons.zoom_in_outlined,
    aliases: [
      '动态字体',
      '系统字体',
      '缩放',
      '大字',
      'scale',
      'dynamic type',
      'text scaling',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.autoHideChrome',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'autoHideChrome',
    icon: Icons.fullscreen_outlined,
    aliases: [
      '沉浸式',
      '全屏',
      '顶栏',
      '标题栏',
      '自动隐藏',
      '隐藏栏',
      '常驻',
      'header',
      'immersive',
      'fullscreen',
      'auto hide',
      'chrome',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.keepScreenOn',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'keepScreenOn',
    icon: Icons.brightness_high_outlined,
    aliases: ['常亮', '熄屏', '唤醒', '屏幕', 'screen', 'awake', 'wake', 'keep on'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.swipePaging',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'swipePaging',
    icon: Icons.swipe_outlined,
    aliases: ['滑动', '翻页', '手势', '左右滑', 'swipe', 'page turn', 'paging'],
  ),
  SettingsEntry(
    titleKey: 'settings.reading.chapterPaging.title',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'chapterPaging',
    icon: Icons.auto_stories_outlined,
    aliases: ['分章', '章节', '翻页', '小节', 'chapter', 'section', 'heading'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.wideTable',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'wideTable',
    icon: Icons.table_chart_outlined,
    aliases: ['表格', '宽表', '横向滚动', '换行', 'table', 'wide', 'scroll', 'wrap'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.detailsExpanded',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'detailsExpanded',
    icon: Icons.expand_more,
    aliases: ['折叠', '展开', 'details', '摘要', 'expand', 'collapse'],
  ),
  SettingsEntry(
    titleKey: 'settings.reading.tocNumbering.title',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'tocNumbering',
    icon: Icons.format_list_numbered_rtl,
    aliases: [
      '目录',
      '编号',
      '章节',
      '章节编号',
      '目录编号',
      '标题编号',
      'toc',
      'numbering',
      'chapter',
      'heading',
      'index',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.obsidianCompat',
    sectionKey: 'settings.search.section.readingBehavior',
    target: SettingsTarget.reading,
    anchor: 'obsidianCompat',
    icon: Icons.link_outlined,
    aliases: [
      'obsidian',
      '双链',
      'wikilink',
      '嵌入',
      '行内标签',
      'inline tag',
      'embed',
      'backlink',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.codeFont',
    sectionKey: 'settings.search.section.codeBlocks',
    target: SettingsTarget.reading,
    anchor: 'codeFont',
    icon: Icons.font_download_outlined,
    aliases: ['字体', '等宽', 'mono', 'jetbrains', '代码', 'code', 'font'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.codeLineNumbers',
    sectionKey: 'settings.search.section.codeBlocks',
    target: SettingsTarget.reading,
    anchor: 'codeLineNumbers',
    icon: Icons.format_list_numbered,
    aliases: ['行号', '代码', '编号', 'line numbers', 'line number', 'code'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.codeFold',
    sectionKey: 'settings.search.section.codeBlocks',
    target: SettingsTarget.reading,
    anchor: 'codeFold',
    icon: Icons.unfold_less,
    aliases: ['折叠', '代码', '收起', 'fold', 'collapse', 'code'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.codeFoldThreshold',
    sectionKey: 'settings.search.section.codeBlocks',
    target: SettingsTarget.reading,
    anchor: 'codeFoldThreshold',
    icon: Icons.straighten,
    aliases: ['阈值', '行数', '折叠', '代码', 'threshold', 'lines', 'fold'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.recentsList',
    sectionKey: 'settings.search.section.recents',
    target: SettingsTarget.recents,
    anchor: 'recentsList',
    icon: Icons.history,
    aliases: [
      '最近阅读',
      '最近',
      '历史',
      '记录',
      '最近打开',
      '文章',
      'recent',
      'history',
      'recently opened',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.theme',
    sectionKey: 'settings.search.section.theme',
    target: SettingsTarget.appearance,
    anchor: 'theme',
    icon: Icons.palette_outlined,
    aliases: [
      '深色',
      '浅色',
      '夜间',
      '暗色',
      '跟随系统',
      '外观',
      'dark',
      'light',
      'system',
      'appearance',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.appearance.paperSection',
    sectionKey: 'settings.search.section.theme',
    target: SettingsTarget.appearance,
    anchor: 'readingPaper',
    icon: Icons.format_color_fill_outlined,
    aliases: [
      '纸色',
      '纸张',
      '底色',
      '背景',
      '暖色',
      '白纸',
      '纯黑',
      'oled',
      'sepia',
      'paper',
      'paper color',
      'background',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.appIcon',
    sectionKey: 'settings.search.section.appIcon',
    target: SettingsTarget.appearance,
    anchor: 'appIcon',
    icon: Icons.apps,
    aliases: ['图标', '启动图标', 'launcher', 'icon'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.showBooksTab',
    sectionKey: 'settings.search.section.navigation',
    target: SettingsTarget.appearance,
    anchor: 'showBooksTab',
    icon: Icons.tab_outlined,
    aliases: [
      '书架',
      '底部导航',
      '标签页',
      'tab',
      'bookshelf',
      'navigation',
      'bottom bar',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.tapFeedback',
    sectionKey: 'settings.search.section.interaction',
    target: SettingsTarget.appearance,
    anchor: 'tapFeedback',
    icon: Icons.vibration_outlined,
    aliases: [
      '振动',
      '震动',
      '触感',
      '反馈',
      '点击',
      '按钮',
      '声音',
      '音效',
      '提示音',
      'haptic',
      'vibrate',
      'vibration',
      'sound',
      'feedback',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.language.title',
    sectionKey: 'settings.search.section.language',
    target: SettingsTarget.language,
    anchor: 'language',
    icon: Icons.translate_outlined,
    aliases: [
      '语言',
      '界面语言',
      '中文',
      '简体中文',
      '英文',
      'language',
      'locale',
      'english',
      'chinese',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiEnabled',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiEnabled',
    icon: Icons.auto_awesome_outlined,
    aliases: [
      'AI',
      'AI 助手',
      '助手',
      '智能',
      '解释',
      '总结',
      'assistant',
      'explain',
      'summarize',
      'llm',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiBaseUrl',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiBaseUrl',
    icon: Icons.link_outlined,
    aliases: [
      'AI 接口',
      '接口地址',
      'API 地址',
      '服务商',
      'base url',
      'endpoint',
      'openai',
      'deepseek',
      'ollama',
      'provider',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiModel',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiModel',
    icon: Icons.memory_outlined,
    aliases: ['AI 模型', '模型名称', 'model', 'gpt', 'llm'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiApiKey',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiApiKey',
    icon: Icons.key_outlined,
    aliases: ['AI 密钥', 'API 密钥', '密钥', '令牌', 'api key', 'token', 'secret'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiInsecure',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiInsecure',
    icon: Icons.lock_open_outlined,
    aliases: ['HTTP', '明文', '不安全', '局域网', 'insecure', 'cleartext', 'lan'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiTest',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiTest',
    icon: Icons.wifi_tethering_outlined,
    aliases: ['测试连接', '连接', '连通性', 'test', 'connection', 'connectivity'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiPermMeta',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiPermMeta',
    icon: Icons.bookmark_add_outlined,
    aliases: ['元数据', '.meta', '批注', '书签', 'metadata', 'annotation', 'bookmark'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiPermLocal',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiPermLocal',
    icon: Icons.edit_note_outlined,
    aliases: ['本地', '文件夹', '写入', '笔记', 'local', 'write', 'folder', 'note'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.aiPermDiagnostics',
    sectionKey: 'settings.search.section.ai',
    target: SettingsTarget.ai,
    anchor: 'aiPermDiagnostics',
    icon: Icons.bug_report_outlined,
    aliases: ['诊断', '日志', '问题', 'diagnostics', 'logs', 'bug', 'issue'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.platform',
    sectionKey: 'settings.search.section.platform',
    target: SettingsTarget.repo,
    anchor: 'platform',
    icon: Icons.hub_outlined,
    aliases: [
      'github',
      'gitee',
      'gitcode',
      'gitlab',
      '平台',
      '地址',
      'platform',
      'default',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.owner',
    sectionKey: 'settings.search.section.owner',
    target: SettingsTarget.repo,
    anchor: 'owner',
    icon: Icons.person_outline,
    aliases: ['用户名', 'owner', '作者', '短地址', 'username', 'short url'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.silentPull',
    sectionKey: 'settings.repo.syncSection',
    target: SettingsTarget.repo,
    anchor: 'silentPull',
    icon: Icons.sync_outlined,
    aliases: [
      '自动',
      '同步',
      '拉取',
      '更新',
      '启动',
      'auto',
      'sync',
      'pull',
      'update',
      'startup',
      'schedule',
      'interval',
      'frequency',
      '定时',
      '间隔',
      '频率',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.repo.syncFrequency.title',
    sectionKey: 'settings.repo.syncSection',
    target: SettingsTarget.repo,
    anchor: 'syncFrequency',
    icon: Icons.schedule_outlined,
    aliases: [
      '自动',
      '同步',
      '频率',
      '定时',
      '间隔',
      '周期',
      '计划',
      'schedule',
      'frequency',
      'interval',
      'periodic',
      'sync',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.repo.credentials.title',
    sectionKey: 'settings.repo.syncSection',
    target: SettingsTarget.repo,
    anchor: 'credentials',
    icon: Icons.key_outlined,
    aliases: [
      '凭据',
      'Token',
      '密码',
      '私有仓库',
      '认证',
      'SSH',
      'SSH 密钥',
      '私钥',
      '公钥',
      '主机密钥',
      'credentials',
      'credential',
      'private',
      'auth',
      'password',
      'ssh',
      'key',
      'host key',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.repo.showBooks.title',
    sectionKey: 'settings.repo.syncSection',
    target: SettingsTarget.repo,
    anchor: 'showRepoBooks',
    icon: Icons.menu_book_outlined,
    aliases: [
      '本仓库中的书',
      '书籍',
      '电子书',
      '自动识别',
      '显示',
      'book',
      'books',
      'ebook',
      'detected',
      'docsify',
      'repository',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.treeMode',
    sectionKey: 'settings.repo.syncSection',
    target: SettingsTarget.repo,
    anchor: 'treeMode',
    icon: Icons.account_tree_outlined,
    aliases: ['目录', '树', '展开', '浏览', 'tree', 'folder', 'expand', 'browse'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.ignoreDefaults',
    sectionKey: 'settings.search.section.hiddenItems',
    target: SettingsTarget.fileDisplay,
    anchor: 'ignoreDefaults',
    icon: Icons.visibility_off_outlined,
    aliases: ['隐藏', '点文件', '默认忽略', '显示', 'hidden', 'dotfile', 'ignore'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.ignoreRules',
    sectionKey: 'settings.search.section.hiddenItems',
    target: SettingsTarget.fileDisplay,
    anchor: 'ignoreRules',
    icon: Icons.rule_outlined,
    aliases: ['忽略', '规则', 'dist', 'build', '隐藏', 'ignore', 'rule'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.storage',
    sectionKey: 'settings.search.section.storage',
    target: SettingsTarget.data,
    anchor: 'storage',
    icon: Icons.storage_outlined,
    aliases: [
      '缓存',
      '空间',
      '大小',
      '清理',
      '图片缓存',
      'cache',
      'space',
      'size',
      'clean',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.pending',
    sectionKey: 'settings.search.section.storage',
    target: SettingsTarget.data,
    anchor: 'pending',
    icon: Icons.cloud_done_outlined,
    aliases: ['写回', '待写回', '冲突', 'pending', '本地文件夹', 'write back', 'conflict'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.diagnostics',
    sectionKey: 'settings.search.section.storage',
    target: SettingsTarget.data,
    anchor: 'diagnostics',
    icon: Icons.bug_report_outlined,
    aliases: ['日志', '诊断', '排查', '错误', 'bug', 'log', 'diagnostics'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.backupGuide',
    sectionKey: 'settings.search.section.backup',
    target: SettingsTarget.data,
    anchor: 'backupGuide',
    icon: Icons.devices_outlined,
    aliases: [
      '备份',
      '迁移',
      '换机',
      '新设备',
      '跨设备',
      '恢复',
      'backup',
      'migrate',
      'device',
      'restore',
      'workflow',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.exportBackup',
    sectionKey: 'settings.search.section.backup',
    target: SettingsTarget.data,
    anchor: 'exportBackup',
    icon: Icons.upload_file_outlined,
    aliases: [
      '备份',
      '导出',
      'meta',
      '进度',
      '书签',
      '批注',
      '收藏',
      'backup',
      'export',
      'zip',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.importBackup',
    sectionKey: 'settings.search.section.backup',
    target: SettingsTarget.data,
    anchor: 'importBackup',
    icon: Icons.download_outlined,
    aliases: [
      '备份',
      '恢复',
      '导入',
      '还原',
      'meta',
      'backup',
      'restore',
      'import',
      'zip',
    ],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.autoBackup',
    sectionKey: 'settings.search.section.backup',
    target: SettingsTarget.data,
    anchor: 'autoBackup',
    icon: Icons.backup_outlined,
    aliases: ['备份', '自动', '每周', '本地', 'backup', 'auto', 'weekly'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.clearSearchHistory',
    sectionKey: 'settings.search.section.storage',
    target: SettingsTarget.data,
    anchor: 'clearSearchHistory',
    icon: Icons.search_off_outlined,
    aliases: ['搜索', '历史', '清空', 'search', 'history'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.clearRecents',
    sectionKey: 'settings.search.section.recents',
    target: SettingsTarget.recents,
    anchor: 'clearRecents',
    icon: Icons.history_toggle_off,
    aliases: ['阅读', '历史', '清空', '最近', 'reading', 'history'],
  ),
  SettingsEntry(
    titleKey: 'settings.search.entry.clearStars',
    sectionKey: 'settings.search.section.danger',
    target: SettingsTarget.data,
    anchor: 'clearStars',
    icon: Icons.star_outline,
    aliases: ['收藏', '星标', '清空', 'favorite', 'favorites', 'star'],
  ),
];

/// 按设置名、页面名和别名做 AND 子串匹配。
List<SettingsEntry> searchSettings(String query) {
  final terms = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (terms.isEmpty) return const [];
  return kSettingsEntries.where((entry) {
    final haystack = entry.searchable.join('\n').toLowerCase();
    return terms.every(haystack.contains);
  }).toList();
}

/// 设置搜索页：输入关键字，点结果跳到对应子页并滚动到该项。
class SettingsSearchPage extends StatefulWidget {
  const SettingsSearchPage({required this.prefs, super.key});

  final AppPrefs prefs;

  @override
  State<SettingsSearchPage> createState() => _SettingsSearchPageState();
}

class _SettingsSearchPageState extends State<SettingsSearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open(SettingsEntry entry) {
    Widget page = switch (entry.target) {
      SettingsTarget.reading => ReadingSettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
      SettingsTarget.recents => RecentSettingsPage(focus: entry.anchor),
      SettingsTarget.appearance => AppearanceSettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
      SettingsTarget.repo => RepoSettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
      SettingsTarget.fileDisplay => FileDisplaySettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
      SettingsTarget.language => LanguageSettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
      SettingsTarget.ai => AiSettingsPage(focus: entry.anchor),
      SettingsTarget.data => DataSettingsPage(
        prefs: widget.prefs,
        focus: entry.anchor,
      ),
    };
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final results = _query.trim().isEmpty
        ? const <SettingsEntry>[]
        : searchSettings(_query);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: strings.get('settings.search.hint'),
            border: InputBorder.none,
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              tooltip: strings.get('settings.search.clear'),
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                setState(() => _query = '');
                _focus.requestFocus();
              },
            ),
        ],
      ),
      body: _query.trim().isEmpty
          ? _Hint(
              onSelected: (word) {
                _controller.text = word;
                setState(() => _query = word);
                _focus.requestFocus();
              },
            )
          : results.isEmpty
          ? Center(
              child: Text(
                strings.get('settings.search.empty'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
              itemCount: results.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = results[index];
                return ListTile(
                  leading: Icon(
                    entry.icon,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(entry.displayTitle(strings)),
                  subtitle: Text(
                    entry.breadcrumbFor(strings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                  onTap: () => _open(entry),
                );
              },
            ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const exampleKeys = [
      'settings.search.example.lineHeight',
      'settings.search.example.margin',
      'settings.search.example.dark',
      'settings.search.example.cache',
      'settings.search.example.ignore',
      'settings.search.example.history',
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      children: [
        Text(
          context.s('settings.search.hintIntro'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final key in exampleKeys)
              ActionChip(
                label: Text(context.s(key)),
                onPressed: () => onSelected(context.s(key)),
              ),
          ],
        ),
      ],
    );
  }
}
