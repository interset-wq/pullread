part of 'reader_pane.dart';

/// 文本节点查找高亮：查找词非空时把节点文本按命中切开，命中段加底色。
/// 大小写不敏感，与 findTextMatches 保持一致；无命中/无查找词时退化为
/// 普通 TextNode（样式合并行为与包内 TextNode 相同）。
class _FindHighlightNode extends SpanNode {
  _FindHighlightNode(
    this.text, {
    required this.query,
    required this.highlightColor,
    TextStyle? style,
  }) : baseStyle = style;

  final String text;
  final String query;
  final Color highlightColor;

  /// 自身样式（通常为 config.p.textStyle），build 时与父级样式合并；
  /// 不能叫 style——那是 SpanNode 的字段。
  final TextStyle? baseStyle;

  @override
  InlineSpan build() {
    final style = baseStyle?.merge(parentStyle);
    final q = query.trim().toLowerCase();
    if (q.isEmpty || !text.toLowerCase().contains(q)) {
      return TextSpan(text: text, style: style);
    }
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final i = lower.indexOf(q, start);
      if (i < 0) {
        if (start < text.length) {
          spans.add(TextSpan(text: text.substring(start)));
        }
        break;
      }
      if (i > start) {
        spans.add(TextSpan(text: text.substring(start, i)));
      }
      spans.add(
        TextSpan(
          text: text.substring(i, i + q.length),
          style: TextStyle(backgroundColor: highlightColor),
        ),
      );
      start = i + q.length;
    }
    return TextSpan(children: spans, style: style);
  }
}

/// 引用块卡片化：浅背景 + 圆角 + 主题色左条（混合风格）。
class _CardBlockquoteNode extends ElementNode {
  _CardBlockquoteNode(
    this.visitor, {
    required this.backgroundColor,
    required this.barColor,
  });

  final WidgetVisitor visitor;
  final Color backgroundColor;
  final Color barColor;

  @override
  InlineSpan build() {
    return WidgetSpan(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: barColor, width: 3)),
        ),
        child: ProxyRichText(
          childrenSpan,
          richTextBuilder: visitor.richTextBuilder,
        ),
      ),
    );
  }

  @override
  TextStyle? get style =>
      TextStyle(color: parentStyle?.color).merge(parentStyle);
}

/// H1/H2/H3：取消包内默认底部分隔线，层级纯靠字号字重区分。
class _H1Config extends H1Config {
  const _H1Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

class _H2Config extends H2Config {
  const _H2Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

class _H3Config extends H3Config {
  const _H3Config({required super.style});

  @override
  HeadingDivider? get divider => null;
}

/// 标题标记：给 markdown_widget 生成的标题挂 GlobalKey，
/// 供“当前章节”定位使用（不影响 AutoScrollTag 的锚点跳转）。
class _HeadingMarker extends StatefulWidget {
  const _HeadingMarker({super.key, required this.child});

  final Widget child;

  @override
  State<_HeadingMarker> createState() => _HeadingMarkerState();
}

class _HeadingMarkerState extends State<_HeadingMarker> {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// 文末导航：同目录内切换上一篇/下一篇。
/// 阅读页副浮动钮：36×36 白底描边小圆钮（规范 3：TOC 主钮下方的
/// 回到顶部/跳到文末）。深浅色成对：底白/深卡，描边 #E5E2D8/#3A382F。
class _ReaderFabSmall extends StatelessWidget {
  const _ReaderFabSmall({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = dark ? const Color(0xFF3A382F) : const Color(0xFFE5E2D8);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: dark ? const Color(0xFF2A2924) : Colors.white,
        shape: CircleBorder(side: BorderSide(color: border, width: 1.2)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 20)),
        ),
      ),
    );
  }
}

