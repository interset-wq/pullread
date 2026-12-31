import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../diagnostics/app_log.dart';
import '../../i18n/app_strings.dart';
import 'settings_components.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    final strings = context.s;
    setState(() => _busy = true);
    try {
      final file = await AppLog.instance.exportFile();
      if (!mounted) return;
      if (file == null) {
        _snack(strings('settings.diagnostics.exportFailed'));
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/plain')],
          subject: strings('settings.diagnostics.shareSubject'),
          text: strings('settings.diagnostics.shareText'),
        ),
      );
    } on Object catch (e) {
      AppLog.instance.warn('diagnostics', 'sharing logs failed', details: '$e');
      if (mounted) {
        _snack(strings('settings.diagnostics.shareFailed', args: {'error': e}));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    final strings = context.s;
    await Clipboard.setData(ClipboardData(text: AppLog.instance.exportText()));
    if (mounted) _snack(strings('settings.diagnostics.copied'));
  }

  Future<void> _clear() async {
    if (AppLog.instance.count == 0) return;
    final strings = context.s;
    final ok = await confirmDestructiveAction(
      context,
      title: strings('settings.diagnostics.clearTitle'),
      message: strings('settings.diagnostics.clearBody'),
    );
    if (!ok) return;
    await AppLog.instance.clear();
    if (mounted) _snack(strings('settings.diagnostics.cleared'));
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(strings('settings.diagnostics.title')),
      ),
      body: ListenableBuilder(
        listenable: AppLog.instance,
        builder: (context, _) {
          final entries = AppLog.instance.entries;
          final preview = entries.reversed
              .map((entry) => entry.format())
              .join('\n\n');
          final previewHeight = (MediaQuery.sizeOf(context).height * 0.5).clamp(
            240.0,
            520.0,
          );
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      strings('settings.diagnostics.privacy'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _share,
                          icon: const Icon(Icons.ios_share_outlined, size: 18),
                          label: Text(strings('settings.diagnostics.share')),
                        ),
                        OutlinedButton.icon(
                          onPressed: entries.isEmpty ? null : _copy,
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          label: Text(strings('common.copy')),
                        ),
                        TextButton.icon(
                          onPressed: entries.isEmpty ? null : _clear,
                          icon: const Icon(
                            Icons.delete_sweep_outlined,
                            size: 18,
                          ),
                          label: Text(strings('settings.diagnostics.clear')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${strings('settings.diagnostics.count', args: {'count': entries.length, 'max': AppLog.maxEntries})}${entries.isEmpty ? '' : ' · ${strings('settings.diagnostics.latestFirst')}'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: previewHeight,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: entries.isEmpty
                            ? Center(
                                child: Text(
                                  strings('settings.diagnostics.empty'),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : Scrollbar(
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    preview,
                                    style: const TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontFamilyFallback: ['monospace'],
                                      fontSize: 11.5,
                                      height: 1.45,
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
        },
      ),
    );
  }
}
