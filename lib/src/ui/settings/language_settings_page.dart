import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/app_locale.dart';
import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';
import 'settings_components.dart';

/// Settings → Language: follow the system locale (default) or choose
/// English / Simplified Chinese.
class LanguageSettingsPage extends StatelessWidget {
  const LanguageSettingsPage({required this.prefs, super.key});

  final AppPrefs prefs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) => SettingsSubpage(
        title: context.s('language.title'),
        children: [
          SettingsSection(
            children: [
              RadioGroup<AppLanguage>(
                groupValue: prefs.appLanguage,
                onChanged: (value) {
                  if (value != null) unawaited(prefs.setAppLanguage(value));
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final language in AppLanguage.values)
                      RadioListTile<AppLanguage>(
                        value: language,
                        title: Text(context.s(language.labelKey)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              context.s('language.note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