/// 代码块视图：约束自适应。
/// markdown_widget 把 builder 结果包进 WidgetSpan；正常块级语境下宽度
/// 有界，但代码块若再被包进横向滚动容器（或表格等嵌套语境）就会以
/// 无界宽度布局——Row+Expanded、Column(stretch)、width:double.infinity
/// 在该路径下全部崩溃（C6 案例文件黑屏的根因）。
/// 因此：横滚区里只放收缩安全的 HighlightView；行号列、语言标签、
/// 复制按钮、折叠开关都在有界外层叠加；LayoutBuilder 兜底真无界语境
/// （退化为纯高亮文本）。
class _CodeBlockView extends StatefulWidget {
  const _CodeBlockView({
    required this.code,
    required this.language,
    required this.theme,
    required this.lineNumbers,
    required this.foldEnabled,
    required this.foldThreshold,
  });

  final String code;
  final String language;
  final Map<String, TextStyle> theme;
  final bool lineNumbers;
  final bool foldEnabled;
  final int foldThreshold;

  @override
  State<_CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<_CodeBlockView> {
  bool _expanded = false;

  TextStyle get _codeStyle =>
      currentCodeFontStyle().copyWith(fontSize: 13, height: 1.5);

  // highlight 包无 TSX/JSX 语法（未知语言静默回退纯文本），
  // 解析时映射到最近似语法；标签仍显示原语言名
  static const _langAlias = {'tsx': 'typescript', 'jsx': 'javascript'};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parseLang = _langAlias[widget.language] ?? widget.language;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 真无界语境（表格内嵌等）：退化为纯高亮文本，收缩布局不崩
        if (!constraints.maxWidth.isFinite) {
          return HighlightView(
            widget.code,
            language: parseLang,
            theme: widget.theme,
            padding: const EdgeInsets.only(
              top: 28,
              left: 12,
              right: 12,
              bottom: 4,
            ),
            textStyle: _codeStyle,
          );
        }
        final lines = widget.code.split('\n');
        final total = lines.length;
        final foldable = widget.foldEnabled && total > widget.foldThreshold;
        final label = widget.language.isNotEmpty ? widget.language : 'text';
        // 代码区背景 = 高亮主题 root 背景（github #f8f8f8 / atomOneDark #282c34）。
        // 行号列必须用同一颜色：页面 surface 色与之不同，会在左侧形成竖条，
        // 和右上语言标签行拼成"7"形色差
        final codeBg =
            widget.theme['root']?.backgroundColor ?? theme.colorScheme.surface;
        final expanded = _expanded;
        final folded = foldable && !expanded;
        final visibleCode = folded
            ? lines.take(widget.foldThreshold).join('\n')
            : widget.code;
        final gutterLines = folded ? widget.foldThreshold : total;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                // 横滚区只放 HighlightView：无界宽度下收缩安全
                HScrollbar(
                  bottomPadding: 6,
                  child: HighlightView(
                    visibleCode,
                    language: parseLang,
                    theme: widget.theme,
                    padding: EdgeInsets.only(
                      top: 28,
                      left: widget.lineNumbers ? 52 : 12,
                      right: 12,
                      bottom: 4,
                    ),
                    textStyle: _codeStyle,
                  ),
                ),
                // 语言标签：固定不随代码横滚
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
                // 行号列：固定不随代码横滚，与代码行同字号同行高对齐
                if (widget.lineNumbers)
                  Positioned(
                    top: 28,
                    left: 0,
                    width: 44,
                    bottom: 4,
                    child: Container(
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.only(right: 8),
                      // 不透明底色且与代码区同色：横滚时代码会滚到行号列
                      // 下方，透明或异色 gutter 会让代码透出、并形成"7"形色差
                      color: codeBg,
                      // 滚动容器裁剪：吸收缩放语境下与代码行的取整差，
                      // 否则 Column 比外层高 1px 就报 overflow
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: _LineNumberColumn(
                          lineCount: gutterLines,
                          color: theme.colorScheme.onSurfaceVariant.withAlpha(
                            110,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: CopyButton(code: widget.code),
                ),
              ],
            ),
            if (foldable)
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        expanded ? '收起' : '展开全部 $total 行',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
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
}

/// 行号列：与代码同字号同行高，保证每行行号与代码行对齐。
class _LineNumberColumn extends StatelessWidget {
  const _LineNumberColumn({required this.lineCount, required this.color});

  final int lineCount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = currentCodeFontStyle().copyWith(
      fontSize: 13,
      height: 1.5,
      color: color,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 1; i <= lineCount; i++)
          Text('$i', style: style, overflow: TextOverflow.clip),
      ],
    );
  }
}

