import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/app_strings.dart';
import '../../reader/reader_typography.dart';
import '../../theme/app_prefs.dart';
import '../code_font.dart';
import 'settings_components.dart';

class ReadingSettingsPage extends StatefulWidget {
  const ReadingSettingsPage({required this.prefs, this.focus, super.key});

  final AppPrefs prefs;

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  @override
  State<ReadingSettingsPage> createState() => _ReadingSettingsPageState();
}

class _ReadingSettingsPageState extends State<ReadingSettingsPage> {
  late double _lineHeight;
  late double _pageMargin;
  late double _codeFoldThreshold;
  late int _fontIndex;
  late double _paragraphSpacing;
  late double _paragraphIndent;
  late double _textScaleMultiplier;

  AppPrefs get _prefs => widget.prefs;

  @override
  void initState() {
    super.initState();
    _lineHeight = _prefs.lineHeight;
    _pageMargin = _prefs.pageMargin;
    _codeFoldThreshold = _prefs.codeFoldThreshold.toDouble();
    _fontIndex = _prefs.readingFontIndex;
    _paragraphSpacing = _prefs.paragraphSpacing;
    _paragraphIndent = _prefs.paragraphIndent;
    _textScaleMultiplier = _prefs.textScaleMultiplier;
  }

  Future<void> _reset() async {
    await _prefs.setLineHeight(1.75);
    await _prefs.setPageMargin(16);
    await _prefs.setReadingFontIndex(AppPrefs.kDefaultReadingFontIndex);
    await _prefs.setKeepScreenOn(true);
    await _prefs.setSwipePaging(false);
    await _prefs.setWideTable(true);
    await _prefs.setDetailsExpanded(true);
    await _prefs.setCodeFont(kCodeFontJetBrains);
    await _prefs.setCodeLineNumbers(true);
    await _prefs.setCodeFoldEnabled(true);
    await _prefs.setCodeFoldThreshold(30);
    await _prefs.setReaderEngine(AppPrefs.kReaderEngineWeb);
    await _prefs.setObsidianCompat(false);
    await _prefs.setBodyFont(ReaderFontFamily.system);
    await _prefs.setReaderTextAlign(ReaderTextAlign.left);
    await _prefs.setParagraphSpacing(0.9);
    await _prefs.setParagraphIndent(0);
    await _prefs.setTextScaleMultiplier(1.0);
    if (!mounted) return;
    setState(() {
      _lineHeight = 1.75;
      _pageMargin = 16;
      _codeFoldThreshold = 30;
      _fontIndex = AppPrefs.kDefaultReadingFontIndex;
      _paragraphSpacing = 0.9;
      _paragraphIndent = 0;
      _textScaleMultiplier = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _prefs,
      builder: (context, _) => SettingsSubpage(
        title: '阅读与显示',
        onReset: _reset,
        focus: widget.focus,
        children: [
          SettingsSection(
            title: '排版',
            help: '行距控制正文行与行之间的距离；页边距控制正文两侧的留白。',
            children: [
              _TypographyPreview(
                fontSize: AppPrefs.kReadingFontSizes[_fontIndex],
                lineHeight: _lineHeight,
                pageMargin: _pageMargin,
                fontFamily: _prefs.bodyFont,
                align: _prefs.readerTextAlign,
                paragraphSpacing: _paragraphSpacing,
                paragraphIndent: _paragraphIndent,
              ),
              SettingsSliderTile(
                anchor: 'readingFontSize',
                icon: Icons.text_fields_outlined,
                title: '阅读字号',
                subtitle: '正文文字大小',
                valueLabel:
                    '${AppPrefs.kReadingFontSizes[_fontIndex].toStringAsFixed(0)} dp',
                value: _fontIndex.toDouble(),
                min: 0,
                max: (AppPrefs.kReadingFontSizes.length - 1).toDouble(),
                divisions: AppPrefs.kReadingFontSizes.length - 1,
                onChanged: (v) => setState(() => _fontIndex = v.round()),
                onChangeEnd: (v) =>
                    unawaited(_prefs.setReadingFontIndex(v.round())),
                help:
                    '共 ${AppPrefs.kReadingFontSizes.length} 档，与阅读页「字号」菜单一致；默认 16 dp。',
              ),
              SettingsSliderTile(
                anchor: 'lineHeight',
                icon: Icons.format_line_spacing_outlined,
                title: '正文行距',
                subtitle: '行高倍数',
                valueLabel: _lineHeight.toStringAsFixed(2),
                value: _lineHeight,
                min: 1.4,
                max: 2.2,
                divisions: 16,
                onChanged: (v) => setState(() => _lineHeight = v),
                onChangeEnd: (v) => unawaited(_prefs.setLineHeight(v)),
                help: '默认 1.75。数值越大，正文行与行之间越宽松。',
              ),
              SettingsSliderTile(
                anchor: 'pageMargin',
                icon: Icons.settings_overscan_outlined,
                title: '页边距',
                subtitle: '正文两侧留白',
                valueLabel: '${_pageMargin.round()} dp',
                value: _pageMargin,
                min: 8,
                max: 32,
                divisions: 12,
                onChanged: (v) => setState(() => _pageMargin = v),
                onChangeEnd: (v) => unawaited(_prefs.setPageMargin(v)),
                help: '默认 16 dp。小屏可适当减小，宽屏可适当增大。',
              ),
              SettingsAnchor(
                id: 'bodyFont',
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.font_download_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('正文字体')),
                          SettingsHelpButton(
                            title: '正文字体',
                            message:
                                '系统默认跟随平台无衬线字体；衬线适合长篇阅读，'
                                '无衬线更接近网页正文。阅读页「排版」里可按仓库或本书覆盖。',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final key in ReaderFontFamily.keys)
                              ButtonSegment(
                                value: key,
                                label: Text(ReaderFontFamily.label(key)),
                              ),
                          ],
                          selected: {_prefs.bodyFont},
                          onSelectionChanged: (s) =>
                              unawaited(_prefs.setBodyFont(s.first)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SettingsAnchor(
                id: 'readerTextAlign',
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.format_align_left_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('正文对齐')),
                          SettingsHelpButton(
                            title: '正文对齐',
                            message: '左对齐不调整字距；两端对齐让每行左右边缘更整齐，适合纯文字长文。',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final key in ReaderTextAlign.keys)
                              ButtonSegment(
                                value: key,
                                label: Text(ReaderTextAlign.label(key)),
                              ),
                          ],
                          selected: {_prefs.readerTextAlign},
                          onSelectionChanged: (s) =>
                              unawaited(_prefs.setReaderTextAlign(s.first)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SettingsSliderTile(
                anchor: 'paragraphSpacing',
                icon: Icons.format_line_spacing_outlined,
                title: '段落间距',
                subtitle: '正文段落之间的留白',
                valueLabel: '${_paragraphSpacing.toStringAsFixed(2)} em',
                value: _paragraphSpacing,
                min: 0.4,
                max: 1.8,
                divisions: 14,
                onChanged: (v) => setState(() => _paragraphSpacing = v),
                onChangeEnd: (v) => unawaited(_prefs.setParagraphSpacing(v)),
                help: '默认 0.90 em。数值越大，段落之间越疏朗。',
              ),
              SettingsSliderTile(
                anchor: 'paragraphIndent',
                icon: Icons.format_indent_increase_outlined,
                title: '首行缩进',
                subtitle: '正文段落首行缩进量',
                valueLabel: '${_paragraphIndent.toStringAsFixed(2)} em',
                value: _paragraphIndent,
                min: 0,
                max: 2.5,
                divisions: 10,
                onChanged: (v) => setState(() => _paragraphIndent = v),
                onChangeEnd: (v) => unawaited(_prefs.setParagraphIndent(v)),
                help: '默认 0 em（不缩进）；中文排版常用 2 em。列表、引用、脚注不缩进。',
              ),
              SettingsSliderTile(
                anchor: 'textScaleMultiplier',
                icon: Icons.zoom_in_outlined,
                title: '字号额外缩放',
                subtitle: '在系统字体缩放基础上再放大/缩小正文',
                valueLabel: '${_textScaleMultiplier.toStringAsFixed(2)}×',
                value: _textScaleMultiplier,
                min: 0.8,
                max: 1.6,
                divisions: 8,
                onChanged: (v) => setState(() => _textScaleMultiplier = v),
                onChangeEnd: (v) => unawaited(_prefs.setTextScaleMultiplier(v)),
                help: '系统字体缩放始终生效，本项再乘一个 0.8–1.6 倍率；最终字号限幅 12–48 px，避免过大或过小。',
              ),
            ],
          ),
          SettingsSection(
            title: context.s('settings.reading.renderingSection'),
            help: context.s('settings.reading.renderingHelp'),
            children: [
              SettingsAnchor(
                id: 'readerEngine',
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.web_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              context.s('settings.reading.renderingTitle'),
                            ),
                          ),
                          SettingsHelpButton(
                            title: context.s('settings.reading.renderingTitle'),
                            message: context.s(
                              'settings.reading.renderingDetail',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: AppPrefs.kReaderEngineWeb,
                              label: Text('网页'),
                            ),
                            ButtonSegment(
                              value: AppPrefs.kReaderEngineNative,
                              label: Text('原生'),
                            ),
                          ],
                          selected: {_prefs.readerEngine},
                          onSelectionChanged: (s) =>
                              unawaited(_prefs.setReaderEngine(s.first)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SettingsSection(
            title: '阅读行为',
            children: [
              SettingsSwitchTile(
                anchor: 'keepScreenOn',
                icon: Icons.screen_lock_portrait_outlined,
                title: '屏幕常亮',
                subtitle: '阅读文章时屏幕不会自动熄灭',
                value: _prefs.keepScreenOn,
                onChanged: (v) => unawaited(_prefs.setKeepScreenOn(v)),
              ),
              SettingsSwitchTile(
                anchor: 'tocNumbering',
                icon: Icons.format_list_numbered_outlined,
                title: '目录章节编号',
                subtitle: '目录标题前显示 2.1.3 形式的层级编号',
                value: _prefs.tocNumbering,
                onChanged: (v) => unawaited(_prefs.setTocNumbering(v)),
              ),
              SettingsSwitchTile(
                anchor: 'swipePaging',
                icon: Icons.swipe_outlined,
                title: '手势翻页',
                subtitle: '正文区左右快滑切换上一篇/下一篇',
                value: _prefs.swipePaging,
                onChanged: (v) => unawaited(_prefs.setSwipePaging(v)),
                help: '在正文区域左右快速滑动可切换上一篇/下一篇；可能与表格或代码块的横向滚动冲突。',
              ),
              SettingsSwitchTile(
                anchor: 'wideTable',
                icon: Icons.table_rows_outlined,
                title: '表格不换行',
                subtitle: '超宽表格横向滚动',
                value: _prefs.wideTable,
                onChanged: (v) => unawaited(_prefs.setWideTable(v)),
                help: '开启后表格按内容自然宽度渲染，超出屏幕时横向滚动；关闭后超宽表格自动换行。',
              ),
              SettingsSwitchTile(
                anchor: 'detailsExpanded',
                icon: Icons.subject_outlined,
                title: '折叠块默认展开',
                subtitle: 'Markdown 折叠块未指定时默认展开',
                value: _prefs.detailsExpanded,
                onChanged: (v) => unawaited(_prefs.setDetailsExpanded(v)),
              ),
              SettingsSwitchTile(
                anchor: 'obsidianCompat',
                icon: Icons.link_outlined,
                title: 'Obsidian 兼容',
                subtitle: '支持 [[笔记]] 双链、![[图片]] 嵌入与行内 #标签',
                value: _prefs.obsidianCompat,
                onChanged: (v) => unawaited(_prefs.setObsidianCompat(v)),
                help:
                    '开启后，渲染时把 [[笔记]] / [[笔记|别名]] / [[笔记#标题]] '
                    '转成站内链接，把 ![[图片.png]] 转成图片嵌入，行内 #标签 '
                    '显示为可点击标签；标签页也会聚合正文里的行内 #标签。'
                    '代码块、行内代码与原文源码不受影响。',
              ),
            ],
          ),
          SettingsSection(
            title: '代码块',
            children: [
              SettingsAnchor(
                id: 'codeFont',
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.code_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('代码字体')),
                          SettingsHelpButton(
                            title: '代码字体',
                            message: 'Consolas 为 Windows（VS Code）系统字体；移动端缺失时自动回退到内置的 JetBrains Mono。',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: kCodeFontJetBrains,
                              label: Text('JetBrains Mono'),
                            ),
                            ButtonSegment(
                              value: kCodeFontConsolas,
                              label: Text('Consolas'),
                            ),
                          ],
                          selected: {_prefs.codeFont},
                          onSelectionChanged: (s) =>
                              unawaited(_prefs.setCodeFont(s.first)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SettingsSwitchTile(
                anchor: 'codeLineNumbers',
                icon: Icons.format_list_numbered_outlined,
                title: '代码行号',
                subtitle: '代码块左侧显示行号',
                value: _prefs.codeLineNumbers,
                onChanged: (v) => unawaited(_prefs.setCodeLineNumbers(v)),
              ),
              SettingsSwitchTile(
                anchor: 'codeFold',
                icon: Icons.unfold_more_outlined,
                title: '长代码块折叠',
                subtitle: '超过阈值的代码块默认收起',
                value: _prefs.codeFoldEnabled,
                onChanged: (v) => unawaited(_prefs.setCodeFoldEnabled(v)),
              ),
              SettingsSliderTile(
                anchor: 'codeFoldThreshold',
                icon: Icons.unfold_more_outlined,
                title: '代码折叠阈值',
                subtitle: _prefs.codeFoldEnabled ? '超过行数后默认折叠' : '先开启长代码块折叠',
                valueLabel: '${_codeFoldThreshold.round()} 行',
                value: _codeFoldThreshold,
                min: 10,
                max: 200,
                divisions: 19,
                enabled: _prefs.codeFoldEnabled,
                onChanged: (v) => setState(() => _codeFoldThreshold = v),
                onChangeEnd: (v) =>
                    unawaited(_prefs.setCodeFoldThreshold(v.round())),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 排版实时预览卡：按当前草稿字号/行距/页边距渲染一段示例正文，
/// 拖动滑杆时同步刷新，用户不必回文章试效果。
class _TypographyPreview extends StatelessWidget {
  const _TypographyPreview({
    required this.fontSize,
    required this.lineHeight,
    required this.pageMargin,
    required this.fontFamily,
    required this.align,
    required this.paragraphSpacing,
    required this.paragraphIndent,
  });

  final double fontSize;
  final double lineHeight;
  final double pageMargin;
  final String fontFamily;
  final String align;
  final double paragraphSpacing;
  final double paragraphIndent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 12),
      padding: EdgeInsets.symmetric(horizontal: pageMargin, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '预览',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '这是一段示例正文。字号、行距、边距、字体与对齐会在这里实时生效，'
            '实际阅读效果与此一致。',
            textAlign: align == ReaderTextAlign.justify
                ? TextAlign.justify
                : TextAlign.left,
            style: TextStyle(
              fontSize: fontSize,
              height: lineHeight,
              fontFamily: switch (fontFamily) {
                ReaderFontFamily.serif => 'Georgia',
                ReaderFontFamily.sans => 'Helvetica',
                _ => null,
              },
              color: theme.colorScheme.onSurface,
            ),
          ),
          SizedBox(height: fontSize * paragraphSpacing),
          Padding(
            padding: EdgeInsets.only(left: fontSize * paragraphIndent),
            child: Text(
              '第二段用于预览段落间距与首行缩进，拖动上面的滑杆即可看到变化。',
              textAlign: align == ReaderTextAlign.justify
                  ? TextAlign.justify
                  : TextAlign.left,
              style: TextStyle(
                fontSize: fontSize,
                height: lineHeight,
                fontFamily: switch (fontFamily) {
                  ReaderFontFamily.serif => 'Georgia',
                  ReaderFontFamily.sans => 'Helvetica',
                  _ => null,
                },
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
