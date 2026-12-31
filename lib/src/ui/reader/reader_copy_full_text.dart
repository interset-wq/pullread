import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../i18n/app_strings.dart';
import '../../utils/markdown_plain_text.dart';

/// 复制全文的二级选择：Markdown 源码或纯文本，选后写入剪贴板并提示。
///
/// [raw] 为 null 或空（内容尚未加载）时提示后直接返回。
/// 两套渲染引擎（WebView / 原生）共用。
Future<void> copyFullTextWithChoice(BuildContext context, String? raw) async {
  final strings = context.strings;
  if (raw == null || raw.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings('reader.contentNotReady'))));
    return;
  }
  final choice = await showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(strings('reader.copyFull')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'md'),
          child: Text(strings('reader.markdownSource')),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, 'text'),
          child: Text(strings('reader.plainText')),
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
      content: Text(
        strings(
          choice == 'text' ? 'reader.copiedPlainText' : 'reader.copiedMarkdown',
        ),
      ),
    ),
  );
}
