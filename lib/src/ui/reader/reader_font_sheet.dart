import 'package:flutter/material.dart';

import '../../i18n/app_strings.dart';
import '../../theme/app_prefs.dart';

/// 阅读字号选择表单：两套渲染引擎（WebView / 原生）共用的字号设置入口。
///
/// 选择后立即写回 [AppPrefs]，引擎相关的后续处理（WebView 调 setFontSize、
/// 原生重建渲染配置）通过 [onSelected] 回调完成。
Future<void> showReadingFontSheet(
  BuildContext context, {
  required ValueChanged<int> onSelected,
}) async {
  final prefs = AppPrefs.instance;
  if (prefs == null) return;
  final selected = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.s('reader.fontSize')),
          ),
          for (var i = 0; i < AppPrefs.kReadingFontSizes.length; i++)
            ListTile(
              title: Text(
                '${AppPrefs.kReadingFontSizes[i].toStringAsFixed(0)} dp',
              ),
              trailing: i == prefs.readingFontIndex
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(sheet, i),
            ),
        ],
      ),
    ),
  );
  if (selected == null) return;
  await prefs.setReadingFontIndex(selected);
  onSelected(selected);
}
