import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/search/repo_search.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory(
      'temp/repo-search-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  File write(String name, String content) {
    final file = File('${root.path}${Platform.pathSeparator}$name');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  test('只搜正文文件，按命中次数排序', () {
    write('a.md', 'Flutter 阅读器\n再提一次 Flutter');
    write('b.md', 'Flutter');
    write('c.md', '无关内容');
    write('d.dart', 'Flutter');
    write('sub/e.txt', 'flutter 在子目录');

    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'FLUTTER',
    );

    // txt 与代码文件同路（不进正文检索），dart 同理
    expect(results.map((r) => r.relativePath), ['a.md', 'b.md']);
    expect(results.first.matches, 2);
    expect(results.first.snippets.first.line, 0);
  });

  test('.mdx 的 import/export 不参与正文检索', () {
    write(
      'post.mdx',
      "import Chart from './Chart';\n\nexport const meta = { title: '图表' };\n\n"
          '# 正文\n\n这里才提到 Chart。',
    );

    expect(
      RepoSearchService.searchSync(repoRoot: root.path, query: 'Chart'),
      hasLength(1),
      reason: '导入语句不应命中，正文里的 Chart 才是结果',
    );
    expect(
      RepoSearchService.searchSync(repoRoot: root.path, query: 'import'),
      isEmpty,
    );
    expect(
      RepoSearchService.searchSync(repoRoot: root.path, query: 'title'),
      isEmpty,
    );
  });

  test('点开头文件默认不进检索（与目录树一致）', () {
    write('.hidden.md', 'Flutter');
    write('visible.md', 'Flutter');

    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'Flutter',
    );
    expect(results.map((r) => r.relativePath), ['visible.md']);
  });

  test('复用调用方传入的文件列表（不重复扫描）', () {
    write('notes.md', '命中关键字');
    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: '关键字',
      files: const [],
    );
    expect(results, isEmpty, reason: '空列表意味着调用方已经筛过');
  });

  test('超大文件跳过（不拖慢一次检索）', () {
    final big = File('${root.path}${Platform.pathSeparator}big.txt');
    // 2MB + 1：超过 maxFileBytes
    big.writeAsBytesSync(
      List<int>.filled(RepoSearchService.maxFileBytes + 1, 0x41),
    );
    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'AAA',
    );
    expect(results, isEmpty);
  });

  test('多词 AND：缺一个词就不返回', () {
    write('a.md', 'flutter 状态 两个词');
    write('b.md', '只有 flutter');
    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'flutter 状态',
    );
    expect(results.map((r) => r.relativePath), ['a.md']);
  });

  test('路径命中全部关键词的排前面', () {
    write('flutter-state.md', 'flutter state');
    write('notes.md', 'flutter state flutter state');
    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'flutter state',
    );
    expect(results.length, 2);
    expect(
      results.first.relativePath,
      'flutter-state.md',
      reason: '标题同时命中两个词时优先，即使正文命中次数更少',
    );
  });

  test('查询语法支持字段过滤、OR、短语与正则', () {
    write('docs/guide.md', '---\ntags: [flutter, 指南]\n---\nflutter state 管理');
    write('notes/dart.md', 'dart 状态管理');
    write('notes/plain.md', '毫无关系的内容');

    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: 'tag:flutter "flutter state"',
      ).map((r) => r.relativePath),
      ['docs/guide.md'],
    );
    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: 'path:notes 状态 OR tag:flutter',
      ).map((r) => r.relativePath).toSet(),
      {'docs/guide.md', 'notes/dart.md'},
    );
    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: r'/dart\s+状态/',
      ).map((r) => r.relativePath),
      ['notes/dart.md'],
    );
    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: 'path:notes tag:flutter',
      ),
      isEmpty,
    );
  });

  test('字段标题优先排序、非法正则在分页结果里标记', () {
    write('flutter-state.md', 'state only one mention');
    write('notes.md', 'flutter state flutter state');
    final results = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'title:flutter state',
    );
    expect(results.map((r) => r.relativePath), ['flutter-state.md']);

    final invalid = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: "/(/",
    );
    expect(invalid.invalidQuery, isTrue);
    expect(invalid.results, isEmpty);
  });

  test('仅标题模式也支持语法与 tag 过滤', () {
    write('docs/guide.md', '---\ntags: [flutter]\n---\n正文');
    write('notes/flutter-notes.md', '正文');
    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: 'tag:flutter',
        titleOnly: true,
      ).map((r) => r.relativePath),
      ['docs/guide.md'],
    );
    expect(
      RepoSearchService.searchSync(
        repoRoot: root.path,
        query: 'flutter OR dart',
        titleOnly: true,
      ).map((r) => r.relativePath),
      ['notes/flutter-notes.md'],
    );
  });

  test('空查询直接返回空，不做 IO', () {
    write('a.md', '内容');
    expect(
      RepoSearchService.searchSync(repoRoot: root.path, query: '  '),
      isEmpty,
    );
  });

  test('front matter 不参与正文检索（打开后文内查找仍能命中）', () {
    write(
      'note.md',
      '---\ntitle: 阅读笔记\ntags: [flutter, 状态管理]\n---\n正文里也有 flutter。',
    );

    final tagHits = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: '状态管理',
    );
    expect(tagHits, isEmpty, reason: 'front matter 里的标签不该被当成正文命中');

    final bodyHits = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: '正文里也有',
    );
    expect(bodyHits.map((r) => r.relativePath), ['note.md']);
    expect(
      bodyHits.first.snippets.first.line,
      0,
      reason: '摘要行号按剥掉 front matter 后的正文计算，与阅读页一致',
    );
  });

  test('HTML 图片按阅读页的归一化结果参与检索', () {
    write(
      'post.md',
      '<img src="https://img.shields.io/badge/build-passing.svg">\n\n'
          '正文内容',
    );

    final badgeHits = RepoSearchService.searchSync(
      repoRoot: root.path,
      query: 'shields',
    );
    expect(badgeHits, isEmpty, reason: '阅读页不渲染徽章，检索也不该命中');

    expect(
      RepoSearchService.searchSync(repoRoot: root.path, query: '正文内容'),
      hasLength(1),
    );
  });

  test('分页返回总数与稳定切片，跨页不重不漏', () {
    for (var i = 0; i < 130; i++) {
      write('f${i.toString().padLeft(3, '0')}.md', 'needle $i');
    }
    final first = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'needle',
    );
    expect(first.totalHitFiles, 130);
    expect(first.results, hasLength(60));
    expect(first.offset, 0);
    expect(first.hasMore, isTrue);
    expect(first.results.first.relativePath, 'f000.md');
    expect(first.results.last.relativePath, 'f059.md');

    final second = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'needle',
      offset: 60,
    );
    expect(second.totalHitFiles, 130);
    expect(second.results, hasLength(60));
    expect(second.hasMore, isTrue);
    expect(second.results.first.relativePath, 'f060.md');
    expect(second.results.last.relativePath, 'f119.md');

    final third = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'needle',
      offset: 120,
    );
    expect(third.totalHitFiles, 130);
    expect(third.results.map((r) => r.relativePath), [
      for (var i = 120; i < 130; i++) 'f${i.toString().padLeft(3, '0')}.md',
    ]);
    expect(third.hasMore, isFalse);

    final beyond = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'needle',
      offset: 500,
    );
    expect(beyond.results, isEmpty);
    expect(beyond.totalHitFiles, 130);
    expect(beyond.hasMore, isFalse);
  });

  test('仅标题模式同样分页', () {
    for (var i = 0; i < 65; i++) {
      write('note-${i.toString().padLeft(2, '0')}.md', 'body');
    }
    final first = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'note',
      titleOnly: true,
    );
    expect(first.totalHitFiles, 65);
    expect(first.results, hasLength(60));
    expect(first.hasMore, isTrue);
    final second = RepoSearchService.searchPageSync(
      repoRoot: root.path,
      query: 'note',
      titleOnly: true,
      offset: 60,
    );
    expect(second.results, hasLength(5));
    expect(second.hasMore, isFalse);
    expect(second.results.last.relativePath, 'note-64.md');
  });
}
