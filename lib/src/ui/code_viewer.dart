import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../ai/ai_prompt.dart';
import '../ai/ai_types.dart';
import '../diagnostics/app_log.dart';
import '../i18n/app_strings.dart';
import '../notes/code_outline.dart';
import '../notes/lfs_pointer.dart';
import '../share/file_share.dart';
import '../theme/app_prefs.dart';
import '../theme/reading_paper.dart';
import '../utils/dir_size.dart' show formatBytes;
import '../utils/text_encoding.dart';
import 'ai_access.dart';
import 'code_font.dart';
import 'code_view.dart';
import 'desktop_shortcuts.dart';
import 'reader/ai_result_sheet.dart';
import 'reader/reading_chrome.dart';
import 'text_format_labels.dart';

/// 代码查看器的单文件预览上限：超出后只读取前 5 MB，避免整文件高亮卡死 UI。
const int kCodeViewerMaxBytes = 5 * 1024 * 1024;

/// 编码面板的选择结果；`null` 表示恢复自动检测。
class _EncodingChoice {
  const _EncodingChoice(this.encoding);

  final TextFileEncoding? encoding;
}

/// 代码文件只读查看页：语法高亮 + 行号 + 大纲跳转 + 文内查找 + 自动换行。
///
/// 正文渲染与 Markdown 的 Raw 模式共用 [CodeView]，本页只负责读文件、
/// 推断语言并把工具条接到 AppBar。
class CodeViewerPage extends StatefulWidget {
  const CodeViewerPage({
    required this.path,
    required this.fileName,
    this.chromeController,
    super.key,
  });

  final String path;
  final String fileName;

  /// Optional shared immersive chrome state; the page owns one when omitted.
  final ReadingChromeController? chromeController;

  @override
  State<CodeViewerPage> createState() => _CodeViewerPageState();
}

class _CodeViewerPageState extends State<CodeViewerPage> {
  late Future<String> _content;
  List<CodeSymbol> _symbols = const [];
  final _controller = CodeViewController();
  late final ReadingChromeController _chrome;
  late final bool _ownsChrome;

  /// 大文件保护：超过 [kCodeViewerMaxBytes] 时只读取并显示前 5 MB。
  bool _truncated = false;
  int _totalBytes = 0;

  /// 当前用于解码的编码；[_encodingOverride] 为空时跟随自动检测结果。
  TextFileEncoding _detectedEncoding = TextFileEncoding.utf8;
  TextFileEncoding _encoding = TextFileEncoding.utf8;
  TextFileEncoding? _encodingOverride;
  TextLineEnding _lineEnding = TextLineEnding.none;
  bool _decodeFallback = false;

  /// 非空表示内容是 Git LFS 指针：保留原文展示，并在顶部提示实际内容未下载。
  LfsPointer? _lfsPointer;

  /// Last decoded source text; used by the explicit AI explain action only.
  String? _sourceText;

