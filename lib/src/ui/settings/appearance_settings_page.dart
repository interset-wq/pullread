import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';
import '../tap_feedback.dart';
import 'settings_components.dart';
import 'theme_mode_selector.dart';

const Map<String, String> kAppIconLabelKeys = {
  'book': 'settings.appearance.icon.book',
  'page': 'settings.appearance.icon.page',
  'arrow': 'settings.appearance.icon.arrow',
  'converge': 'settings.appearance.icon.converge',
  'tray': 'settings.appearance.icon.tray',
};

const Map<String, String> kPaperLightLabelKeys = {
  'white': 'settings.appearance.paper.white',
  'sepia': 'settings.appearance.paper.sepia',
};

const Map<String, String> kPaperDarkLabelKeys = {
  'soft': 'settings.appearance.paper.soft',
  'black': 'settings.appearance.paper.black',
};

class PaperColorSelector extends StatelessWidget {
  const PaperColorSelector({required this.prefs, super.key});

  final AppPrefs prefs;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RadioGroup<String>(
            groupValue: prefs.paperLight,
            onChanged: (v) {
              if (v != null) unawaited(prefs.setPaperLight(v));
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in kPaperLightLabelKeys.entries)
                  RadioListTile<String>(
                    value: entry.key,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings(
                        'settings.appearance.paperLightItem',
                        args: {'name': strings(entry.value)},
                      ),
                    ),
                  ),
              ],
            ),
          ),
          RadioGroup<String>(
            groupValue: prefs.paperDark,
            onChanged: (v) {
              if (v != null) unawaited(prefs.setPaperDark(v));
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in kPaperDarkLabelKeys.entries)
                  RadioListTile<String>(
                    value: entry.key,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings(
                        'settings.appearance.paperDarkItem',
                        args: {'name': strings(entry.value)},
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AppearanceSettingsPage extends StatelessWidget {
  const AppearanceSettingsPage({required this.prefs, this.focus, super.key});

  final AppPrefs prefs;

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  Future<void> _reset() async {
    await prefs.setMode(ThemeMode.system);
    await prefs.setAppIcon('book');
    await prefs.setTapFeedback(true);
    await prefs.setShowBooksTab(true);
  }

  @override
  Widget build(BuildContext context) {
    final isAndroid = Platform.isAndroid;
    final strings = context.s;
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) => SettingsSubpage(
        title: strings('settings.appearance.title'),
        onReset: _reset,
        focus: focus,
        children: [
          SettingsSection(
            title: strings('theme.title'),
            children: [
              SettingsAnchor(
                id: 'theme',
                child: ThemeModeSelector(prefs: prefs),
              ),
            ],
          ),
          SettingsSection(
            title: strings('settings.appearance.paperSection'),
            help: strings('settings.appearance.paperHelp'),
            children: [
              SettingsAnchor(
                id: 'readingPaper',
                child: PaperColorSelector(prefs: prefs),
              ),
            ],
          ),
          if (isAndroid)
            SettingsSection(
              title: strings('settings.appearance.iconSection'),
              help: strings('settings.appearance.iconHelp'),
              children: [
                SettingsAnchor(
                  id: 'appIcon',
                  child: _IconGrid(prefs: prefs),
                ),
              ],
            ),
          SettingsSection(
            title: strings('settings.appearance.navigationSection'),
            children: [
              SettingsSwitchTile(
                anchor: 'showBooksTab',
                icon: Icons.tab_outlined,
                title: strings('settings.appearance.showBooksTab.title'),
                subtitle: strings('settings.appearance.showBooksTab.subtitle'),
                value: prefs.showBooksTab,
                onChanged: (v) => unawaited(prefs.setShowBooksTab(v)),
                help: strings('settings.appearance.showBooksTab.help'),
              ),
            ],
          ),
          SettingsSection(
            title: strings('settings.appearance.interactionSection'),
            help: strings('settings.appearance.interactionHelp'),
            children: [
              SettingsSwitchTile(
                anchor: 'tapFeedback',
                icon: Icons.vibration_outlined,
                title: strings('settings.appearance.tapFeedback.title'),
                subtitle: strings('settings.appearance.tapFeedback.subtitle'),
                value: prefs.tapFeedback,
                onChanged: (v) {
                  unawaited(prefs.setTapFeedback(v));
                  if (v) TapFeedback.fire();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid({required this.prefs});

  final AppPrefs prefs;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 560 ? 5 : 3;
          return GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: columns,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
            children: [
              for (final entry in kAppIconLabelKeys.entries)
                _IconOption(
                  label: context.s(entry.value),
                  asset: 'assets/icons/icon_${entry.key}.png',
                  selected: prefs.appIcon == entry.key,
                  onTap: () => unawaited(prefs.setAppIcon(entry.key)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _IconOption extends StatelessWidget {
  const _IconOption({
    required this.label,
    required this.asset,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String asset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(asset, width: 64, height: 64),
                ),
              ),
              if (selected)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check,
                      size: 14,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