/// ```mermaid 围栏块：mermaid_flutter 原生渲染（纯 Dart 自绘，无 WebView）。
/// 外观对齐代码块：左上语言标签 + 右上复制源码按钮；超宽图 FittedBox
/// 缩放到屏宽；点按进全屏 MermaidView（pan/zoom/复位），长按导出图片。
/// 解析失败由 errorBuilder 回退为高亮源码（最坏情况 = 原代码块展示）。
class _MermaidBlockView extends StatefulWidget {
  const _MermaidBlockView({required this.code, required this.highlightTheme});

  final String code;
  final Map<String, TextStyle> highlightTheme;

  @override
  State<_MermaidBlockView> createState() => _MermaidBlockViewState();
}

class _MermaidBlockViewState extends State<_MermaidBlockView> {
  final _captureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mermaidTheme = MaterialMermaidTheme.fromTheme(theme);
    final codeStyle = currentCodeFontStyle().copyWith(
      fontSize: 13,
      height: 1.5,
    );
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: 24,
            left: 12,
            right: 12,
            bottom: 8,
          ),
          // 正文是 SingleChildScrollView（非懒加载），滚动帧会重记录整页
          // 绘制命令；图表是几百条 Path/Text 的手绘场景，不加边界缓存时
          // 每个滚动帧都重跑 paint，明显卡顿。RepaintBoundary 让引擎把
          // 绘制结果缓存为图层，滚动只做合成偏移。
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            // 边界放在缩放内层：导出时按图表原始尺寸抓图，而不是缩小后
            // 的屏幕宽度，导出的图片仍然清晰。
            child: RepaintBoundary(
              key: _captureKey,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openMermaidFullscreen(context, widget.code),
                onLongPress: () => showMermaidExport(context, _captureKey),
                child: ColoredBox(
                  // 图表本身透明；导出到相册/聊天软件时需要纸面底色
                  color: theme.colorScheme.surface,
                  child: MermaidDiagram(
                    source: widget.code,
                    theme: mermaidTheme,
                    errorBuilder: (context, error) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '图表解析失败：$error',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 4),
                          HighlightView(
                            widget.code,
                            language: 'mermaid',
                            theme: widget.highlightTheme,
                            textStyle: codeStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 4,
          left: 12,
          child: Text(
            'mermaid',
            style: currentCodeFontStyle().copyWith(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Positioned(top: 0, right: 0, child: CopyButton(code: widget.code)),
      ],
    );
  }
}

/// 按表独立的表格节点：复制包内 TableNode.build 的组装逻辑，但列宽档位
/// 与宽度外壳由宿主按表决定——换行档固定 2 倍屏宽 + FlexColumnWidth 均
/// 分列宽（单元格强制换行），平铺档固有列宽 + 横向滚动（v0.1.0 行为）。
/// 依赖 markdown_widget 内部类（THeadNode/TBodyNode），升级包时需同步。
class _PerTableNode extends ElementNode {
  _PerTableNode(
    this._mdConfig, {
    required this.index,
    required this.wraps,
    required this.onOverflow,
    required this.onToggle,
  });

  final MarkdownConfig _mdConfig;
  final int index;
  final bool Function() wraps;
  final ValueChanged<double> onOverflow;
  final VoidCallback onToggle;

  @override
  InlineSpan build() {
    // 与包内 TableNode.build 一致：表头行 + 表体行组装
    final rows = <TableRow>[];
    var cellCount = 0;
    for (final child in children) {
      if (child is THeadNode) {
        cellCount = child.cellCount;
        rows.addAll(child.rows);
      } else if (child is TBodyNode) {
        rows.addAll(child.buildRows(cellCount));
      }
    }
    final table = Table(
      columnWidths: _mdConfig.table.columnWidths,
      defaultColumnWidth: wraps()
          ? const FlexColumnWidth(1)
          : const IntrinsicColumnWidth(),
      textBaseline: _mdConfig.table.textBaseline,
      border:
          _mdConfig.table.border ??
          TableBorder.all(
            color:
                parentStyle?.color ??
                _mdConfig.p.textStyle.color ??
                Colors.grey,
          ),
      defaultVerticalAlignment:
          _mdConfig.table.defaultVerticalAlignment ??
          TableCellVerticalAlignment.middle,
      children: rows,
    );
    return WidgetSpan(
      child: _MarkdownTableHost(
        wraps: wraps(),
        onOverflow: onOverflow,
        onToggle: onToggle,
        child: table,
      ),
    );
  }

  @override
  TextStyle? get style => parentStyle;
}

/// 单个表格的宽度外壳与右上角档位切换按钮（无状态，状态在宿主页的
/// _tableWrapOverrides；点击回调触发宿主 setState 重建）。
class _MarkdownTableHost extends StatelessWidget {
  const _MarkdownTableHost({
    required this.wraps,
    required this.onOverflow,
    required this.onToggle,
    required this.child,
  });

  final bool wraps;
  final ValueChanged<double> onOverflow;
  final VoidCallback onToggle;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = dark ? const Color(0xFF3A382F) : const Color(0xFFE5E2D8);
    final core = wraps
        ? LayoutBuilder(
            builder: (context, constraints) => HScrollbar(
              bottomPadding: 6,
              child: SizedBox(width: constraints.maxWidth * 2, child: child),
            ),
          )
        : HScrollbar(bottomPadding: 6, onOverflow: onOverflow, child: child);
    return Stack(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF232220) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: core,
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: wraps ? '该表切换为平铺（不换行）' : '该表切换为换行（限两倍屏宽）',
            icon: const Icon(Icons.swap_horiz),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onToggle,
          ),
        ),
      ],
    );
  }
}

