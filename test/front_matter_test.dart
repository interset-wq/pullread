import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/reader/reader_pane.dart';

/// 1x1 透明 PNG，供原生阅读页封面测试解码。
final _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
  '+M/wHwAEAQH/7yK3wAAAAABJRU5ErkJggg==',
);

void main() {
  group('FrontMatter', () {
    test('YAML 块状 tags 与常见字段', () {
      final fm = FrontMatter.parse(
        '---\n'
        'title: "块状标签"\n'
        'tags:\n'
        '  - flutter\n'
        '  - "阅读 体验"\n'
        "  - '笔记'\n"
        'date: 2026-12-17\n'
        'author: 张三\n'
        'description: >\n'
        '  一行摘要\n'
        '  继续摘要\n'
        'cover: ./cover.png\n'
        '---\n'
        '# 正文\n',
      );

      expect(fm.title, '块状标签');
      expect(fm.tags, ['flutter', '阅读 体验', '笔记']);
      expect(fm.date, '2026-12-17');
      expect(fm.author, '张三');
      expect(fm.description, '一行摘要 继续摘要');
      expect(fm.cover, './cover.png');
      expect(fm.body, '# 正文\n');
      expect(fm.toMetadataJson(), {
        'tags': ['flutter', '阅读 体验', '笔记'],
        'date': '2026-12-17',
        'author': '张三',
        'description': '一行摘要 继续摘要',
        'cover': './cover.png',
      });
    });

    test('行内 tags 支持引号、方括号与中文逗号', () {
      final fm = FrontMatter.parse(
        '---\n'
        'tags: ["a, b", 中文，c]\n'
        '---\n'
        '正文',
      );
      expect(fm.tags, ['a, b', '中文', 'c']);
      expect(fm.body, '正文');
    });

    test('CRLF、闭合分隔线位于 EOF 与文档结束标记', () {
      final crlf = FrontMatter.parse(
        '---\r\ntitle: CRLF\r\ntags:\r\n  - x\r\n---\r\nbody\r\nline2',
      );
      expect(crlf.title, 'CRLF');
      expect(crlf.tags, ['x']);
      expect(crlf.body, 'body\nline2');

      final eof = FrontMatter.parse('---\ntags: [t]\n---');
      expect(eof.tags, ['t']);
      expect(eof.body, isEmpty);

      final dots = FrontMatter.parse('---\nauthor: A\n...\n正文');
      expect(dots.author, 'A');
      expect(dots.body, '正文');
    });

    test('未闭合、无 front-matter 与 BOM 处理', () {
      const noFm = '# 标题\n\n正文';
      final plain = FrontMatter.parse(noFm);
      expect(plain.fields, isEmpty);
      expect(plain.tags, isEmpty);
      expect(plain.body, noFm);
      expect(plain.toMetadataJson(), isEmpty);

      const unclosed = '---\ntitle: X\n正文';
      expect(FrontMatter.parse(unclosed).body, unclosed);

      final bom = FrontMatter.parse('\uFEFF---\ntitle: BOM\n---\n正文');
      expect(bom.title, 'BOM');
      expect(bom.body, '正文');
    });
  });

  group('原生阅读页元信息', () {
    late Directory temp;
    late NoteFile note;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      temp = Directory.systemTemp.createTempSync('pullread-front-matter-');
      File('${temp.path}${Platform.pathSeparator}cover.png')
          .writeAsBytesSync(_transparentPng);
      File('${temp.path}${Platform.pathSeparator}note.md').writeAsStringSync(
        '---\n'
        'title: 元信息示例\n'
        'tags:\n'
        '  - 标签甲\n'
        '  - 标签乙\n'
        'date: 2026-12-17\n'
        'author: 张三\n'
        'description: 这是一段摘要。\n'
        'cover: cover.png\n'
        '---\n'
        '# 正文标题\n\n正文内容',
      );
      note = NoteScanner()
          .scan(temp.path)
          .firstWhere((n) => n.relativePath == 'note.md');
    });

    tearDown(() async {
      for (var attempt = 0; attempt < 10; attempt++) {
        try {
          if (temp.existsSync()) temp.deleteSync(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });

    testWidgets('展示作者日期、摘要与封面', (tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReaderPane(note: note, repoRoot: temp.path, embedded: true),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('张三 · 2026-12-17'), findsOneWidget);
      expect(find.text('这是一段摘要。'), findsOneWidget);
      expect(find.byKey(const ValueKey('doc-meta-cover')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
    });
  });
}
