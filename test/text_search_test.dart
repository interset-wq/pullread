import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/search/text_search.dart';

void main() {
  group('searchInText 计数与摘要', () {
    test('大小写不敏感并统计全部命中', () {
      final r = searchInText(
        relativePath: 'a.md',
        content: 'Flutter 很好用\nflutter 也不错\n其他',
        query: 'FLUTTER',
      );
      expect(r, isNotNull);
      expect(r!.matches, 2);
      expect(r.snippets.length, 2);
      expect(r.snippets.first.line, 0);
      expect(r.snippets.last.line, 1);
    });

    test('中文直接匹配', () {
      final r = searchInText(
        relativePath: 'a.md',
        content: '# 笔记\n今天记录一条笔记',
        query: '笔记',
      );
      expect(r!.matches, 2);
      expect(r.snippets.first.text, contains('笔记'));
    });

    test('没有命中返回 null，空查询返回 null', () {
      expect(
        searchInText(relativePath: 'a', content: 'abc', query: 'zzz'),
        isNull,
      );
      expect(
        searchInText(relativePath: 'a', content: 'abc', query: '   '),
        isNull,
      );
    });

    test('同一行多处命中只产生一条摘要，但计数照算', () {
      final r = searchInText(relativePath: 'a', content: 'a a a a', query: 'a');
      expect(r!.matches, 4);
      expect(r.snippets.length, 1);
    });

    test('摘要数量上限，且偏移能精确框出命中', () {
      final content = List.generate(10, (i) => '行$i 关键词').join('\n');
      final r = searchInText(
        relativePath: 'a',
        content: content,
        query: '关键词',
        maxSnippets: 2,
      );
      expect(r!.matches, 10);
      expect(r.snippets.length, 2);
      for (final s in r.snippets) {
        final h = s.highlights.single;
        expect(s.text.substring(h.start, h.start + h.length), '关键词');
      }
    });

    test('超长行围绕命中截断，命中仍在片段内', () {
      final prefix = 'x' * 200;
      final suffix = 'y' * 200;
      final content = '$prefix关键词$suffix';
      final r = searchInText(relativePath: 'a', content: content, query: '关键词');
      final s = r!.snippets.single;
      expect(s.text.length, lessThan(120));
      final h = s.highlights.single;
      expect(s.text.substring(h.start, h.start + h.length), '关键词');
    });

    test('CRLF 行尾不影响片段与行号', () {
      final r = searchInText(
        relativePath: 'a',
        content: '第一行\r\n第二行 命中\r\n第三行',
        query: '命中',
      );
      expect(r!.snippets.single.line, 1);
      expect(r.snippets.single.text.contains('\r'), isFalse);
    });
  });

  group('多词 AND 检索', () {
    test('所有词都出现才算匹配', () {
      final hit = searchInText(
        relativePath: 'a',
        content: 'flutter 状态 管理',
        query: 'flutter 管理',
      );
      expect(hit, isNotNull);
      expect(hit!.matches, 2);
      expect(
        searchInText(
          relativePath: 'a',
          content: '只有 flutter',
          query: 'flutter 管理',
        ),
        isNull,
      );
    });

    test('摘要里每个词都有高亮区间', () {
      final r = searchInText(
        relativePath: 'a',
        content: '第一行 flutter 与 状态',
        query: 'flutter 状态',
      );
      final snippet = r!.snippets.single;
      final words = snippet.highlights
          .map((h) => snippet.text.substring(h.start, h.start + h.length))
          .toList();
      expect(words, containsAll(['flutter', '状态']));
    });

    test('全角空格与大小写', () {
      final r = searchInText(
        relativePath: 'a',
        content: 'Flutter　状态',
        query: 'FLUTTER　状态',
      );
      expect(r, isNotNull);
      expect(r!.matches, 2);
    });

    test('拆分查询词的纯函数', () {
      expect(splitSearchTerms('  Flutter  状态　管理 '), ['flutter', '状态', '管理']);
      expect(splitSearchTerms('   '), isEmpty);
    });
  });

  group('查询语法', () {
    test('引号短语保持整体匹配', () {
      final hit = searchInText(
        relativePath: 'a.md',
        content: 'flutter state 管理\nflutter 和 state 分开',
        query: '"flutter state"',
      );
      expect(hit, isNotNull);
      expect(hit!.matches, 1);
      final h = hit.snippets.single.highlights.single;
      expect(
        hit.snippets.single.text.substring(h.start, h.start + h.length),
        'flutter state',
      );
    });

    test('OR 分支取并集，AND 仍可用', () {
      final hit = searchInText(
        relativePath: 'a.md',
        content: '只有 dart 的笔记',
        query: 'flutter OR dart',
      );
      expect(hit, isNotNull);
      expect(hit!.matches, 1);
      expect(
        searchInText(
          relativePath: 'a.md',
          content: '只有 python',
          query: 'flutter OR dart',
        ),
        isNull,
      );
      expect(
        searchInText(
          relativePath: 'a.md',
          content: 'flutter 与 state',
          query: 'flutter AND state',
        ),
        isNotNull,
      );
      expect(
        searchInText(
          relativePath: 'a.md',
          content: 'flutter 与 state',
          query: '"flutter state" OR 管理',
        ),
        isNull,
      );
    });

    test('title / path / tag 字段过滤', () {
      const content = '正文里没有关键词';
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: content,
          query: 'title:guide',
        ),
        isNotNull,
      );
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: content,
          query: 'path:docs',
        ),
        isNotNull,
      );
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: content,
          query: 'path:notes',
        ),
        isNull,
      );
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: content,
          query: 'tag:flutter',
          tags: const ['flutter', 'guide'],
        ),
        isNotNull,
      );
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: content,
          query: 'tag:flut',
          tags: const ['flutter'],
        ),
        isNull,
        reason: 'tag 过滤要求完整标签名',
      );
    });

    test('字段过滤与正文条件组合', () {
      expect(
        searchInText(
          relativePath: 'docs/guide.md',
          content: '正文里的关键词',
          query: 'tag:flutter 关键词',
          tags: const ['flutter'],
        ),
        isNotNull,
      );
      expect(
        searchInText(
          relativePath: 'notes/guide.md',
          content: '正文里的关键词',
          query: 'path:docs 关键词',
        ),
        isNull,
      );
    });

    test('正则匹配与非法正则', () {
      final hit = searchInText(
        relativePath: 'a.md',
        content: 'method1 method10\n other',
        query: r'/method\d+/',
      );
      expect(hit, isNotNull);
      expect(hit!.matches, 2);
      final snippet = hit.snippets.first;
      expect(
        snippet.highlights
            .map((h) => snippet.text.substring(h.start, h.start + h.length))
            .toList(),
        containsAll(['method1', 'method10']),
      );
      expect(
        searchInText(relativePath: 'a.md', content: 'x', query: "/(/"),
        isNull,
        reason: '非法正则不应抛异常',
      );
      expect(
        SearchQuery.parse('title:/guide/').branches.single.single.regex,
        isTrue,
      );
    });

    test('不完整的引号或斜杠退化为普通词', () {
      final hit = searchInText(
        relativePath: 'a.md',
        content: 'include /docs/path 与 "open',
        query: '/docs/path',
      );
      expect(hit, isNotNull);
      expect(
        searchInText(
          relativePath: 'a.md',
          content: 'a "open quote',
          query: '"open quote',
        ),
        isNotNull,
      );
    });

    test('摘要优先选择命中更多词的行', () {
      final hit = searchInText(
        relativePath: 'a.md',
        content: '第一行 flutter\n第二行 flutter 状态\n第三行 flutter',
        query: 'flutter 状态',
      );
      expect(hit, isNotNull);
      expect(hit!.snippets.first.line, 1);
    });
  });

  group('findTextMatches 文内查找', () {
    test('返回每处命中的偏移、行号与整行文本', () {
      const text = '# 标题\n第一行 关键词 在这里\n\n第二段 关键词\n';
      final matches = findTextMatches(text, '关键词');
      expect(matches.length, 2);
      expect(matches[0].line, 1);
      expect(matches[0].lineText, '第一行 关键词 在这里');
      expect(text.substring(matches[0].offset, matches[0].offset + 3), '关键词');
      expect(matches[1].line, 3);
    });

    test('大小写不敏感，空查询返回空列表', () {
      const text = 'Flutter\nflutter';
      expect(findTextMatches(text, 'FLUTTER').length, 2);
      expect(findTextMatches(text, '   '), isEmpty);
      expect(findTextMatches('', 'x'), isEmpty);
    });

    test('行号与 toc 的 line 同一坐标系（含 CRLF）', () {
      const text = '# 第一章\r\n正文\r\n## 第二章\r\n关键词\r\n';
      final matches = findTextMatches(text, '关键词');
      expect(matches.single.line, 3);
      expect(matches.single.lineText, '关键词');
    });

    test('支持区分大小写、全词匹配与正则查找', () {
      const text = 'Alpha\nalpha\nmethod1 method10\nalphaBeta';
      expect(findTextMatches(text, 'alpha').length, 3);
      expect(findTextMatches(text, 'alpha', caseSensitive: true).length, 2);
      expect(findTextMatches(text, 'method1', wholeWord: true).length, 1);
      expect(findTextMatches(text, 'method1').length, 2);
      expect(findTextMatches(text, r'^method\d+', regex: true).length, 1);
      expect(
        findTextMatches(
          text,
          r'^alpha$',
          regex: true,
          caseSensitive: true,
        ).length,
        1,
      );
      expect(findTextMatches(text, '(', regex: true), isEmpty);
    });
  });
}
