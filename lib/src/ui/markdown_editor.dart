import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:highlight/highlight.dart' show Node, highlight;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

import '../i18n/app_strings.dart';
import '../local/local_folder_service.dart';
import '../notes/math_render.dart';
import '../theme/app_prefs.dart';
import '../theme/reading_paper.dart';
import '../utils/text_encoding.dart';
import 'code_font.dart';
import 'copy_button.dart';
import 'desktop_shortcuts.dart';

/// 本地 Markdown 编辑器：
/// 源码编辑 + 预览切换，手动保存写回镜像文件与原文件夹（Android 经 SAF、
/// 桌面直写真实路径）；未保存离开弹提醒。编辑仅针对本地文件夹（镜像），
/// 仓库内文件不提供编辑入口。
class MarkdownEditorPage extends StatefulWidget {
  const MarkdownEditorPage({
    required this.filePath,
    required this.mirrorRoot,
    required this.displayTitle,
    required this.relativePath,
    super.key,
  });

  /// 镜像文件绝对路径（dart:io 始终可写，保存的第一落点）。
  final String filePath;

  /// 镜像根目录（matchMirror 用它识别本地文件夹记录）。
  final String mirrorRoot;
  final String displayTitle;

  /// 相对镜像根的路径（`sub/a.md`）：写回原文件夹时用于定位 SAF 文档
  /// 或桌面真实路径下的同名文件。
  final String relativePath;

  @override
  State<MarkdownEditorPage> createState() => _MarkdownEditorPageState();
}

class _MarkdownEditorPageState extends State<MarkdownEditorPage> {
  late final MarkdownEditingController _controller;
  late String _savedText;
  late final AppLifecycleListener _lifecycle;

  /// 原文件编码；保存时按同一编码写回，避免悄悄改编码。
  late final TextFileEncoding _encoding;
  bool _preview = false;
  bool _saving = false;

  // 查找替换状态（源码编辑模式）
  final FocusNode _editorFocus = FocusNode();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _replaceFocus = FocusNode();
  final TextEditingController _findController = TextEditingController();
  final TextEditingController _replaceController = TextEditingController();
  bool _findOpen = false;
  bool _caseSensitive = false;
  String _findQuery = '';
  List<TextRange> _matches = const [];
  int _matchIndex = -1;

  bool get _dirty => _controller.text != _savedText;

  @override
  void initState() {
    super.initState();
    final bytes = File(widget.filePath).readAsBytesSync();
    _encoding = detectTextEncoding(bytes);
    _savedText = decodeTextBytes(bytes);
    _controller = MarkdownEditingController(text: _savedText);
    // 桌面端点窗口关闭按钮不会走 Navigator.pop，必须在这里拦一次，
    // 否则未保存的修改会随窗口消失（移动端仍由 PopScope 负责）。
    _lifecycle = AppLifecycleListener(onExitRequested: _handleExitRequested);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _editorFocus.dispose();
    _findFocus.dispose();
    _replaceFocus.dispose();
    super.dispose();
  }

  // ---- 查找替换 ---------------------------------------------------------

  void _openFind({bool focusReplace = false}) {
    if (_preview) setState(() => _preview = false);
    if (!_findOpen) {
      // 有选中文本且不是多行时，把它作为初始查找词（常见编辑器行为）。
      if (_findQuery.isEmpty) {
        final sel = _controller.selection;
        if (sel.isValid && !sel.isCollapsed) {
          final selected = sel.textInside(_controller.text);
          if (selected.isNotEmpty && !selected.contains('\n')) {
            _findController.text = selected;
            _findQuery = selected;
          }
        }
      }
      setState(() => _findOpen = true);
      _recomputeMatches(selectMatch: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (focusReplace ? _replaceFocus : _findFocus).requestFocus();
    });
  }

  void _closeFind() {
    if (!_findOpen) return;
    setState(() {
      _findOpen = false;
      _findQuery = '';
      _matches = const [];
      _matchIndex = -1;
    });
    _findController.clear();
    _replaceController.clear();
    _controller.setFindHighlights(const [], -1);
    _editorFocus.requestFocus();
  }

  void _onFindChanged(String query) {
    _findQuery = query;
    _recomputeMatches(selectMatch: true, anchor: _currentMatchStart());
  }

  void _onCaseSensitiveChanged() {
    setState(() => _caseSensitive = !_caseSensitive);
    _recomputeMatches(selectMatch: true, anchor: _currentMatchStart());
  }

