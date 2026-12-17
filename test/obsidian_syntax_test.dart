import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/notes/obsidian_syntax.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/reader_controller.dart';

void main() {
  group('transformObsidianSyntax', () {
    test('双链转标准 Markdown 链接，支持别名、标题与仓库根路径', () {
      expect(transformObsidianSyntax('[[Note]]'), '[Note](Note.md)');
      expect(transformObsidianSyntax('[[Note|别名]]'), '[别名](Note.md)');
      expect(transformObsidianSyntax('[[Note#标题]]'), '[Note > 标题](Note.md#标题)');
      expect(transformObsidianSyntax('[[Note#标题|别名]]'), '[别名](Note.md#标题)');
      expect(transformObsidianSyntax('[[#标题]]'), '[标题](#标题)');
      expect(
        transformObsidianSyntax('[[folder/笔记]]'),
        '[folder/笔记](folder/%E7%AC%94%E8%AE%B0.md)',
      );
      expect(
        transformObsidianSyntax('[[/root note]]'),
        '[/root note](/root%20note.md)',
      );
      // 已有扩展名时不重复追加 .md
      expect(
        transformObsidianSyntax('[[page.markdown]]'),
        '[page.markdown](page.markdown)',
      );
    });

    test('![[image]] 嵌入转标准图片，非图片嵌入保持原样', () {
      expect(
        transformObsidianSyntax('![[pics/a.png]]'),
        '![pics/a.png](pics/a.png)',
      );
      expect(transformObsidianSyntax('![[pic.png|替代文字]]'), '![替代文字](pic.png)');
      expect(
        transformObsidianSyntax('![[pic.png|300]]'),
        '![pic.png](pic.png)',
      );
      expect(transformObsidianSyntax('![[doc.md]]'), '![[doc.md]]');
    });

    test('行内 #标签转站内标签链接，跳过标题、URL、颜色与纯数字', () {
      const text =
          '正文 #flutter 和 #a/b，还有 #标签。\n'
          '# 标题\n'
          'https://example.com/#anchor\n'
          '[跳转](#anchor)\n'
          'C# 与 #123 以及 \\#escaped\n';
      const expected =
          '正文 [#flutter](pullread-tag:flutter) '
          '和 [#a/b](pullread-tag:a%2Fb)，还有 '
          '[#标签](pullread-tag:%E6%A0%87%E7%AD%BE)。\n'
          '# 标题\n'
          'https://example.com/#anchor\n'
          '[跳转](#anchor)\n'
          'C# 与 #123 以及 \\#escaped\n';
      expect(transformObsidianSyntax(text), expected);
    });

    test('围栏代码块、行内代码与 <pre> 内原样保留', () {
      const text =
          '```md\n[[Note]] #tag\n```\n'
          '~~~\n[[Fence]] #tilde\n~~~\n'
          '`[[Inline]] #inline-code`\n'
          '<pre>[[Pre]] #pre-tag</pre>\n'
          '[[Real]] #real';
      final out = transformObsidianSyntax(text);
      expect(out, contains('```md\n[[Note]] #tag\n```'));
      expect(out, contains('~~~\n[[Fence]] #tilde\n~~~'));
      expect(out, contains('`[[Inline]] #inline-code`'));
      expect(out, contains('<pre>[[Pre]] #pre-tag</pre>'));
      expect(out, endsWith('[Real](Real.md) [#real](pullread-tag:real)'));
    });

    test('转义的 \\[[ 与代码块外的普通文本不受影响', () {
      expect(transformObsidianSyntax('\\[[Note]]'), '\\[[Note]]');
      const plain = '# 标题\n\n普通正文，没有 wiki 链接。\n';
      expect(transformObsidianSyntax(plain), plain);
      expect(transformObsidianSyntax(''), '');
    });
  });

  group('extractInlineTags', () {
    test('提取去重并跳代码块、行内代码与 wiki 目标锚点', () {
      const text = '''# 标题
正文 #flutter 和 #阅读/笔记，再提一次 #flutter
`#inline-code`
```js
// #fence-tag
```
[[Note#section-heading|别名]] #标签
''';
      expect(extractInlineTags(text), ['flutter', '阅读/笔记', '标签']);
      expect(extractInlineTags('没有标签'), isEmpty);
    });
  });

  group('ReaderController 集成', () {
    late Directory temp;
    late NoteFile note;

    setUp(() async {
      AppPrefs.resetForTest();
      SharedPreferences.setMockInitialValues({});
      temp = await Directory.systemTemp.createTemp('pullread-obsidian-');
      await File('${temp.path}${Platform.pathSeparator}note.md').writeAsString(
        '---\n'
        'tags: [explicit]\n'
        '---\n'
        '# 标题\n\n'
        '[[Other|别名]] 与 ![[cover.png]] #inline\n',
      );
      note = NoteScanner()
          .scan(temp.path)
          .firstWhere((n) => n.relativePath == 'note.md');
    });

    tearDown(() async {
      AppPrefs.resetForTest();
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('关闭时保持原始 wiki 语法与标签文本', () async {
      final prefs = await AppPrefs.load();
      expect(prefs.obsidianCompat, isFalse);
      final controller = ReaderController(note: note, repoRoot: temp.path);
      final body = await controller.load(normalizeHtml: false);
      expect(body, contains('[[Other|别名]]'));
      expect(body, contains('![[cover.png]] #inline'));
      expect(controller.tags, ['explicit']);
    });

    test('开启时转换正文，原始源码保持不变', () async {
      SharedPreferences.setMockInitialValues({'obsidianCompat': true});
      AppPrefs.resetForTest();
      final prefs = await AppPrefs.load();
      expect(prefs.obsidianCompat, isTrue);
      final controller = ReaderController(note: note, repoRoot: temp.path);
      final body = await controller.load(normalizeHtml: false);
      expect(body, contains('[别名](Other.md)'));
      expect(body, contains('![cover.png](cover.png)'));
      expect(body, contains('[#inline](pullread-tag:inline)'));
      expect(controller.rawSource, contains('[[Other|别名]]'));
      expect(controller.imageUrls, contains('cover.png'));
    });
  });
}
