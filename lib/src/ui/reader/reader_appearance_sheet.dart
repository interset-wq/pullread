import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';
import 'adaptive_sheet.dart';

/// Quick reading appearance sheet shared by note and book readers:
/// theme, font size, line height and page margin. Changes persist through
/// [AppPrefs] and immediately notify the reader via [onChanged].
Future<void> showReaderAppearanceSheet(
  BuildContext context, {
  required VoidCallback onChanged,
  VoidCallback? onOpenTypography,
}) async {
  final prefs = AppPrefs.instance;
  if (prefs == null) return;
  await showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    maxWidth: 560,
    builder: (sheetContext) => _ReaderAppearanceSheet(
      prefs: prefs,
      onChanged: onChanged,
      onOpenTypography: onOpenTypography,
    ),
  );
}

class _ReaderAppearanceSheet extends StatelessWidget {
  const _ReaderAppearanceSheet({
    required this.prefs,
    required this.onChanged,
    required this.onOpenTypography,
  });

  final AppPrefs prefs;
  final VoidCallback onChanged;
  final VoidCallback? onOpenTypography;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) {
        final theme = Theme.of(context);
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        final fontIndex = prefs.readingFontIndex;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.86,
            ),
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
                          context.s('reader.appearance'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(context.s('reader.done')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.s('reader.appearanceTheme'),
                    style: theme.textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(context.s('theme.system')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(context.s('theme.light')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(context.s('theme.dark')),
                      ),
                    ],
                    selected: {prefs.mode},
                    onSelectionChanged: (selection) {
                      unawaited(prefs.setMode(selection.first));
                      onChanged();
                    },
                  ),
                  const SizedBox(height: 14),
                  _AppearanceSlider(
                    label: context.s('reader.appearanceFontSize'),
                    valueLabel:
                        '${AppPrefs.kReadingFontSizes[fontIndex].toStringAsFixed(0)} dp',
                    value: fontIndex.toDouble(),
                    min: 0,
                    max: (AppPrefs.kReadingFontSizes.length - 1).toDouble(),
                    divisions: AppPrefs.kReadingFontSizes.length - 1,
                    onChanged: (v) {
                      unawaited(prefs.setReadingFontIndex(v.round()));
                      onChanged();
                    },
                  ),
                  _AppearanceSlider(
                    label: context.s('reader.appearanceLineHeight'),
                    valueLabel: prefs.lineHeight.toStringAsFixed(2),
                    value: prefs.lineHeight,
                    min: 1.4,
                    max: 2.2,
                    divisions: 16,
                    onChanged: (v) {
                      unawaited(prefs.setLineHeight(v));
                      onChanged();
                    },
                  ),
                  _AppearanceSlider(
                    label: context.s('reader.appearanceMargin'),
                    valueLabel: '${prefs.pageMargin.round()} dp',
                    value: prefs.pageMargin,
                    min: 8,
                    max: 32,
                    divisions: 12,
                    onChanged: (v) {
                      unawaited(prefs.setPageMargin(v));
                      onChanged();
                    },
                  ),
                  if (onOpenTypography != null) ...[
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        onOpenTypography!();
                      },
                      icon: const Icon(Icons.text_format),
                      label: Text(context.s('reader.appearanceMore')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AppearanceSlider extends StatelessWidget {
  const _AppearanceSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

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
        ),
      ],
    );
  }
}
