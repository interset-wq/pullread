import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/reader/web_reader_labels.dart';

void main() {
  test('every reader.js UI label is mapped to a bilingual AppStrings key', () {
    final script = [
      File('assets/reader/reader.js').readAsStringSync(),
      File('assets/reader/viewer/viewer.js').readAsStringSync(),
    ].join('\n');
    final referenced = <String>{};
    final pattern = RegExp(r"""ui(?:Label|Format)\(\s*'([^']+)'""");
    for (final match in pattern.allMatches(script)) {
      referenced.add(match.group(1)!);
    }
    expect(
      referenced,
      containsAll(['viewerLoading', 'viewerPage', 'viewerError']),
    );
    final unmapped = referenced
        .where((key) => !webReaderUiLabelKeys.containsKey(key))
        .toList();
    expect(unmapped, isEmpty);

    for (final entry in webReaderUiLabelKeys.entries) {
      expect(
        AppStrings.enValues.containsKey(entry.value),
        isTrue,
        reason: 'missing English key ${entry.value}',
      );
      expect(
        AppStrings.zhValues.containsKey(entry.value),
        isTrue,
        reason: 'missing Chinese key ${entry.value}',
      );
    }
  });

  test('web reader labels and language follow both locales', () {
    final en = webReaderUiLabels(AppStrings.en);
    final zh = webReaderUiLabels(AppStrings.zh);
    expect(en.keys.toSet(), zh.keys.toSet());
    expect(en['loading'], 'Rendering…');
    expect(zh['loading'], '正在渲染…');
    expect(en['footnoteLabel'], 'Footnotes');
    expect(zh['footnoteLabel'], '脚注');
    expect(en['selectionActionLabel'], '{action} selection');
    expect(zh['selectionActionLabel'], '{action}选中文字');
    expect(en['mermaidTooLarge'], contains('too large'));
    expect(zh['mermaidTooLarge'], contains('过大'));
    expect(webReaderLangTag(AppStrings.en), 'en');
    expect(webReaderLangTag(AppStrings.zh), 'zh-CN');
  });

  test('reader frontend no longer embeds hardcoded Chinese labels', () {
    final script = File('assets/reader/reader.js').readAsStringSync();
    for (final literal in [
      '渲染失败',
      '正在渲染 Mermaid 图表…',
      '复制源码',
      '选区操作',
      '返回引用',
      '搜索全书',
      '图片未能加载',
      '读取笔记失败',
    ]) {
      expect(script.contains("'$literal'"), isFalse, reason: literal);
      expect(script.contains('"$literal"'), isFalse, reason: literal);
    }
  });
}
