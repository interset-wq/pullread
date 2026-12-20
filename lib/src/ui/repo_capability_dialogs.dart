import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../git/repo_capabilities.dart';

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
    builder: (dialogContext) => AlertDialog(
      title: const Text('子模块未初始化'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '这个仓库声明了 ${paths.length} 个未下载的子模块。'
              'PullRead 的只读克隆不会初始化子模块，也不会联网获取它们，'
              '因此离线阅读只显示主仓库文件。',
            ),
            if (paths.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('未初始化的子模块：'),
              const SizedBox(height: 4),
              SelectableText(
                paths.join('\n'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
            if (urls.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('声明的远端：'),
              const SizedBox(height: 4),
              SelectableText(
                urls.join('\n'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              '处理方式：\n'
              '1. 如果子模块是独立的公开仓库，可在 PullRead 首页直接添加该仓库单独阅读。\n'
              '2. 需要完整目录结构时，请在电脑上初始化子模块后重新推送仓库：',
            ),
            const SizedBox(height: 6),
            const SelectableText(
              'git submodule update --init --recursive',
              style: TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 4),
            const SelectableText(
              'git clone --recurse-submodules <仓库地址>',
              style: TextStyle(fontFamily: 'monospace', fontSize: 12),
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
            ScaffoldMessenger.maybeOf(dialogContext)
                ?.showSnackBar(const SnackBar(content: Text('已复制初始化命令')));
          },
          child: const Text('复制命令'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}

/// Git LFS 说明：解释指针文件与获取真实内容的方法。
Future<void> showLfsGuidanceDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Git LFS 内容未下载'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '仓库启用了 Git LFS（filter=lfs）。PullRead 离线克隆只拿到约 130 字节的'
              '指针文件，不会下载大文件的真实内容。',
            ),
            const SizedBox(height: 12),
            const Text('阅读页和代码查看器会明确标出 LFS 指针文件，不会把指针误当成正文。'),
            const SizedBox(height: 12),
            const Text('如需查看真实文件，请在电脑上执行：'),
            const SizedBox(height: 6),
            const SelectableText(
              'git lfs install && git lfs pull',
              style: TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 12),
            const Text('若希望手机离线直接阅读，需要把大文件改为普通 Git 文件，或改用普通链接/图片引用。'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(
              const ClipboardData(text: 'git lfs install && git lfs pull'),
            );
            ScaffoldMessenger.maybeOf(dialogContext)
                ?.showSnackBar(const SnackBar(content: Text('已复制 LFS 命令')));
          },
          child: const Text('复制命令'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}