  int? _currentMatchStart() {
    if (_matchIndex >= 0 && _matchIndex < _matches.length) {
      return _matches[_matchIndex].start;
    }
    final sel = _controller.selection;
    return sel.isValid ? sel.baseOffset : null;
  }

  /// 按当前查找词重算匹配；[anchor] 为空时从源码选区/光标位置向后找，
  /// 找不到则回绕到第一处。[selectMatch] 会把当前命中设为源码选区。
  void _recomputeMatches({
    int? anchor,
    bool selectMatch = false,
    bool focusEditor = false,
  }) {
    final matches = findEditorMatches(
      _controller.text,
      _findQuery,
      caseSensitive: _caseSensitive,
    );
    var index = -1;
    if (matches.isNotEmpty) {
      final base =
          anchor ??
          (_controller.selection.isValid
              ? _controller.selection.baseOffset
              : 0);
      index = matches.indexWhere((m) => m.start >= base);
      if (index < 0) index = 0;
      if (selectMatch) {
        final match = matches[index];
        _controller.selection = TextSelection(
          baseOffset: match.start,
          extentOffset: match.end,
        );
      }
    }
    setState(() {
      _matches = matches;
      _matchIndex = index;
    });
    _controller.setFindHighlights(matches, index);
    if (focusEditor) _editorFocus.requestFocus();
  }

  void _gotoMatch(int index, {bool focusEditor = true}) {
    if (index < 0 || index >= _matches.length) return;
    final match = _matches[index];
    _controller.selection = TextSelection(
      baseOffset: match.start,
      extentOffset: match.end,
    );
    _controller.setFindHighlights(_matches, index);
    setState(() => _matchIndex = index);
    if (focusEditor) _editorFocus.requestFocus();
  }

  void _findNext() {
    if (_matches.isEmpty) return;
    final next = _matchIndex < 0 ? 0 : (_matchIndex + 1) % _matches.length;
    _gotoMatch(next);
  }

  void _findPrev() {
    if (_matches.isEmpty) return;
    final prev = _matchIndex < 0
        ? _matches.length - 1
        : (_matchIndex - 1 + _matches.length) % _matches.length;
    _gotoMatch(prev);
  }

