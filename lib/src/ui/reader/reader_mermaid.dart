import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

import '../image_actions.dart';
import '../../i18n/app_strings.dart';

/// mermaid 图表的保存/分享菜单。抓图在用户选好动作后才做，避免每次
/// 长按都渲染一遍 PNG。
Future<void> showMermaidExport(
  BuildContext context,
  GlobalKey captureKey,
) async {
  final strings = context.strings;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: Text(strings('imageActions.saveToGallery')),
            onTap: () => Navigator.pop(sheet, 'save'),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: Text(strings('imageActions.share')),
            onTap: () => Navigator.pop(sheet, 'share'),
          ),
        ],
      ),
    ),
  );
  if (action == null) return;

  final bytes = await captureRepaintBoundaryPng(captureKey);
  if (bytes == null) {
    messenger?.showSnackBar(
      SnackBar(content: Text(strings('reader.mermaidExportFailed'))),
    );
    return;
  }
  final name = 'mermaid-${DateTime.now().millisecondsSinceEpoch}';
  if (action == 'save') {
    final outcome = await saveImageBytesToGallery(bytes, name: name);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(gallerySaveOutcomeMessage(outcome, strings)),
        action: outcome == GallerySaveOutcome.denied
            ? SnackBarAction(
                label: strings('imageActions.openSettings'),
                onPressed: () => AppSettings.openAppSettings(),
              )
            : null,
      ),
    );
    return;
  }
  try {
    await shareImageBytes(bytes, name: name, extension: '.png');
  } on Object catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(strings('imageActions.shareFailed', args: {'error': e})),
      ),
    );
  }
}

/// mermaid 全屏查看：MermaidView 自带 pan/zoom/复位/全屏对话框。
void openMermaidFullscreen(BuildContext context, String code) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => MermaidFullscreenPage(code: code)),
  );
}

/// mermaid 全屏查看页。
class MermaidFullscreenPage extends StatefulWidget {
  const MermaidFullscreenPage({required this.code, super.key});

  final String code;

  @override
  State<MermaidFullscreenPage> createState() => _MermaidFullscreenPageState();
}

class _MermaidFullscreenPageState extends State<MermaidFullscreenPage> {
  final _captureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.s('reader.mermaidTitle')),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: context.s('reader.mermaidSaveShare'),
            onPressed: () => showMermaidExport(context, _captureKey),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: RepaintBoundary(
            key: _captureKey,
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: MermaidView(
                source: widget.code,
                theme: MaterialMermaidTheme.fromTheme(theme),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
