import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../reader/reader_typography.dart';
import '../../theme/app_prefs.dart';
import 'adaptive_sheet.dart';

enum TypographyScope { global, repo, book }

/// 阅读页「排版」面板：字体族、对齐、段间距与首行缩进；支持全局默认与
/// 当前仓库/当前书的局部覆盖。改动即时写回并通过 [onChanged] 应用到页面。
Future<void> showReaderTypographySheet(
  BuildContext context, {
  required String repoRoot,
  String? bookKey,
  required VoidCallback onChanged,
}) {
  return showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    maxWidth: 560,
    builder: (_) => _ReaderTypographySheet(
      repoRoot: repoRoot,
      bookKey: bookKey,
      onChanged: onChanged,
    ),
  );
}

class _ReaderTypographySheet extends StatefulWidget {
  const _ReaderTypographySheet({
    required this.repoRoot,
    required this.bookKey,
    required this.onChanged,
  });

  final String repoRoot;
  final String? bookKey;
  final VoidCallback onChanged;

  @override
  State<_ReaderTypographySheet> createState() => _ReaderTypographySheetState();
}

class _ReaderTypographySheetState extends State<_ReaderTypographySheet> {
  late ReaderTypography _draft;
  late TypographyScope _scope;
  late ReaderTypography _global;
  late ReaderTypographyOverride _repoOverride;
  late ReaderTypographyOverride _bookOverride;

  AppPrefs? get _prefs => AppPrefs.instance;

  @override
  void initState() {
    super.initState();
    _scope = TypographyScope.global;
    _loadOverrides();
    _global = _prefs?.globalTypography ?? ReaderTypography.defaults;
    _draft = _resolve(_scope);
  }

  void _loadOverrides() {
    _repoOverride = ReaderTypographyStore.readRepo(widget.repoRoot);
    _bookOverride = widget.bookKey == null
        ? const ReaderTypographyOverride()
        : ReaderTypographyStore.readBook(widget.repoRoot, widget.bookKey!);
  }

  ReaderTypography _resolve(TypographyScope scope) {
    final global = _prefs?.globalTypography ?? _global;
    final repo = _repoOverride.apply(global);
    return switch (scope) {
      TypographyScope.global => global,
      TypographyScope.repo => repo,
      TypographyScope.book =>
        widget.bookKey == null ? repo : _bookOverride.apply(repo),
    };
  }

  void _refresh() {
    _global = _prefs?.globalTypography ?? _global;
    setState(() => _draft = _resolve(_scope));
    widget.onChanged();
  }

  void _switchScope(TypographyScope scope) {
    setState(() {
      _scope = scope;
      _draft = _resolve(scope);
    });
  }

  void _previewDraft(ReaderTypography next) {
    setState(() => _draft = next);
  }

  Future<void> _persist({
    String? fontFamily,
    String? align,
    double? paragraphSpacing,
    double? paragraphIndent,
  }) async {
    final prefs = _prefs;
    switch (_scope) {
      case TypographyScope.global:
        if (fontFamily != null) unawaited(prefs?.setBodyFont(fontFamily));
        if (align != null) unawaited(prefs?.setReaderTextAlign(align));
        if (paragraphSpacing != null) {
          unawaited(prefs?.setParagraphSpacing(paragraphSpacing));
        }
        if (paragraphIndent != null) {
          unawaited(prefs?.setParagraphIndent(paragraphIndent));
        }
        _refresh();
      case TypographyScope.repo:
        _repoOverride = ReaderTypographyOverride(
          fontFamily: fontFamily ?? _repoOverride.fontFamily,
          align: align ?? _repoOverride.align,
          paragraphSpacing: paragraphSpacing ?? _repoOverride.paragraphSpacing,
          paragraphIndent: paragraphIndent ?? _repoOverride.paragraphIndent,
        );
        ReaderTypographyStore.writeRepo(widget.repoRoot, _repoOverride);
        _refresh();
      case TypographyScope.book:
        final key = widget.bookKey;
        if (key == null) return;
        _bookOverride = ReaderTypographyOverride(
          fontFamily: fontFamily ?? _bookOverride.fontFamily,
          align: align ?? _bookOverride.align,
          paragraphSpacing: paragraphSpacing ?? _bookOverride.paragraphSpacing,
          paragraphIndent: paragraphIndent ?? _bookOverride.paragraphIndent,
        );
        ReaderTypographyStore.writeBook(widget.repoRoot, key, _bookOverride);
        _refresh();
    }
  }

