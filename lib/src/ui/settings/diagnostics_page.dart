import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../diagnostics/app_log.dart';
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
    setState(() => _busy = true);
    try {
      final file = await AppLog.instance.exportFile();
      if (!mounted) return;
      if (file == null) {
        _snack('无法生成日志文件');
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/plain')],
          subject: 'PullRead 诊断日志',
          text: 'PullRead 诊断日志',
        ),
      );
    } on Object catch (e) {
      AppLog.instance.warn('diagnostics', '分享日志失败', details: '$e');
      if (mounted) _snack('分享失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: AppLog.instance.exportText()));
    if (mounted) _snack('已复制诊断日志');
  }

  Future<void> _clear() async {
    if (AppLog.instance.count == 0) return;
    final ok = await confirmDestructiveAction(
      context,
      title: '清空诊断日志',
      message: '将删除本机保存的全部诊断日志，此操作不可撤销。',
    );
    if (!ok) return;
    await AppLog.instance.clear();
    if (mounted) _snack('已清空诊断日志');
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(centerTitle: true, title: const Text('诊断日志')),
      body: ListenableBuilder(
        listenable: AppLog.instance,
        builder: (context, _) {
          final entries = AppLog.instance.entries;
          final preview = entries.reversed
              .map((entry) => entry.format())
              .join('\n\n');
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '日志只保存在本机，只有你主动分享时才会离开设备；'
                      '常见的 token、密码与 URL 凭据会自动脱敏。',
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
                          label: const Text('分享日志'),
                        ),
                        OutlinedButton.icon(
                          onPressed: entries.isEmpty ? null : _copy,
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          label: const Text('复制'),
                        ),
                        TextButton.icon(
                          onPressed: entries.isEmpty ? null : _clear,
                          icon: const Icon(
                            Icons.delete_sweep_outlined,
                            size: 18,
                          ),
                          label: const Text('清空'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${entries.length} / ${AppLog.maxEntries} 条'
                      '${entries.isEmpty ? '' : ' · 最新在前'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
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
                                  '暂无日志',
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
