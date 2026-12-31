import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';

String themeModeLabel(BuildContext context, ThemeMode mode) => switch (mode) {
  ThemeMode.system => context.s('theme.system'),
  ThemeMode.light => context.s('theme.light'),
  ThemeMode.dark => context.s('theme.dark'),
};

class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({
    required this.prefs,
    this.onSelected,
    this.tilePadding = EdgeInsets.zero,
    super.key,
  });

  final AppPrefs prefs;
  final ValueChanged<ThemeMode>? onSelected;

  /// 页面内与正文共用 16 dp 外边距时为 0；底部弹窗里需要自带左右留白。
  final EdgeInsetsGeometry tilePadding;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) => RadioGroup<ThemeMode>(
        groupValue: prefs.mode,
        onChanged: (mode) {
          if (mode == null) return;
          unawaited(prefs.setMode(mode));
          onSelected?.call(mode);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in [
              (
                ThemeMode.system,
                context.s('theme.system'),
                Icons.brightness_auto,
              ),
              (ThemeMode.light, context.s('theme.light'), Icons.light_mode),
              (ThemeMode.dark, context.s('theme.dark'), Icons.dark_mode),
            ])
              RadioListTile<ThemeMode>(
                value: entry.$1,
                contentPadding: tilePadding,
                title: Row(
                  children: [
                    Icon(entry.$3, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(entry.$2)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showThemeModeSheet(BuildContext context, AppPrefs prefs) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.s('theme.title')),
          ),
          ThemeModeSelector(
            prefs: prefs,
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            onSelected: (_) => Navigator.pop(sheetContext),
          ),
        ],
      ),
    ),
  );
}