  /// 每次重新读取递增；过期的异步读取不能覆盖较新的编码选择结果。
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _chrome = widget.chromeController ?? ReadingChromeController();
    _ownsChrome = widget.chromeController == null;
    _chrome.setAutoHide(AppPrefs.instance?.autoHideChrome ?? true);
    _chrome.addListener(_onChromeChanged);
    _controller.addListener(_onControllerChanged);
    _content = _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final autoHide = AppPrefs.instance?.autoHideChrome ?? true;
    if (_chrome.autoHideEnabled != autoHide) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chrome.setAutoHide(autoHide);
      });
    }
  }

  @override
  void dispose() {
    _chrome.removeListener(_onChromeChanged);
    if (_ownsChrome) _chrome.dispose();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onChromeChanged() {
    if (mounted) setState(() {});
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<String> _load() async {
    final generation = ++_loadGeneration;
    final encodingOverride = _encodingOverride;
    // 大文件（日志、生成代码、压缩包误判等）整文件高亮会卡死 UI 甚至 OOM：
    // 只读前 5 MB，并在正文上方提示已截断。
    final file = File(widget.path);
    final totalBytes = await file.length();
    final truncated = totalBytes > kCodeViewerMaxBytes;
    final raf = await file.open();
    Uint8List bytes;
    try {
      bytes = await raf.read(truncated ? kCodeViewerMaxBytes : totalBytes);
    } finally {
      await raf.close();
    }
    final detected = detectTextEncoding(bytes);
    final encoding = encodingOverride ?? detected;
    String text;
    var fallback = false;
    try {
      text = decodeTextWithEncoding(bytes, encoding);
    } on Object {
      // 指定编码与内容不匹配（例如把 GBK 当 UTF-8 打开）时容错预览，
      // 避免整页直接报错；用户可在文件信息面板切回自动检测。
      fallback = true;
      try {
        text = utf8.decode(bytes, allowMalformed: true);
      } on Object {
        text = String.fromCharCodes(bytes);
      }
    }
    if (generation != _loadGeneration) return text;
    _totalBytes = totalBytes;
    _truncated = truncated;
    _detectedEncoding = detected;
    _encoding = encoding;
    _decodeFallback = fallback;
    _lineEnding = detectLineEnding(text);
    _lfsPointer = parseLfsPointer(text);
    _sourceText = text;
    _symbols = extractCodeOutline(
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      _language,
    );
    // 大纲按钮是否可用取决于符号是否解析出来：AppBar 不随 FutureBuilder
    // 一起重建，这里主动刷新一次
    if (mounted) setState(() {});
    return text;
  }

  Future<void> _explainCode({int? start, int? end}) async {
    final source = _sourceText;
    if (source == null || source.trim().isEmpty) return;
    final access = await prepareAiAccess(context);
    if (access == null || !mounted) return;
    final prompt = buildAiCodePrompt(
      fileName: widget.fileName,
      language: _language,
      source: source,
      startLine: start,
      endLine: end,
    );
    final lineCount = source
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .length;
    final preview = start == null || end == null
        ? context.s(
            'ai.codePreviewFile',
            args: {'file': widget.fileName, 'count': lineCount},
          )
        : context.s(
            'ai.codePreviewSelection',
            args: {'file': widget.fileName, 'start': start + 1, 'end': end + 1},
          );
    await showAiResultSheet(
      context,
      task: AiTask.explain,
      preview: preview,
      config: access.config,
      apiKey: access.apiKey,
      messages: prompt.messages,
    );
  }

  Future<void> _shareFile() async {
    final strings = context.strings;
    try {
      await FileShare.shareFile(path: widget.path, fileName: widget.fileName);
    } on Object catch (e) {
      AppLog.instance.warn('share', 'sharing code file failed', details: '$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(fileShareErrorMessage(e, strings))),
      );
    }
  }

  Future<void> _showFileInfo() async {
    final choice = await showModalBottomSheet<_EncodingChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => _buildFileInfoSheet(sheetContext),
    );
    if (choice == null || !mounted) return;
    if (choice.encoding == _encodingOverride) return;
    setState(() {
      _encodingOverride = choice.encoding;
      _content = _load();
    });
  }

  Widget _buildFileInfoSheet(BuildContext context) {
    final theme = Theme.of(context);
    final activeEncoding = _encoding;
    final options = <TextFileEncoding>[
      TextFileEncoding.utf8,
      TextFileEncoding.utf8Bom,
      TextFileEncoding.gbk,
      TextFileEncoding.utf16le,
      TextFileEncoding.utf16be,
    ];
    Widget infoRow(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
    Widget encodingOption(
      String keyName,
      String label,
      bool selected,
      TextFileEncoding? value,
    ) {
      return ListTile(
        key: ValueKey('reopen-encoding-$keyName'),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          size: 20,
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
        title: Text(label),
        onTap: () => Navigator.pop(context, _EncodingChoice(value)),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.s('code.fileInfoTitle'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            infoRow(context.s('code.fileSize'), formatBytes(_totalBytes)),
            infoRow(
              context.s('code.fileEncoding'),
              encodingDisplayName(context, activeEncoding),
            ),
            infoRow(
              context.s('code.lineEnding'),
              lineEndingDisplayName(context, _lineEnding),
            ),
            if (_decodeFallback) ...[
              const SizedBox(height: 6),
              Text(
                context.s('code.decodeFallback'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const Divider(height: 24),
            Text(
              context.s('code.reopenHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            encodingOption(
              'auto',
              context.s(
                'code.encodingAuto',
                args: {
                  'encoding': encodingDisplayName(context, _detectedEncoding),
                },
              ),
              _encodingOverride == null,
              null,
            ),
            for (final encoding in options)
              encodingOption(
                encoding.name,
                encodingDisplayName(context, encoding),
                _encodingOverride == encoding,
                encoding,
              ),
          ],
        ),
      ),
    );
  }

  /// 根据扩展名推断语言（映射到 highlight.js 的语言名）。
  static const _extLanguage = {
    '.dart': 'dart',
    '.py': 'python',
    '.js': 'javascript',
    '.mjs': 'javascript',
    '.ts': 'typescript',
    '.tsx': 'typescript',
    '.jsx': 'javascript',
    '.java': 'java',
    '.kt': 'kotlin',
    '.kts': 'kotlin',
    '.go': 'go',
    '.rs': 'rust',
    '.c': 'c',
    '.h': 'c',
    '.cpp': 'cpp',
    '.cc': 'cpp',
    '.hpp': 'cpp',
    '.cs': 'csharp',
    '.rb': 'ruby',
    '.php': 'php',
    '.swift': 'swift',
    '.m': 'objectivec',
    '.sh': 'bash',
    '.bash': 'bash',
    '.zsh': 'bash',
    '.json': 'json',
    '.yaml': 'yaml',
    '.yml': 'yaml',
    '.toml': 'ini',
    '.ini': 'ini',
    '.properties': 'ini',
    '.env': 'ini',
    '.gradle': 'groovy',
    '.cmake': 'cmake',
    '.diff': 'diff',
    '.patch': 'diff',
    '.csv': 'plaintext',
    '.tsv': 'plaintext',
    '.log': 'plaintext',
    '.xml': 'xml',
    '.html': 'xml',
    '.css': 'css',
    '.scss': 'scss',
    '.vue': 'vue',
    '.sql': 'sql',
    '.r': 'r',
    '.lua': 'lua',
    '.pl': 'perl',
    '.txt': 'plaintext',
  };

  String get _language {
    final dot = widget.fileName.lastIndexOf('.');
    if (dot == -1) return 'plaintext';
    final ext = widget.fileName.substring(dot).toLowerCase();
    return _extLanguage[ext] ?? 'plaintext';
  }

  /// 面包屑段（规范 2.1）：取路径末段们，仓库段松绿加粗、当前文件墨色等宽。
  List<String> get _breadcrumbSegments {
    final parts = widget.path
        .replaceAll('\\', '/')
        .split('/')
        .where((p) => p.isNotEmpty)
        .toList();
    // 去掉盘符/协议头，最多留 4 段（过深路径折叠成 …）
    final out = parts.where((p) => !p.endsWith(':') && p != '..').toList();
    if (out.length > 4) {
      return ['…', ...out.sublist(out.length - 3)];
    }
    return out;
  }

  /// 面包屑行：仓库段松绿加粗，分隔 `/` 浅灰，当前文件墨色等宽。
  Widget _buildBreadcrumb(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    final segments = _breadcrumbSegments;
    final pine = dark ? const Color(0xFF7BC7A5) : const Color(0xFF1F6F54);
    final slashColor = dark ? const Color(0xFF4A4840) : const Color(0xFFC9C6BA);
    return Container(
      width: double.infinity,
      color: theme.scaffoldBackgroundColor,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '/',
                    style: TextStyle(fontSize: 12.5, color: slashColor),
                  ),
                ),
              Text(
                segments[i],
                style: i == segments.length - 1
                    ? currentCodeFontStyle().copyWith(
                        fontSize: 12.5,
                        color: dark ? const Color(0xFFE8E6DC) : null,
                      )
                    : TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pine,
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chromeVisible = _chrome.visible;
    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _controller.toggleFind,
        const SingleActivator(LogicalKeyboardKey.keyG, control: true): () =>
            _controller.showGoToLine(context),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_controller.findOpen) {
            _controller.closeFind();
          } else if (_chrome.hidden) {
            _chrome.exitFullscreen();
          }
        },
        const SingleActivator(LogicalKeyboardKey.pageDown): () {
          if (!isTextInputFocused) _controller.scrollByPage(1);
        },
        const SingleActivator(LogicalKeyboardKey.pageUp): () {
          if (!isTextInputFocused) _controller.scrollByPage(-1);
        },
        const SingleActivator(LogicalKeyboardKey.home): () {
          if (!isTextInputFocused) _controller.scrollToTop();
        },
        const SingleActivator(LogicalKeyboardKey.end): () {
          if (!isTextInputFocused) _controller.scrollToBottom();
        },
      },
      child: PopScope(
        canPop: !_chrome.hidden,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _chrome.hidden) _chrome.exitFullscreen();
        },
        child: Scaffold(
          backgroundColor: ReadingPaper.resolve(
            context,
            AppPrefs.instance,
          ).background,
          appBar: !chromeVisible
              ? null
              : AppBar(
                  backgroundColor: ReadingPaper.resolve(
                    context,
                    AppPrefs.instance,
                  ).appBar,
                  foregroundColor: ReadingPaper.resolve(
                    context,
                    AppPrefs.instance,
                  ).onAppBar,
                  title: Text(widget.fileName, overflow: TextOverflow.ellipsis),
                  actions: [
                    IconButton(
                      tooltip: context.s('ai.explainCode'),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      onPressed: (_sourceText ?? '').trim().isEmpty
                          ? null
                          : () => _explainCode(),
                    ),
                    // 平板横屏大纲侧栏常驻（规范 2.3），大纲钮只在窄屏出现
                    if (MediaQuery.sizeOf(context).width < 1000)
                      IconButton(
                        tooltip: context.s('code.outline'),
                        icon: const Icon(Icons.toc_outlined),
                        onPressed: _symbols.isEmpty
                            ? null
                            : () => _controller.showOutline(context),
                      ),
                    IconButton(
                      tooltip: context.s('code.goToLine'),
                      icon: const Icon(Icons.numbers),
                      onPressed: () => _controller.showGoToLine(context),
                    ),
                    IconButton(
                      tooltip: context.s(
                        _controller.findOpen ? 'code.closeFind' : 'code.find',
                      ),
                      icon: Icon(
                        _controller.findOpen ? Icons.search_off : Icons.search,
                      ),
                      onPressed: _controller.toggleFind,
                    ),
                    IconButton(
                      tooltip: context.s(
                        _controller.wrap
                            ? 'code.disableWrap'
                            : 'code.enableWrap',
                      ),
                      icon: Icon(
                        Icons.wrap_text,
                        color: _controller.wrap
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: _controller.toggleWrap,
                    ),
                    IconButton(
                      tooltip: context.s('share.file'),
                      icon: const Icon(Icons.ios_share),
                      onPressed: _shareFile,
                    ),
                  ],
                ),
          body: Stack(
            children: [
              Positioned.fill(
                child: FutureBuilder<String>(
                  future: _content,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          context.s(
                            'code.readFailed',
                            args: {'error': snapshot.error},
                          ),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final code = CodeView(
                      content: snapshot.data!,
                      language: _language,
                      outline: _symbols,
                      controller: _controller,
                      sizeLabel: _truncated
                          ? context.s('code.first5Mb')
                          : formatBytes(_totalBytes),
                      encodingLabel: encodingDisplayName(context, _encoding),
                      lineEndingLabel: lineEndingDisplayName(
                        context,
                        _lineEnding,
                      ),
                      onShowFileInfo: _showFileInfo,
                      onContentTap: _chrome.toggle,
                      onScrollDirection: _chrome.handleScrollDirection,
                      onExplainSelection: _sourceText == null
                          ? null
                          : (start, end) =>
                                _explainCode(start: start, end: end),
                    );
                    final page = Column(
                      children: [
                        if (chromeVisible) _buildBreadcrumb(theme),
                        Expanded(child: code),
                      ],
                    );
                    final lfs = _lfsPointer;
                    if (!_truncated && lfs == null) return page;
                    return Column(
                      children: [
                        if (lfs != null)
                          Container(
                            key: const ValueKey('lfs-pointer-banner'),
                            width: double.infinity,
                            color: theme.colorScheme.secondaryContainer,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              lfs.size != null
                                  ? context.s(
                                      'code.lfsBannerWithSize',
                                      args: {'size': lfs.size},
                                    )
                                  : context.s('code.lfsBanner'),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        if (_truncated)
                          Container(
                            width: double.infinity,
                            color: theme.colorScheme.secondaryContainer,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              context.s(
                                'code.truncatedBanner',
                                args: {'size': formatBytes(_totalBytes)},
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        Expanded(child: page),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
