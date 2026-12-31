import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, FilteringTextInputFormatter;
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:share_plus/share_plus.dart';

import '../i18n/app_strings.dart';
import '../notes/code_outline.dart';
import '../search/text_search.dart';
import 'code_font.dart';
import 'copy_button.dart';
import 'h_scrollbar.dart';

/// 代码/源码正文的共用视图：语法高亮、行号、横向滚动/自动换行、文内查找、
/// 大纲跳转与按行选区复制。
///
/// 文件查看（[CodeViewerPage]）与 Markdown 的 Raw 模式共用这一份渲染逻辑，
/// 避免两套实现行为漂移。内容由调用方读入内存后传入，本组件不碰文件。
class CodeView extends StatefulWidget {
  const CodeView({
    required this.content,
    required this.language,
    this.outline,
    this.controller,
    this.showHeader = true,
    this.sizeLabel,
    this.encodingLabel,
    this.lineEndingLabel,
    this.onShowFileInfo,
    this.onContentTap,
    this.onScrollDirection,
    this.onExplainSelection,
    super.key,
  });

  final String content;

  /// highlight.js 的语言名（如 `dart` / `markdown` / `json`）。
  final String language;

  /// 大纲符号；为 null 时按 [language] 对内容做启发式解析。
  final List<CodeSymbol>? outline;

  /// 供宿主 AppBar 开关查找/换行、打开大纲与滚动到底/顶。
  final CodeViewController? controller;

  /// 顶部信息栏（语言、行数、复制）。
  final bool showHeader;

  /// 信息 chip 行的体积段（如 `8.2 KB`），由宿主按文件大小传入。
  final String? sizeLabel;

  /// 信息 chip 行的编码/换行符摘要（如 `UTF-8 · LF`）。
  final String? encodingLabel;
  final String? lineEndingLabel;

  /// 点击编码/换行符摘要时打开文件信息与重新打开编码面板。
  final VoidCallback? onShowFileInfo;

  /// 点击正文（非长按选区）时通知宿主切换沉浸式界面。
  final VoidCallback? onContentTap;

  /// 正文用户滚动方向：正数向下、负数向上，供宿主隐藏/恢复栏位。
  final ValueChanged<int>? onScrollDirection;

  /// Invoked from the line-selection bar to explain lines [start]..[end]
  /// (0-based inclusive). Null hides the AI action (for example Markdown Raw).
  final void Function(int start, int end)? onExplainSelection;

  @override
  State<CodeView> createState() => _CodeViewState();
}

/// [CodeView] 的外部控制接口：宿主页面把查找/换行/大纲按钮放在自己的
/// AppBar 里，两边共用同一份状态。
class CodeViewController extends ChangeNotifier {
  _CodeViewState? _state;

  bool get findOpen => _state?._findOpen ?? false;
  bool get wrap => _state?._wrap ?? false;

  void _notifyChanged() => notifyListeners();

  void toggleFind() => _state?._toggleFind();
  void closeFind() => _state?._closeFind();
  void toggleWrap() => _state?._toggleWrap();
  void showOutline(BuildContext context) => _state?._showOutline(context);
  void showGoToLine(BuildContext context) => _state?._showGoToLine(context);
  void scrollToTop() => _state?._scrollToTop();
  void scrollToBottom() => _state?._scrollToBottom();
  void scrollByPage(double direction) => _state?._scrollByPage(direction);
}

class _CodeViewState extends State<CodeView> {
  static const _fontSize = 13.0;
  static const _lineHeightFactor = 1.5;
  static const _topPadding = 16.0;

  /// 实际渲染行高（逻辑像素），由 [_measureLineHeight] 在 build 时更新。
  ///
  /// 不能直接用 `fontSize * height`（13 × 1.5 = 19.5）：引擎会按字体度量
  /// 与整数像素取整，JetBrains Mono 在 13px / 1.5 下实际是 20.0。每行差
  /// 0.5px，选中几十行后高亮就会肉眼可见地偏移。
  double _lineHeight = _fontSize * _lineHeightFactor;