  void _replaceCurrent() {
    if (_matches.isEmpty) return;
    var index = _matchIndex;
    if (index < 0 || index >= _matches.length) index = 0;
    final match = _matches[index];
    final text = _controller.text;
    if (match.end > text.length) return;
    final replacement = _replaceController.text;
    final newText = text.replaceRange(match.start, match.end, replacement);
    final caret = match.start + replacement.length;
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: caret),
    );
    _recomputeMatches(anchor: caret, selectMatch: true);
  }

  void _replaceAll() {
    if (_findQuery.isEmpty) return;
    final matches = findEditorMatches(
      _controller.text,
      _findQuery,
      caseSensitive: _caseSensitive,
    );
    if (matches.isEmpty) return;
    final replacement = _replaceController.text;
    final regex = RegExp(
      RegExp.escape(_findQuery),
      caseSensitive: _caseSensitive,
    );
    final oldText = _controller.text;
    final caret = _controller.selection.isValid
        ? _controller.selection.baseOffset.clamp(0, oldText.length)
        : 0;
    final newText = oldText.replaceAllMapped(regex, (_) => replacement);
    // 保持光标大致位置（长度变化后夹到新文本长度）。
    final newCaret = caret.clamp(0, newText.length);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCaret),
    );
    _recomputeMatches(anchor: newCaret, selectMatch: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.s('code.replacedCount', args: {'count': matches.length}),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _onSourceChanged() {
    if (_findOpen && _findQuery.isNotEmpty) {
      _recomputeMatches(anchor: _currentMatchStart());
    } else {
      setState(() {});
    }
  }

  Future<AppExitResponse> _handleExitRequested() async {
    if (!_dirty) return AppExitResponse.exit;
    if (_saving) return AppExitResponse.cancel;
    final action = await _askDiscard();
    switch (action) {
      case 'save':
        return await _save() ? AppExitResponse.exit : AppExitResponse.cancel;
      case 'discard':
        return AppExitResponse.exit;
      default:
        return AppExitResponse.cancel;
    }
  }

  /// 保存：写镜像（dart:io 恒可写）→ 写回原文件夹（Android SAF / 桌面
  /// 真实路径）。原文件夹写回失败不阻断（镜像已保存，提示用户）。
  Future<bool> _save() async {
    if (_saving) return false;
    setState(() => _saving = true);
    final text = _controller.text;
    final encoded = encodeTextBytes(text, encoding: _encoding);
    var mirrorOk = false;
    var sourceOk = false;
    String? sourceError;
    try {
      await File(widget.filePath).writeAsBytes(encoded, flush: true);
      mirrorOk = true;
      sourceOk = await _writeBackSource(encoded);
    } on Object catch (e) {
      sourceError = e.toString();
    }
    // 源侧没写成功时记录待写回：下次打开文件夹会增量同步，若无此记录
    // 源侧的旧内容会把镜像里的修改覆盖掉（改不可见地丢失）
    if (mirrorOk) {
      if (sourceOk) {
        LocalFolderService.clearPending(widget.mirrorRoot, widget.relativePath);
      } else {
        LocalFolderService.markPending(widget.mirrorRoot, widget.relativePath);
      }
    }
    if (!mounted) return false;
    setState(() {
      _saving = false;
      if (sourceOk) _savedText = text;
    });
    if (sourceOk) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s('code.saved'))));
      return true;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sourceError == null
              ? context.s('code.mirrorSavedSourceFailed')
              : context.s('code.writeBackFailed', args: {'error': sourceError}),
        ),
      ),
    );
    return false;
  }

  /// 写回用户授权的原文件夹（SAF / 桌面真实路径共用服务层实现）。
  Future<bool> _writeBackSource(List<int> bytes) async {
    final folder = await LocalFolderService.matchMirror(widget.mirrorRoot);
    if (folder == null) return false;
    return LocalFolderService.writeBack(folder, widget.relativePath, bytes);
  }

  Future<String?> _askDiscard() {
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.s('code.unsavedTitle')),
        content: Text(context.s('code.unsavedBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'stay'),
            child: Text(context.s('code.keepEditing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(context.s('code.discard')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(context.s('code.saveAndLeave')),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDiscard() async {
    final act = await _askDiscard();
    if (!mounted) return;
    switch (act) {
      case 'save':
        if (await _save()) if (mounted) Navigator.pop(context, true);
      case 'discard':
        Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DesktopShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (!_saving) _save();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _openFind();
        },
        const SingleActivator(LogicalKeyboardKey.keyH, control: true): () {
          _openFind(focusReplace: true);
        },
      },
      child: PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _dirty) _confirmDiscard();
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
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    widget.displayTitle,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (_dirty)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.fiber_manual_record,
                      size: 10,
                      color: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: context.s('code.findReplace'),
                icon: Icon(_findOpen ? Icons.search_off : Icons.search),
                isSelected: _findOpen,
                onPressed: _findOpen ? _closeFind : _openFind,
              ),
              IconButton(
                tooltip: context.s(_preview ? 'code.edit' : 'code.preview'),
                icon: Icon(
                  _preview ? Icons.edit_outlined : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _preview = !_preview),
              ),
              IconButton(
                tooltip: context.s('code.save'),
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.save_outlined,
                        color: _dirty ? theme.colorScheme.primary : null,
                      ),
                onPressed: _saving ? null : () => _save(),
              ),
            ],
          ),
          body: _preview
              ? _buildPreview(theme)
              : Column(
                  children: [
                    if (_findOpen) _buildFindBar(theme),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                            child: TextField(
                              key: const ValueKey('editor-source-field'),
                              controller: _controller,
                              focusNode: _editorFocus,
                              maxLines: null,
                              expands: true,
                              textAlignVertical: TextAlignVertical.top,
                              keyboardType: TextInputType.multiline,
                              // 未保存状态驱动保存按钮颜色、「未保存」圆点与 PopScope.canPop；
                              // 在桌面端关闭编辑器离开时会弹提醒（canPop 不是绝对值）。
                              onChanged: (_) => _onSourceChanged(),
                              style: currentCodeFontStyle().copyWith(
                                fontSize: 14,
                                height: AppPrefs.instance?.lineHeight ?? 1.75,
                              ),
                              decoration: const InputDecoration.collapsed(
                                hintText: '',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// 查找替换条：查找词 + 命中计数 + 大小写/上一处/下一处/关闭，
  /// 第二行为替换词与「替换 / 全部替换」。
  Widget _buildFindBar(ThemeData theme) {
    final hasQuery = _findQuery.isNotEmpty;
    final hasMatches = _matches.isNotEmpty;
    final strings = context.strings;
    final countLabel = !hasQuery
        ? ''
        : hasMatches
        ? '${_matchIndex + 1}/${_matches.length}'
        : strings('code.noMatches');
    final compact = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      fixedSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('editor-find-field'),
                    controller: _findController,
                    focusNode: _findFocus,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: strings('code.find'),
                    ),
                    onChanged: _onFindChanged,
                    onSubmitted: (_) => _findNext(),
                  ),
                ),
                if (hasQuery)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      countLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: hasMatches
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.error,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: strings('code.caseSensitive'),
                  style: compact,
                  icon: Text(
                    'Aa',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _caseSensitive
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onPressed: _onCaseSensitiveChanged,
                ),
                IconButton(
                  tooltip: strings('code.previousMatch'),
                  style: compact,
                  icon: const Icon(Icons.keyboard_arrow_up, size: 22),
                  onPressed: hasMatches ? _findPrev : null,
                ),
                IconButton(
                  tooltip: strings('code.nextMatch'),
                  style: compact,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 22),
                  onPressed: hasMatches ? _findNext : null,
                ),
                IconButton(
                  tooltip: strings('code.closeFind'),
                  style: compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _closeFind,
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('editor-replace-field'),
                    controller: _replaceController,
                    focusNode: _replaceFocus,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: strings('code.replaceHint'),
                    ),
                    onSubmitted: (_) => _replaceCurrent(),
                  ),
                ),
                TextButton(
                  onPressed: hasMatches ? _replaceCurrent : null,
                  child: Text(strings('code.replace')),
                ),
                TextButton(
                  onPressed: hasMatches ? _replaceAll : null,
                  child: Text(strings('code.replaceAll')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 预览：复用阅读页做法——MarkdownGenerator.buildWidgets 直接产出
  /// Widget 列表自行排版（数学公式/mermaid/代码高亮跟随主题）。不能用
  /// MarkdownWidget：其内部自带 ListView 滚动容器，外层再套滚动视图
  /// 纵向无界直接崩溃黑屏。预览是保存前快速校验，不追求与阅读页同保真
  /// （告警块按普通引用、details 标签剥离）。
  Widget _buildPreview(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final data = protectTableMathPipes(_stripDetails(_controller.text));
    final fontSize = 16.0;
    final generator = MarkdownGenerator(
      inlineSyntaxList: [MathInlineSyntax(), MathBlockSyntax()],
      generators: [
        SpanNodeGeneratorWithTag(
          tag: 'math',
          generator: (element, config, visitor) =>
              MathNode(element.textContent),
        ),
        SpanNodeGeneratorWithTag(
          tag: 'mathblock',
          generator: (element, config, visitor) =>
              MathNode(element.textContent, display: true),
        ),
      ],
    );
    final config = MarkdownConfig(
      configs: [
        H1Config(style: theme.textTheme.headlineSmall!),
        H2Config(style: theme.textTheme.titleLarge!),
        H3Config(style: theme.textTheme.titleMedium!),
        PConfig(
          textStyle: theme.textTheme.bodyLarge!.copyWith(
            fontSize: fontSize,
            height: AppPrefs.instance?.lineHeight ?? 1.75,
          ),
        ),
        CodeConfig(
          style: currentCodeFontStyle().copyWith(
            backgroundColor: isDark
                ? theme.colorScheme.surfaceContainerHighest.withAlpha(204)
                : const Color(0xCCeff1f3),
            color: theme.colorScheme.onSurface,
          ),
        ),
        PreConfig(
          padding: EdgeInsets.zero,
          decoration: const BoxDecoration(),
          builder: (code, language) => _previewCodeBlock(
            code.trimRight(),
            language,
            isDark ? atomOneDarkTheme : githubTheme,
            theme,
          ),
        ),
        BlockquoteConfig(
          sideColor: theme.colorScheme.primary.withAlpha(160),
          textColor: theme.colorScheme.onSurfaceVariant,
        ),
        LinkConfig(
          style: theme.textTheme.bodyLarge!.copyWith(
            fontSize: fontSize,
            color: isDark
                ? theme.colorScheme.tertiary
                : const Color(0xff0969da),
            decoration: TextDecoration.underline,
          ),
        ),
        TableConfig(
          headerRowDecoration: BoxDecoration(
            color: theme.colorScheme.primary.withAlpha(25),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
          border: TableBorder.all(color: theme.colorScheme.outlineVariant),
        ),
        CheckBoxConfig(
          builder: (checked) => Icon(
            checked ? Icons.check_box : Icons.check_box_outline_blank,
            size: 20,
            color: theme.colorScheme.primary,
          ),
        ),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      // 大屏行宽限制与阅读页一致（860dp 居中），窄屏不起作用
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: generator.buildWidgets(data, config: config),
          ),
        ),
      ),
    );
  }

  /// 预览代码块：mermaid 围栏走原生图表（失败回退源码），其余直接高亮。
  /// 与阅读页一致：左上语言标签、右上复制按钮，按钮不随代码横滚移动。
  Widget _previewCodeBlock(
    String code,
    String language,
    Map<String, TextStyle> highlightTheme,
    ThemeData theme,
  ) {
    final isMermaid = language.toLowerCase() == 'mermaid';
    final label = isMermaid
        ? 'mermaid'
        : (language.isEmpty ? 'text' : language);
    final codeStyle = currentCodeFontStyle().copyWith(
      fontSize: 13,
      height: 1.5,
    );
    final Widget body;
    if (isMermaid) {
      body = Padding(
        padding: const EdgeInsets.only(top: 26, left: 8, right: 8, bottom: 4),
        child: MermaidDiagram(
          source: code,
          theme: MaterialMermaidTheme.fromTheme(theme),
          errorBuilder: (context, error) => HighlightView(
            code,
            language: 'mermaid',
            theme: highlightTheme,
            textStyle: codeStyle,
          ),
        ),
      );
    } else {
      body = ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: HighlightView(
            code,
            language: language.isEmpty ? 'text' : language,
            theme: highlightTheme,
            padding: const EdgeInsets.only(
              top: 28,
              left: 12,
              right: 12,
              bottom: 10,
            ),
            textStyle: codeStyle,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stack(
        children: [
          body,
          Positioned(
            top: 4,
            left: 12,
            child: Text(
              label,
              style: currentCodeFontStyle().copyWith(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Positioned(top: 0, right: 0, child: CopyButton(code: code)),
        ],
      ),
    );
  }
}

/// 查找编辑器里的全部非重叠命中（空查找词返回空）。
List<TextRange> findEditorMatches(
  String text,
  String query, {
  bool caseSensitive = false,
}) {
  if (query.isEmpty) return const [];
  final regex = RegExp(RegExp.escape(query), caseSensitive: caseSensitive);
  return [
    for (final match in regex.allMatches(text))
      TextRange(start: match.start, end: match.end),
  ];
}

class _HighlightRun {
  const _HighlightRun(this.text, this.style);

  final String text;
  final TextStyle? style;
}

/// 编辑器源码高亮控制器：用 highlight.js 的 Markdown 词法给 TextField
/// 产出按 token 着色的 [TextSpan]，并叠加查找命中的背景标记。
///
/// 性能/兼容回退：解析结果按（文本、明暗主题）缓存；超过
/// [maxHighlightLength] 或解析失败时退回纯文本；IME 组合输入期间也退回
/// 纯文本（带下划线），避免候选变换时高亮闪烁或破坏输入法。
class MarkdownEditingController extends TextEditingController {
  MarkdownEditingController({super.text});

  /// 超过该字符数不再做词法高亮（保持输入流畅）。
  static const int maxHighlightLength = 100 * 1024;

  List<TextRange> _findRanges = const [];
  int _currentMatchIndex = -1;
  String? _cachedText;
  bool? _cachedDark;
  List<_HighlightRun>? _cachedRuns;

  /// 由编辑器状态在查找词/命中变化时更新高亮范围。
  void setFindHighlights(List<TextRange> ranges, int currentIndex) {
    _findRanges = ranges;
    _currentMatchIndex = currentIndex;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty) return TextSpan(style: style, text: text);
    final composing = value.composing;
    if (withComposing &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.end <= text.length) {
      return _buildComposingSpan(text, composing, style);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final root = (dark ? atomOneDarkTheme : githubTheme)['root'];
    final baseStyle = style == null
        ? (root == null ? null : TextStyle(color: root.color))
        : (root == null ? style : style.merge(TextStyle(color: root.color)));
    final runs = _runsFor(text, dark);
    return TextSpan(
      style: baseStyle,
      children: _spansWithFindHighlights(runs, dark),
    );
  }

  TextSpan _buildComposingSpan(
    String text,
    TextRange composing,
    TextStyle? style,
  ) {
    const underline = TextStyle(decoration: TextDecoration.underline);
    final composingStyle = style == null ? underline : style.merge(underline);
    final before = text.substring(0, composing.start);
    final middle = text.substring(composing.start, composing.end);
    final after = text.substring(composing.end);
    return TextSpan(
      style: style,
      children: [
        if (before.isNotEmpty) TextSpan(text: before),
        TextSpan(text: middle, style: composingStyle),
        if (after.isNotEmpty) TextSpan(text: after),
      ],
    );
  }

  List<_HighlightRun> _runsFor(String text, bool dark) {
    if (_cachedText == text && _cachedDark == dark && _cachedRuns != null) {
      return _cachedRuns!;
    }
    List<_HighlightRun> runs;
    if (text.length > maxHighlightLength) {
      runs = [_HighlightRun(text, null)];
    } else {
      try {
        final theme = dark ? atomOneDarkTheme : githubTheme;
        final nodes = highlight.parse(text, language: 'markdown').nodes;
        final out = <_HighlightRun>[];
        void walk(Node node, TextStyle? inherited) {
          final cls = node.className;
          final token = cls == null ? null : theme[cls];
          final style = token == null
              ? inherited
              : (inherited == null ? token : inherited.merge(token));
          final nodeValue = node.value;
          if (nodeValue != null) {
            if (nodeValue.isNotEmpty) out.add(_HighlightRun(nodeValue, style));
          } else if (node.children != null) {
            for (final child in node.children!) {
              walk(child, style);
            }
          }
        }

        if (nodes != null) {
          for (final node in nodes) {
            walk(node, null);
          }
        }
        // 词法节点必须完整覆盖原文；否则宁可不上色也不让文本错位。
        final length = out.fold<int>(0, (sum, run) => sum + run.text.length);
        runs = length == text.length ? out : [_HighlightRun(text, null)];
      } on Object {
        runs = [_HighlightRun(text, null)];
      }
    }
    _cachedText = text;
    _cachedDark = dark;
    _cachedRuns = runs;
    return runs;
  }

  List<TextSpan> _spansWithFindHighlights(List<_HighlightRun> runs, bool dark) {
    final ranges = _findRanges;
    if (ranges.isEmpty) {
      return [
        for (final run in runs) TextSpan(text: run.text, style: run.style),
      ];
    }
    final matchBg = TextStyle(
      backgroundColor: dark ? const Color(0x668A6D00) : const Color(0x66FFEB3B),
    );
    final currentBg = TextStyle(
      backgroundColor: dark ? const Color(0xAA8A6D00) : const Color(0xCCFFB300),
    );
    final spans = <TextSpan>[];
    var matchIndex = 0;
    var offset = 0;
    for (final run in runs) {
      final text = run.text;
      final runEnd = offset + text.length;
      var pos = offset;
      while (pos < runEnd) {
        while (matchIndex < ranges.length && ranges[matchIndex].end <= pos) {
          matchIndex++;
        }
        if (matchIndex >= ranges.length || ranges[matchIndex].start >= runEnd) {
          final segment = text.substring(pos - offset);
          if (segment.isNotEmpty) {
            spans.add(TextSpan(text: segment, style: run.style));
          }
          break;
        }
        final range = ranges[matchIndex];
        if (pos < range.start) {
          final end = math.min(range.start, runEnd);
          final segment = text.substring(pos - offset, end - offset);
          if (segment.isNotEmpty) {
            spans.add(TextSpan(text: segment, style: run.style));
          }
          pos = end;
          continue;
        }
        final end = math.min(range.end, runEnd);
        final segment = text.substring(pos - offset, end - offset);
        if (segment.isNotEmpty) {
          final overlay = matchIndex == _currentMatchIndex
              ? currentBg
              : matchBg;
          final base = run.style;
          spans.add(
            TextSpan(
              text: segment,
              style: base == null ? overlay : base.merge(overlay),
            ),
          );
        }
        pos = end;
        if (pos >= range.end) matchIndex++;
      }
      offset = runEnd;
    }
    return spans;
  }
}

/// 预览数据预处理：剥离 `<details>`/`<summary>` 标签（markdown 包不解析
/// 原始 HTML 块，直接渲染会露出标签文本；summary 转为粗体行）。
String _stripDetails(String src) => src
    .replaceAll(RegExp(r'<details[^>]*>', caseSensitive: false), '')
    .replaceAll(RegExp(r'</details>', caseSensitive: false), '')
    .replaceAll(RegExp(r'<summary[^>]*>', caseSensitive: false), '**')
    .replaceAll(RegExp(r'</summary>', caseSensitive: false), '**');
