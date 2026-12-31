import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../git/repo_capabilities.dart';
import '../i18n/app_strings.dart';

/// 未初始化子模块的离线处理说明：不执行 git 命令，只给出可操作指引。
Future<void> showSubmoduleGuidanceDialog(
  BuildContext context,
  RepoCapabilities caps,
) {
  final paths = caps.uninitializedSubmodules;
  final urls = <String>[
    for (final sub in caps.submodules)
      if (paths.contains(sub.path) && (sub.url ?? '').isNotEmpty)
        '${sub.path} → ${sub.url}',
  ];
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final strings = dialogContext.strings;
      return AlertDialog(
        title: Text(strings('repo.submoduleDialogTitle')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings(
                  'repo.submoduleDialogBody',
                  args: {'count': paths.length},
                ),
              ),
              if (paths.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(strings('repo.submoduleListLabel')),
                const SizedBox(height: 4),
                SelectableText(
                  paths.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
              if (urls.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(strings('repo.submoduleRemotesLabel')),
                const SizedBox(height: 4),
                SelectableText(
                  urls.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              Text(strings('repo.submoduleHowTo')),
              const SizedBox(height: 6),
              const SelectableText(
                'git submodule update --init --recursive',
                style: TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: 4),
              SelectableText(
                strings('repo.submoduleCloneCommand'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(
                const ClipboardData(
                  text: 'git submodule update --init --recursive',
                ),
              );
              ScaffoldMessenger.maybeOf(dialogContext)?.showSnackBar(
                SnackBar(
                  content: Text(strings('repo.clipboardSubmoduleCopied')),
                ),
              );
            },
            child: Text(strings('repo.copyCommand')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings('repo.gotIt')),
          ),
        ],
      );
    },
  );
}

/// Git LFS 说明：解释指针文件与获取真实内容的方法。
Future<void> showLfsGuidanceDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final strings = dialogContext.strings;
      return AlertDialog(
        title: Text(strings('repo.lfsDialogTitle')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings('repo.lfsDialogBody')),
              const SizedBox(height: 12),
              Text(strings('repo.lfsDialogNote')),
              const SizedBox(height: 12),
              Text(strings('repo.lfsDialogRun')),
              const SizedBox(height: 6),
              const SelectableText(
                'git lfs install && git lfs pull',
                style: TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: 12),
              Text(strings('repo.lfsDialogOffline')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(
                const ClipboardData(text: 'git lfs install && git lfs pull'),
              );
              ScaffoldMessenger.maybeOf(dialogContext)?.showSnackBar(
                SnackBar(content: Text(strings('repo.clipboardLfsCopied'))),
              );
            },
            child: Text(strings('repo.copyCommand')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings('repo.gotIt')),
          ),
        ],
      );
    },
  );
}