  late String _text;
  late List<String> _lines;
  late List<CodeSymbol> _outline;

  final _verticalController = ScrollController();
  final _currentLine = ValueNotifier<int>(1);

  /// 沉浸式栏位：累计滚动量达到阈值后通知宿主，并忽略程序化跳转。
  static const double _chromeScrollThreshold = 6;
  double _lastScrollOffset = 0;
  double _chromeScrollDelta = 0;
  int _programmaticScrolls = 0;

  /// 自动换行：开启后长行折行显示，行号列隐藏（折行后行号对不齐）。
  bool _wrap = false;

  // ---- 文内查找 ----
  bool _findOpen = false;
  final _findController = TextEditingController();
  String _findQuery = '';
  List<TextMatch> _matches = const [];
  int _findIndex = -1;
  bool _findCaseSensitive = false;
  bool _findWholeWord = false;
  bool _findRegex = false;
  bool _findInvalidRegex = false;

  // ---- 行选区复制：长按锚点行，点选扩展区间 ----
  int? _selAnchor;
  int? _selFocus;

  @override
  void initState() {
    super.initState();
    _text = _normalize(widget.content);
    _lines = _text.split('\n');
    _outline = widget.outline ?? extractCodeOutline(_text, widget.language);
    _verticalController.addListener(_onScroll);
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(covariant CodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._state == this) {
        oldWidget.controller!._state = null;
      }
      widget.controller?._state = this;
    }
    if (oldWidget.content != widget.content ||
        oldWidget.language != widget.language) {
      _text = _normalize(widget.content);
      _lines = _text.split('\n');
      _outline = widget.outline ?? extractCodeOutline(_text, widget.language);
      _selAnchor = null;
      _selFocus = null;
      _findOpen = false;
      _findQuery = '';
      _matches = const [];
      _findIndex = -1;
      _findInvalidRegex = false;
      _findController.clear();
      _currentLine.value = 1;
      _lastScrollOffset = 0;
      _chromeScrollDelta = 0;
      if (_verticalController.hasClients) _verticalController.jumpTo(0);
    } else if (oldWidget.outline != widget.outline) {
      _outline = widget.outline ?? extractCodeOutline(_text, widget.language);
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) {
      widget.controller!._state = null;
    }
    _verticalController.removeListener(_onScroll);
    _verticalController.dispose();
    _currentLine.dispose();
    _findController.dispose();
    super.dispose();
  }

  static String _normalize(String content) =>
      content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  void _notifyHost() => widget.controller?._notifyChanged();

  void _onScroll() {
    if (!_verticalController.hasClients) return;
    final offset = _verticalController.offset;
    if (_programmaticScrolls == 0) {
      _chromeScrollDelta += offset - _lastScrollOffset;
      if (_chromeScrollDelta >= _chromeScrollThreshold) {
        _chromeScrollDelta = 0;
        widget.onScrollDirection?.call(1);
      } else if (_chromeScrollDelta <= -_chromeScrollThreshold) {
        _chromeScrollDelta = 0;
        widget.onScrollDirection?.call(-1);
      }
    } else {
      _chromeScrollDelta = 0;
    }
    _lastScrollOffset = offset;
    final line = ((offset - _topPadding) / _lineHeight).floor() + 1;
    final clamped = line < 1 ? 1 : line;
    if (clamped != _currentLine.value) _currentLine.value = clamped;
  }

  void _finishProgrammaticScroll() {
    if (!mounted) return;
    if (_programmaticScrolls > 0) _programmaticScrolls--;
    if (!_verticalController.hasClients) return;
    _lastScrollOffset = _verticalController.offset;
    _chromeScrollDelta = 0;
  }

  /// 跳到第 [line] 行（1 基）：按固定行高估算偏移。
  void _jumpToLine(int line) {
    if (!_verticalController.hasClients) return;
    final max = _verticalController.position.maxScrollExtent;
    final offset = _topPadding + (line - 1) * _lineHeight;
    _programmaticScrolls++;
    _verticalController
        .animateTo(
          offset.clamp(0.0, max),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        )
        .whenComplete(_finishProgrammaticScroll);
  }

  void _scrollToTop() {
    if (!_verticalController.hasClients) return;
    _programmaticScrolls++;
    _verticalController
        .animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        )
        .whenComplete(_finishProgrammaticScroll);
  }

  void _scrollToBottom() {
    if (!_verticalController.hasClients) return;
    _programmaticScrolls++;
    _verticalController
        .animateTo(
          _verticalController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        )
        .whenComplete(_finishProgrammaticScroll);
  }

  void _scrollByPage(double direction) {
    if (!_verticalController.hasClients) return;
    final position = _verticalController.position;
    final target =
        (position.pixels + direction * position.viewportDimension * 0.9).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
    _programmaticScrolls++;
    _verticalController.jumpTo(target);
    _finishProgrammaticScroll();
  }

  /// 平板横屏常驻符号大纲侧栏（规范 2.3）：宽 280dp、底色与屏底一致靠
  /// divider 区分；当前符号浅绿底 + 右缘 3px 松绿；T=类型 / F=函数前缀分级。
  Widget _buildOutlineSidebar(ThemeData theme, BoxConstraints constraints) {
    final dark = theme.brightness == Brightness.dark;
    final pine = dark ? const Color(0xFF7BC7A5) : const Color(0xFF1F6F54);
    return SizedBox(
      width: 280,
      child: ValueListenableBuilder<int>(
        valueListenable: _currentLine,
        builder: (context, currentLine, _) {
          var currentIndex = -1;
          for (var i = 0; i < _outline.length; i++) {
            final nextLine = i + 1 < _outline.length
                ? _outline[i + 1].line
                : 1 << 30;
            if (currentLine >= _outline[i].line && currentLine < nextLine) {
              currentIndex = i;
              break;
            }
          }
          return Container(
            color: theme.scaffoldBackgroundColor,
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _outline.length,
              itemBuilder: (context, i) {
                final symbol = _outline[i];
                final selected = i == currentIndex;
                return Material(
                  color: selected
                      ? (dark
                            ? const Color(0xFF22302A)
                            : const Color(0xFFE9F2ED))
                      : Colors.transparent,
                  child: InkWell(
                    onTap: () => _jumpToLine(symbol.line),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          right: BorderSide(
                            color: selected ? pine : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 16,
                            child: Text(
                              symbol.kind == 'class' ? 'T' : 'F',
                              textAlign: TextAlign.center,
                              style: currentCodeFontStyle().copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? pine
                                    : theme.colorScheme.outline,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              symbol.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: currentCodeFontStyle().copyWith(
                                fontSize: 12.5,
                                color: selected
                                    ? pine
                                    : theme.colorScheme.onSurface,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          Text(
                            '${symbol.line}',
                            style: currentCodeFontStyle().copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _showOutline(BuildContext context) {
    if (_outline.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.s('code.noSymbols')),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        builder: (sheetContext, scrollController) =>
            ValueListenableBuilder<int>(
              valueListenable: _currentLine,
              builder: (sheetContext, currentLine, _) => ListView.builder(
                controller: scrollController,
                itemCount: _outline.length,
                itemBuilder: (sheetContext, i) {
                  final symbol = _outline[i];
                  final nextLine = i + 1 < _outline.length
                      ? _outline[i + 1].line
                      : 1 << 30;
                  final isCurrent =
                      currentLine >= symbol.line && currentLine < nextLine;
                  return ListTile(
                    dense: true,
                    selected: isCurrent,
                    leading: Icon(_iconFor(symbol.kind), size: 18),
                    title: Text(
                      symbol.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      '${symbol.line}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _jumpToLine(symbol.line);
                    },
                  );
                },
              ),
            ),
      ),
    );
  }

  static IconData _iconFor(String kind) => switch (kind) {
    'class' => Icons.category_outlined,
    'section' => Icons.segment,
    _ => Icons.functions,
  };

  // ---- 文内查找 ----

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    setState(() => _findOpen = true);
    _notifyHost();
  }

  void _closeFind() {
    setState(() {
      _findOpen = false;
      _findQuery = '';
      _matches = const [];
      _findIndex = -1;
      _findInvalidRegex = false;
    });
    _findController.clear();
    _notifyHost();
  }

  void _updateFindMatches(String raw, {bool jumpToFirst = false}) {
    final query = raw.trim();
    var invalidRegex = false;
    if (query.isNotEmpty && _findRegex) {
      try {
        RegExp(query);
      } on FormatException {
        invalidRegex = true;
      }
    }
    final matches = query.isEmpty || invalidRegex
        ? const <TextMatch>[]
        : findTextMatches(
            _text,
            query,
            caseSensitive: _findCaseSensitive,
            wholeWord: _findWholeWord,
            regex: _findRegex,
          );
    setState(() {
      _findQuery = query;
      _findInvalidRegex = invalidRegex;
      _matches = matches;
      _findIndex = matches.isEmpty ? -1 : 0;
    });
    if (jumpToFirst && matches.isNotEmpty) {
      _jumpToLine(matches.first.line + 1);
    }
  }

  void _onFindChanged(String value) {
    _updateFindMatches(value, jumpToFirst: true);
  }

  void _toggleFindOption({bool? caseSensitive, bool? wholeWord, bool? regex}) {
    if (caseSensitive != null) _findCaseSensitive = caseSensitive;
    if (wholeWord != null) _findWholeWord = wholeWord;
    if (regex != null) _findRegex = regex;
    _updateFindMatches(_findController.text, jumpToFirst: true);
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final next = (_findIndex + delta + _matches.length) % _matches.length;
    setState(() => _findIndex = next);
    _jumpToLine(_matches[next].line + 1);
  }

  // ---- 跳转到行 ----

  Future<void> _showGoToLine(BuildContext context) async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _GoToLineDialog(
        totalLines: _lines.length,
        initialLine: _currentLine.value,
      ),
    );
    if (result != null) _jumpToLine(result);
  }

  // ---- 行选区复制 ----

  void _toggleWrap() {
    setState(() {
      _wrap = !_wrap;
      _selAnchor = null;
      _selFocus = null;
    });
    _notifyHost();
  }

  /// 把视口内触摸位置换算成内容行号（0 基）；仅在非换行模式有效。
  int _lineAt(Offset localPosition) {
    final dy = localPosition.dy + _verticalController.offset - _topPadding;
    final line = (dy / _lineHeight).floor();
    return line.clamp(0, _lines.length - 1);
  }

  void _onSelectionLongPress(LongPressStartDetails d) {
    if (_wrap) return;
    final line = _lineAt(d.localPosition);
    setState(() {
      _selAnchor = line;
      _selFocus = line;
    });
  }

  void _onSelectionTapUp(TapUpDetails d) {
    if (!_wrap && _selAnchor != null) {
      setState(() => _selFocus = _lineAt(d.localPosition));
      return;
    }
    widget.onContentTap?.call();
  }

  Future<void> _copySelection(int start, int end) async {
    await Clipboard.setData(
      ClipboardData(text: _lines.sublist(start, end + 1).join('\n')),
    );
    setState(() {
      _selAnchor = null;
      _selFocus = null;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s(
              'code.copiedLines',
              args: {'start': start + 1, 'end': end + 1},
            ),
          ),
        ),
      );
    }
  }

  /// 选择态工具条（规范 2.2）：底部浮出白卡——白底 + 1px 描边 + 投影，
  /// 图标深色，禁止黑色浮层（用户确认）；三个动作：复制/分享/取消。
  Widget _buildSelectionBar(ThemeData theme, int selStart, int selEnd) {
    final dark = theme.brightness == Brightness.dark;
    final cardColor = dark ? const Color(0xFF1D1F1B) : Colors.white;
    final borderColor = dark
        ? const Color(0xFF34362F)
        : const Color(0xFFE5E2D8);
    final iconColor = dark ? const Color(0xFFD5D2C6) : const Color(0xFF3A382F);
    return Center(
      child: Material(
        color: cardColor,
        elevation: 6,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: context.s('code.copySelectedLines'),
                icon: const Icon(Icons.copy_all),
                color: iconColor,
                onPressed: () => _copySelection(selStart, selEnd),
              ),
              IconButton(
                tooltip: context.s('code.shareSelectedLines'),
                icon: const Icon(Icons.share_outlined),
                color: iconColor,
                onPressed: () async {
                  final text = _lines.sublist(selStart, selEnd + 1).join('\n');
                  await SharePlus.instance.share(ShareParams(text: text));
                },
              ),
              if (widget.onExplainSelection != null)
                IconButton(
                  tooltip: context.s('ai.explainSelection'),
                  icon: const Icon(Icons.auto_awesome_outlined),
                  color: iconColor,
                  onPressed: () {
                    final explain = widget.onExplainSelection!;
                    setState(() {
                      _selAnchor = null;
                      _selFocus = null;
                    });
                    explain(selStart, selEnd);
                  },
                ),
              IconButton(
                tooltip: context.s('code.cancelSelection'),
                icon: const Icon(Icons.close),
                color: iconColor,
                onPressed: () => setState(() {
                  _selAnchor = null;
                  _selFocus = null;
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFindBar(ThemeData theme) {
    final strings = context.strings;
    final counter = _findInvalidRegex
        ? ''
        : _matches.isEmpty
        ? (_findQuery.isEmpty ? '' : strings('code.noMatches'))
        : '${_findIndex + 1}/${_matches.length}';
    final compact = IconButton.styleFrom(
      minimumSize: const Size(36, 36),
      fixedSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    Widget optionButton({
      required String tooltipKey,
      required String label,
      required bool selected,
      required VoidCallback onPressed,
    }) => IconButton(
      tooltip: strings(tooltipKey),
      style: compact,
      icon: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
      onPressed: onPressed,
    );
    return Container(
      color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _findController,
                  autofocus: true,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: strings('code.findInCode'),
                    border: InputBorder.none,
                  ),
                  onChanged: _onFindChanged,
                ),
              ),
              if (counter.isNotEmpty)
                Text(counter, style: theme.textTheme.bodySmall),
              IconButton(
                tooltip: strings('code.previousMatch'),
                style: compact,
                icon: const Icon(Icons.keyboard_arrow_up, size: 22),
                onPressed: _matches.isEmpty ? null : () => _stepMatch(-1),
              ),
              IconButton(
                tooltip: strings('code.nextMatch'),
                style: compact,
                icon: const Icon(Icons.keyboard_arrow_down, size: 22),
                onPressed: _matches.isEmpty ? null : () => _stepMatch(1),
              ),
              IconButton(
                tooltip: strings('common.close'),
                style: compact,
                icon: const Icon(Icons.close, size: 20),
                onPressed: _closeFind,
              ),
            ],
          ),
          Row(
            children: [
              optionButton(
                tooltipKey: 'code.caseSensitive',
                label: 'Aa',
                selected: _findCaseSensitive,
                onPressed: () =>
                    _toggleFindOption(caseSensitive: !_findCaseSensitive),
              ),
              optionButton(
                tooltipKey: 'code.wholeWord',
                label: 'ab',
                selected: _findWholeWord,
                onPressed: () => _toggleFindOption(wholeWord: !_findWholeWord),
              ),
              optionButton(
                tooltipKey: 'code.regex',
                label: '.*',
                selected: _findRegex,
                onPressed: () => _toggleFindOption(regex: !_findRegex),
              ),
              if (_findInvalidRegex)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      strings('code.invalidRegex'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// 信息 chip 行（规范 2.1）：语言圆点 chip · 行数 · 体积（可选）+
  /// 右侧复制钮——全页唯一复制入口；选中态的复制在工具条内（同动作不同范围）。
  Widget _buildInfoBar(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    final chipBg = dark ? const Color(0xFF2A2C26) : const Color(0xFFF1EFE7);
    final chipFg = dark ? const Color(0xFFD5D2C6) : const Color(0xFF3A382F);
    final pine = dark ? const Color(0xFF7BC7A5) : const Color(0xFF1F6F54);
    Widget chip(Widget child) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: chipBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: child,
    );
    final metaParts = [
      if (widget.encodingLabel != null) widget.encodingLabel!,
      if (widget.lineEndingLabel != null) widget.lineEndingLabel!,
    ];
    final metaText = metaParts.join(' · ');
    final metaChip = chip(
      Text(
        metaText,
        style: currentCodeFontStyle().copyWith(fontSize: 12, color: chipFg),
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.scaffoldBackgroundColor,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  chip(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: pine,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          widget.language,
                          style: currentCodeFontStyle().copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: chipFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  chip(
                    Text(
                      context.s(
                        'code.lineCount',
                        args: {'count': _lines.length},
                      ),
                      style: currentCodeFontStyle().copyWith(
                        fontSize: 12,
                        color: chipFg,
                      ),
                    ),
                  ),
                  if (widget.sizeLabel != null) ...[
                    const SizedBox(width: 8),
                    chip(
                      Text(
                        widget.sizeLabel!,
                        style: currentCodeFontStyle().copyWith(
                          fontSize: 12,
                          color: chipFg,
                        ),
                      ),
                    ),
                  ],
                  if (metaText.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    if (widget.onShowFileInfo != null)
                      Tooltip(
                        message: context.s('code.fileInfo'),
                        child: InkWell(
                          key: const ValueKey('code-format-chip'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: widget.onShowFileInfo,
                          child: metaChip,
                        ),
                      )
                    else
                      metaChip,
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          CopyButton(code: widget.content),
        ],
      ),
    );
  }

  Widget _buildLineNumbers(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, _topPadding, 6, _topPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < _lines.length; i++)
            Text(
              '${i + 1}',
              // 与代码正文一致：不跟随系统字体缩放（HighlightView 的
              // RichText 默认 noScaling），否则行号与代码会逐行错开。
              textScaler: TextScaler.noScaling,
              style: currentCodeFontStyle().copyWith(
                fontSize: _fontSize,
                height: _lineHeightFactor,
                // 规范 token：行号灰阶 #B8B5AA（深色成对 #5A584E）
                color: dark ? const Color(0xFF5A584E) : const Color(0xFFB8B5AA),
              ),
            ),
        ],
      ),
    );
  }

  TextStyle get _codeTextStyle => currentCodeFontStyle().copyWith(
    fontSize: _fontSize,
    height: _lineHeightFactor,
  );

  /// 量一次真实行高：用与 [HighlightView] 完全相同的字体、字号与
  /// `TextScaler.noScaling`（HighlightView 内部的 RichText 默认不跟随
  /// 系统字体缩放），避免硬编码 `fontSize * height` 带来的累积误差。
  double _measureLineHeight() {
    final painter = TextPainter(
      text: TextSpan(text: 'M\nM', style: _codeTextStyle),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    final height = painter.height / 2;
    painter.dispose();
    return height;
  }

  Widget _buildHighlight(ThemeData theme, {required EdgeInsets padding}) {
    final themeMap = theme.brightness == Brightness.dark
        ? atomOneDarkTheme
        : githubTheme;
    // 代码区背景透明：选区浅绿块画在代码下层（规范 2.2），文字不被遮挡
    final transparentRoot = {
      ...themeMap,
      'root': (themeMap['root'] ?? const TextStyle()).copyWith(
        backgroundColor: Colors.transparent,
      ),
    };
    return HighlightView(
      _text,
      language: widget.language,
      theme: transparentRoot,
      padding: padding,
      textStyle: _codeTextStyle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    _lineHeight = _measureLineHeight();
    final anchor = _selAnchor;
    final focus = _selFocus;
    final selStart = anchor != null && focus != null && !_wrap
        ? (anchor < focus ? anchor : focus)
        : null;
    final selEnd = anchor != null && focus != null && !_wrap
        ? (anchor < focus ? focus : anchor)
        : null;
    return Column(
      children: [
        if (widget.showHeader) _buildInfoBar(theme),
        if (_findOpen) _buildFindBar(theme),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 平板横屏（规范 2.3）：符号大纲常驻侧栏 + 代码双栏
              final wide = constraints.maxWidth >= 1000 && _outline.isNotEmpty;
              final codeArea = Scrollbar(
                controller: _verticalController,
                thumbVisibility: true,
                thickness: 4,
                radius: const Radius.circular(4),
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: _onSelectionLongPress,
                  onTapUp: _onSelectionTapUp,
                  child: SingleChildScrollView(
                    controller: _verticalController,
                    child: Stack(
                      children: [
                        // 选区块画在代码下层（先画），浅绿底不遮挡文字
                        if (selStart != null)
                          Positioned(
                            top: _topPadding + selStart * _lineHeight,
                            left: 0,
                            right: 0,
                            height: (selEnd! - selStart + 1) * _lineHeight,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                key: const ValueKey('code-selection-highlight'),
                                decoration: BoxDecoration(
                                  border: Border(
                                    left: BorderSide(
                                      color: dark
                                          ? const Color(0xFF7BC7A5)
                                          : const Color(0xFF1F6F54),
                                      width: 3,
                                    ),
                                  ),
                                  color: dark
                                      ? const Color(0xFF22302A)
                                      : const Color(0xFFE9F2ED),
                                ),
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!_wrap) _buildLineNumbers(theme),
                            Expanded(
                              child: _wrap
                                  ? _buildHighlight(
                                      theme,
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        _topPadding,
                                        16,
                                        _topPadding,
                                      ),
                                    )
                                  : HScrollbar(
                                      child: _buildHighlight(
                                        theme,
                                        padding: const EdgeInsets.fromLTRB(
                                          4,
                                          _topPadding,
                                          16,
                                          _topPadding,
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
              if (!wide && selStart == null) return codeArea;
              return Stack(
                children: [
                  Positioned.fill(
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildOutlineSidebar(theme, constraints),
                              const VerticalDivider(width: 1),
                              Expanded(child: codeArea),
                            ],
                          )
                        : codeArea,
                  ),
                  // 规范 2.2：选中态底部浮出浅色工具条（浅色禁止黑色浮层）
                  if (selStart != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16 + MediaQuery.paddingOf(context).bottom,
                      child: _buildSelectionBar(theme, selStart, selEnd!),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GoToLineDialog extends StatefulWidget {
  const _GoToLineDialog({required this.totalLines, required this.initialLine});

  final int totalLines;
  final int initialLine;

  @override
  State<_GoToLineDialog> createState() => _GoToLineDialogState();
}

class _GoToLineDialogState extends State<_GoToLineDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.initialLine}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final line = int.tryParse(_controller.text.trim());
    if (line == null || line < 1 || line > widget.totalLines) {
      setState(() {
        _error = context.s(
          'code.goToLineInvalid',
          args: {'count': widget.totalLines},
        );
      });
      return;
    }
    Navigator.of(context).pop(line);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.s('code.goToLine')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: context.s('code.lineNumber'),
          hintText: context.s(
            'code.goToLineHint',
            args: {'count': widget.totalLines},
          ),
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.s('common.cancel')),
        ),
        TextButton(onPressed: _submit, child: Text(context.s('code.goTo'))),
      ],
    );
  }
}
