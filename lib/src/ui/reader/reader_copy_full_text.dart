import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/markdown_plain_text.dart';

/// 复制全文的二级选择：Markdown 源码或纯文本，选后写入剪贴板并提示。
///
/// [raw] 为 null 或空（内容尚未加载）时提示后直接返回。
/// 两套渲染引擎（WebView / 原生）共用。
Future<void> copyFullTextWithChoice(BuildContext context, String? raw) async {
  if (raw == null || raw.isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('内容尚未加载完成')));
    return;
  }
  final choice = await showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('复制全文'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'md'),
          child: const Text('Markdown 源码'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'text'),
          child: const Text('纯文本'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  final text = choice == 'text' ? markdownToPlainText(raw) : raw;
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(choice == 'text' ? '已复制全文（纯文本）' : '已复制全文（Markdown）'),
    ),
  );
}