  Future<void> _resetScope() async {
    final prefs = _prefs;
    switch (_scope) {
      case TypographyScope.global:
        await prefs?.setBodyFont(ReaderFontFamily.system);
        await prefs?.setReaderTextAlign(ReaderTextAlign.left);
        await prefs?.setParagraphSpacing(0.9);
        await prefs?.setParagraphIndent(0);
        _refresh();
      case TypographyScope.repo:
        _repoOverride = const ReaderTypographyOverride();
        ReaderTypographyStore.writeRepo(widget.repoRoot, _repoOverride);
        _refresh();
      case TypographyScope.book:
        final key = widget.bookKey;
        if (key == null) return;
        _bookOverride = const ReaderTypographyOverride();
        ReaderTypographyStore.writeBook(widget.repoRoot, key, _bookOverride);
        _refresh();
    }
  }

  bool get _canReset {
    if (_scope == TypographyScope.repo) return !_repoOverride.isEmpty;
    if (_scope == TypographyScope.book) return !_bookOverride.isEmpty;
    return _draft.fontFamily != ReaderTypography.defaults.fontFamily ||
        _draft.align != ReaderTypography.defaults.align ||
        (_draft.paragraphSpacing - 0.9).abs() > 0.001 ||
        _draft.paragraphIndent.abs() > 0.001;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings('reader.typography'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: _canReset ? _resetScope : null,
                    child: Text(strings('settings.common.reset')),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SegmentedButton<TypographyScope>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: TypographyScope.global,
                    label: Text(strings('reader.typography.scopeGlobal')),
                  ),
                  ButtonSegment(
                    value: TypographyScope.repo,
                    label: Text(strings('reader.typography.scopeRepo')),
                  ),
                  if (widget.bookKey != null)
                    ButtonSegment(
                      value: TypographyScope.book,
                      label: Text(strings('reader.typography.scopeBook')),
                    ),
                ],
                selected: {_scope},
                onSelectionChanged: (s) => _switchScope(s.first),
              ),
              const SizedBox(height: 6),
              Text(
                _scope == TypographyScope.global
                    ? strings('reader.typography.scopeGlobalHelp')
                    : strings('reader.typography.scopeOverrideHelp'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              _TypographyCard(typography: _draft),
              const SizedBox(height: 14),
              Text(
                strings('settings.reading.bodyFont.title'),
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final key in ReaderFontFamily.keys)
                    ButtonSegment(
                      value: key,
                      label: Text(strings(ReaderFontFamily.labelKey(key))),
                    ),
                ],
                selected: {_draft.fontFamily},
                onSelectionChanged: (s) {
                  final value = s.first;
                  setState(() => _draft = _draft.copyWith(fontFamily: value));
                  unawaited(_persist(fontFamily: value));
                },
              ),
              const SizedBox(height: 14),
              Text(
                strings('settings.reading.align.title'),
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final key in ReaderTextAlign.keys)
                    ButtonSegment(
                      value: key,
                      label: Text(strings(ReaderTextAlign.labelKey(key))),
                    ),
                ],
                selected: {_draft.align},
                onSelectionChanged: (s) {
                  final value = s.first;
                  setState(() => _draft = _draft.copyWith(align: value));
                  unawaited(_persist(align: value));
                },
              ),
              const SizedBox(height: 8),
              _LabeledSlider(
                label: strings('settings.reading.paragraphSpacing.title'),
                valueLabel: '${_draft.paragraphSpacing.toStringAsFixed(2)} em',
                value: _draft.paragraphSpacing,
                min: 0.4,
                max: 1.8,
                divisions: 14,
                onChanged: (v) =>
                    _previewDraft(_draft.copyWith(paragraphSpacing: v)),
                onChangeEnd: (v) => unawaited(_persist(paragraphSpacing: v)),
              ),
              _LabeledSlider(
                label: strings('settings.reading.paragraphIndent.title'),
                valueLabel: '${_draft.paragraphIndent.toStringAsFixed(2)} em',
                value: _draft.paragraphIndent,
                min: 0,
                max: 2.5,
                divisions: 10,
                onChanged: (v) =>
                    _previewDraft(_draft.copyWith(paragraphIndent: v)),
                onChangeEnd: (v) => unawaited(_persist(paragraphIndent: v)),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings('reader.done')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
            Text(
              valueLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}

class _TypographyCard extends StatelessWidget {
  const _TypographyCard({required this.typography});

  final ReaderTypography typography;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final fontFamily = switch (typography.fontFamily) {
      ReaderFontFamily.serif => 'Georgia',
      ReaderFontFamily.sans => 'Helvetica',
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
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
          const SizedBox(height: 4),
          Text(
            strings('reader.typography.previewText'),
            textAlign: typography.align == ReaderTextAlign.justify
                ? TextAlign.justify
                : TextAlign.left,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 15,
              height: 1.65,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
