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
    final strings = context.s;
    return AnimatedBuilder(
      animation: _prefs,
      builder: (context, _) => SettingsSubpage(
        title: strings('settings.readingDisplay.title'),
        onReset: _reset,
        focus: widget.focus,
        children: [
          SettingsSection(
            title: strings('settings.reading.typographySection'),
            help: strings('settings.reading.typographyHelp'),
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
                title: strings('settings.reading.fontSize.title'),
                subtitle: strings('settings.reading.fontSize.subtitle'),
                valueLabel:
                    '${AppPrefs.kReadingFontSizes[_fontIndex].toStringAsFixed(0)} dp',
                value: _fontIndex.toDouble(),
                min: 0,
                max: (AppPrefs.kReadingFontSizes.length - 1).toDouble(),
                divisions: AppPrefs.kReadingFontSizes.length - 1,
                onChanged: (v) => setState(() => _fontIndex = v.round()),
                onChangeEnd: (v) =>
                    unawaited(_prefs.setReadingFontIndex(v.round())),
                help: strings(
                  'settings.reading.fontSize.help',
                  args: {'count': AppPrefs.kReadingFontSizes.length},
                ),
              ),
              SettingsSliderTile(
                anchor: 'lineHeight',
                icon: Icons.format_line_spacing_outlined,
                title: strings('settings.reading.lineHeight.title'),
                subtitle: strings('settings.reading.lineHeight.subtitle'),
                valueLabel: _lineHeight.toStringAsFixed(2),
                value: _lineHeight,
                min: 1.4,
                max: 2.2,
                divisions: 16,
                onChanged: (v) => setState(() => _lineHeight = v),
                onChangeEnd: (v) => unawaited(_prefs.setLineHeight(v)),
                help: strings('settings.reading.lineHeight.help'),
              ),
              SettingsSliderTile(
                anchor: 'pageMargin',
                icon: Icons.settings_overscan_outlined,
                title: strings('settings.reading.pageMargin.title'),
                subtitle: strings('settings.reading.pageMargin.subtitle'),
                valueLabel: '${_pageMargin.round()} dp',
                value: _pageMargin,
                min: 8,
                max: 32,
                divisions: 12,
                onChanged: (v) => setState(() => _pageMargin = v),
                onChangeEnd: (v) => unawaited(_prefs.setPageMargin(v)),
                help: strings('settings.reading.pageMargin.help'),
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
                          Expanded(
                            child: Text(
                              strings('settings.reading.bodyFont.title'),
                            ),
                          ),
                          SettingsHelpButton(
                            title: strings('settings.reading.bodyFont.title'),
                            message: strings('settings.reading.bodyFont.help'),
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
                                label: Text(
                                  strings(ReaderFontFamily.labelKey(key)),
                                ),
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
                          Expanded(
                            child: Text(
                              strings('settings.reading.align.title'),
                            ),
                          ),
                          SettingsHelpButton(
                            title: strings('settings.reading.align.title'),
                            message: strings('settings.reading.align.help'),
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
                                label: Text(
                                  strings(ReaderTextAlign.labelKey(key)),
                                ),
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
                title: strings('settings.reading.paragraphSpacing.title'),
                subtitle: strings('settings.reading.paragraphSpacing.subtitle'),
                valueLabel: '${_paragraphSpacing.toStringAsFixed(2)} em',
                value: _paragraphSpacing,
                min: 0.4,
                max: 1.8,
                divisions: 14,
                onChanged: (v) => setState(() => _paragraphSpacing = v),
                onChangeEnd: (v) => unawaited(_prefs.setParagraphSpacing(v)),
                help: strings('settings.reading.paragraphSpacing.help'),
              ),
              SettingsSliderTile(
                anchor: 'paragraphIndent',
                icon: Icons.format_indent_increase_outlined,
                title: strings('settings.reading.paragraphIndent.title'),
                subtitle: strings('settings.reading.paragraphIndent.subtitle'),
                valueLabel: '${_paragraphIndent.toStringAsFixed(2)} em',
                value: _paragraphIndent,
                min: 0,
                max: 2.5,
                divisions: 10,
                onChanged: (v) => setState(() => _paragraphIndent = v),
                onChangeEnd: (v) => unawaited(_prefs.setParagraphIndent(v)),
                help: strings('settings.reading.paragraphIndent.help'),
              ),
              SettingsSliderTile(
                anchor: 'textScaleMultiplier',
                icon: Icons.zoom_in_outlined,
                title: strings('settings.reading.textScale.title'),
                subtitle: strings('settings.reading.textScale.subtitle'),
                valueLabel: '${_textScaleMultiplier.toStringAsFixed(2)}×',
                value: _textScaleMultiplier,
                min: 0.8,
                max: 1.6,
                divisions: 8,
                onChanged: (v) => setState(() => _textScaleMultiplier = v),
                onChangeEnd: (v) => unawaited(_prefs.setTextScaleMultiplier(v)),
                help: strings('settings.reading.textScale.help'),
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
                          segments: [
                            ButtonSegment(
                              value: AppPrefs.kReaderEngineWeb,
                              label: Text(
                                strings('settings.reading.engineWeb'),
                              ),
                            ),
                            ButtonSegment(
                              value: AppPrefs.kReaderEngineNative,
                              label: Text(
                                strings('settings.reading.engineNative'),
                              ),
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
            title: strings('settings.reading.behaviorSection'),
            children: [
              SettingsSwitchTile(
                anchor: 'keepScreenOn',
                icon: Icons.screen_lock_portrait_outlined,
                title: strings('settings.reading.keepScreenOn.title'),
                subtitle: strings('settings.reading.keepScreenOn.subtitle'),
                value: _prefs.keepScreenOn,
                onChanged: (v) => unawaited(_prefs.setKeepScreenOn(v)),
              ),
              SettingsSwitchTile(
                anchor: 'tocNumbering',
                icon: Icons.format_list_numbered_outlined,
                title: strings('settings.reading.tocNumbering.title'),
                subtitle: strings('settings.reading.tocNumbering.subtitle'),
                value: _prefs.tocNumbering,
                onChanged: (v) => unawaited(_prefs.setTocNumbering(v)),
              ),
              SettingsSwitchTile(
                anchor: 'swipePaging',
                icon: Icons.swipe_outlined,
                title: strings('settings.reading.swipePaging.title'),
                subtitle: strings('settings.reading.swipePaging.subtitle'),
                value: _prefs.swipePaging,
                onChanged: (v) => unawaited(_prefs.setSwipePaging(v)),
                help: strings('settings.reading.swipePaging.help'),
              ),
              SettingsSwitchTile(
                anchor: 'wideTable',
                icon: Icons.table_rows_outlined,
                title: strings('settings.reading.wideTable.title'),
                subtitle: strings('settings.reading.wideTable.subtitle'),
                value: _prefs.wideTable,
                onChanged: (v) => unawaited(_prefs.setWideTable(v)),
                help: strings('settings.reading.wideTable.help'),
              ),
              SettingsSwitchTile(
                anchor: 'detailsExpanded',
                icon: Icons.subject_outlined,
                title: strings('settings.reading.detailsExpanded.title'),
                subtitle: strings('settings.reading.detailsExpanded.subtitle'),
                value: _prefs.detailsExpanded,
                onChanged: (v) => unawaited(_prefs.setDetailsExpanded(v)),
              ),
              SettingsSwitchTile(
                anchor: 'obsidianCompat',
                icon: Icons.link_outlined,
                title: strings('settings.reading.obsidian.title'),
                subtitle: strings('settings.reading.obsidian.subtitle'),
                value: _prefs.obsidianCompat,
                onChanged: (v) => unawaited(_prefs.setObsidianCompat(v)),
                help: strings('settings.reading.obsidian.help'),
              ),
            ],
          ),
          SettingsSection(
            title: strings('settings.reading.codeSection'),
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
                          Expanded(
                            child: Text(
                              strings('settings.reading.codeFont.title'),
                            ),
                          ),
                          SettingsHelpButton(
                            title: strings('settings.reading.codeFont.title'),
                            message: strings('settings.reading.codeFont.help'),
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
                title: strings('settings.reading.codeLineNumbers.title'),
                subtitle: strings('settings.reading.codeLineNumbers.subtitle'),
                value: _prefs.codeLineNumbers,
                onChanged: (v) => unawaited(_prefs.setCodeLineNumbers(v)),
              ),
              SettingsSwitchTile(
                anchor: 'codeFold',
                icon: Icons.unfold_more_outlined,
                title: strings('settings.reading.codeFold.title'),
                subtitle: strings('settings.reading.codeFold.subtitle'),
                value: _prefs.codeFoldEnabled,
                onChanged: (v) => unawaited(_prefs.setCodeFoldEnabled(v)),
              ),
              SettingsSliderTile(
                anchor: 'codeFoldThreshold',
                icon: Icons.unfold_more_outlined,
                title: strings('settings.reading.codeFoldThreshold.title'),
                subtitle: _prefs.codeFoldEnabled
                    ? strings('settings.reading.codeFoldThreshold.subtitleOn')
                    : strings('settings.reading.codeFoldThreshold.subtitleOff'),
                valueLabel: strings(
                  'settings.reading.codeFoldThreshold.value',
                  args: {'count': _codeFoldThreshold.round()},
                ),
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
    final strings = context.s;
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
            strings('settings.reading.preview'),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings('settings.reading.previewText1'),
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
              strings('settings.reading.previewText2'),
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
