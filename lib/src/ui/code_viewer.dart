import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/app_strings.dart';
import '../notes/code_outline.dart';
import '../notes/lfs_pointer.dart';
import '../theme/app_prefs.dart';
import '../theme/reading_paper.dart';
import '../utils/dir_size.dart' show formatBytes;
import '../utils/text_encoding.dart';
import 'code_font.dart';
import 'code_view.dart';
import 'desktop_shortcuts.dart';

/// 代码文件只读查看页：语法高亮 + 行号 + 大纲跳转 + 文内查找 + 自动换行。
///
/// 正文渲染与 Markdown 的 Raw 模式共用 [CodeView]，本页只负责读文件、
/// 推断语言并把工具条接到 AppBar。
class CodeViewerPage extends StatefulWidget {
  const CodeViewerPage({required this.path, required this.fileName, super.key});

  final String path;
  final String fileName;

  @override
  State<CodeViewerPage> createState() => _CodeViewerPageState();
}

class _CodeViewerPageState extends State<CodeViewerPage> {
  late Future<String> _content;
  List<CodeSymbol> _symbols = const [];
  final _controller = CodeViewController();

  /// 文件超过 5 MB 时只显示前 5 MB。
  bool _truncated = false;
  int _totalBytes = 0;

  /// 非空表示内容是 Git LFS 指针：保留原文展示，并在顶部提示实际内容未下载。
  LfsPointer? _lfsPointer;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    _content = _load();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<String> _load() async {
    // 大文件（日志、生成代码、压缩包误判等）整文件高亮会卡死 UI 甚至 OOM：
    // 只读前 5 MB，并在正文上方提示已截断。
    const maxBytes = 5 * 1024 * 1024;
    final file = File(widget.path);
    final totalBytes = await file.length();
    _totalBytes = totalBytes;
    _truncated = totalBytes > maxBytes;
    final raf = await file.open();
    Uint8List bytes;
    try {
      bytes = await raf.read(_truncated ? maxBytes : totalBytes);
    } finally {
      await raf.close();
    }
    final text = _decode(bytes);
    _lfsPointer = parseLfsPointer(text);
    _symbols = extractCodeOutline(
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      _language,
    );
    // 大纲按钮是否可用取决于符号是否解析出来：AppBar 不随 FutureBuilder
    // 一起重建，这里主动刷新一次
    if (mounted) setState(() {});
    return text;
  }

  /// 文本解码：UTF-8 优先、GBK 兜底；仍失败时按 UTF-8 容错解码，
  /// 避免二进制兜底文件直接抛异常（旧实现用 readAsString 会整页报错）。
  static String _decode(List<int> bytes) {
    try {
      return decodeTextBytes(bytes);
    } on Object {
      return utf8.decode(bytes, allowMalformed: true);
    }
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
    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _controller.toggleFind,
        const SingleActivator(LogicalKeyboardKey.keyG, control: true): () =>
            _controller.showGoToLine(context),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_controller.findOpen) _controller.closeFind();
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
      child: Scaffold(
        backgroundColor: ReadingPaper.resolve(
          context,
          AppPrefs.instance,
        ).background,
        appBar: AppBar(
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
                _controller.wrap ? 'code.disableWrap' : 'code.enableWrap',
              ),
              icon: Icon(
                Icons.wrap_text,
                color: _controller.wrap ? theme.colorScheme.primary : null,
              ),
              onPressed: _controller.toggleWrap,
            ),
          ],
        ),
        body: FutureBuilder<String>(
          future: _content,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Text(
                  context.s('code.readFailed', args: {'error': snapshot.error}),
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
            );
            final page = Column(
              children: [
                _buildBreadcrumb(theme),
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
    );
  }
}