/// GFM 折叠块（&lt;details&gt;/&lt;summary&gt;）节点：标题可点击展开/收起，
/// 内容按块级子节点递归渲染（内部代码块/表格/列表仍按正常样式显示）。
/// 展开状态在 _DetailsBlockHost 的 State 中（稳定 ValueKey 保持元素身份，
/// 文档重建不重置）；初始值由 open 属性或「折叠块默认展开」设置决定。
class _DetailsNode extends ElementNode {
  _DetailsNode(
    this._element, {
    required this.index,
    required this.initiallyExpanded,
  });

  final m.Element _element;
  final int index;
  final bool initiallyExpanded;

  /// summary 按 HTML 规范必须是第一个子元素。
  bool get _hasSummary =>
      _element.children?.any((c) => c is m.Element && c.tag == 'summary') ??
      false;

  String get _summaryText {
    for (final c in _element.children ?? const <m.Node>[]) {
      if (c is m.Element && c.tag == 'summary') {
        return c.textContent;
      }
    }
    return '';
  }

  @override
  InlineSpan build() {
    // 子节点顺序与元素子元素一致：有 summary 时跳过首节点（已渲染进标题）
    final content = _hasSummary ? children.skip(1).toList() : List.of(children);
    return WidgetSpan(
      child: _DetailsBlockHost(
        key: ValueKey('details-$index'),
        summary: _summaryText,
        initiallyExpanded: initiallyExpanded,
        contentNodes: content,
      ),
    );
  }

  @override
  TextStyle? get style => parentStyle;
}

/// 折叠块外壳（有状态组件：展开状态在自身 State，稳定 ValueKey 保证
/// 元素身份，点击只重建本组件）。
class _DetailsBlockHost extends StatefulWidget {
  const _DetailsBlockHost({
    super.key,
    required this.summary,
    required this.initiallyExpanded,
    required this.contentNodes,
  });

  final String summary;
  final bool initiallyExpanded;
  final List<SpanNode> contentNodes;

  @override
  State<_DetailsBlockHost> createState() => _DetailsBlockHostState();
}

class _DetailsBlockHostState extends State<_DetailsBlockHost> {
  late bool _expanded = widget.initiallyExpanded;

  bool get _shown => _expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(70),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    _shown ? Icons.expand_more : Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.summary.isEmpty ? '（折叠内容）' : widget.summary,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_shown)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.contentNodes.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    RichText(
                      text: widget.contentNodes[i].build(),
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
