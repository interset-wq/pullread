import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/notes/link_check.dart';

void main() {
  group('extractLocalLinks', () {
    test('识别图片与链接，保留页内锚点，跳过外部 URL / mailto', () {
      const md =
          '![ok](img/a.png)\n'
          '[doc](../notes/b.md#sec)\n'
          '[ext](https://example.com)\n'
          '[anchor](#top)\n'
          '[mail](mailto:a@b.c)\n';
      final links = LinkChecker.extractLocalLinks(
        md,
        sourceRelativePath: 'dir/readme.md',
      );
      expect(links.map((l) => l.target), [
        'dir/img/a.png',
        'notes/b.md',
        'dir/readme.md',
      ]);
      expect(links.first.isImage, isTrue);
      expect(links[1].anchor, 'sec');
      expect(links.last.isImage, isFalse);
      expect(links.last.anchor, 'top');
    });

    test('支持 reference-style 链接与图片（含使用在前、定义在后）', () {
      const md =
          '[full][Ref One] and [collapsed][] and [shortcut]\n'
          '![pic][img] and ![collapsed image][]\n'
          '```md\n[ignored][ref one]\n```\n'
          '[undefined][missing]\n'
          '[ext][site]\n'
          '\n'
          '[ref one]: <dir/a b.md#sec> "title"\n'
          '[collapsed]: c.md\n'
          '[shortcut]: /root.md\n'
          '[img]: img/a.png\n'
          '[collapsed image]: img/b.png\n'
          '[site]: https://example.com\n';
      final links = LinkChecker.extractLocalLinks(
        md,
        sourceRelativePath: 'notes/readme.md',
      );
      expect(links.map((l) => l.target), [
        'notes/dir/a b.md',
        'notes/c.md',
        'root.md',
        'notes/img/a.png',
        'notes/img/b.png',
      ]);
      expect(links[0].anchor, 'sec');
      expect(links[3].isImage, isTrue);
      expect(links[4].isImage, isTrue);
    });

    test('percent-encoded anchor is decoded', () {
      final links = LinkChecker.extractLocalLinks(
        '[x](b.md#%E6%A0%87%E9%A2%98)',
        sourceRelativePath: 'a.md',
      );
      expect(links.single.target, 'b.md');
      expect(links.single.anchor, '标题');
    });

    test('代码块与行内代码里的链接不算引用', () {
      const md =
          '```md\n[in fence](nope.md)\n```\n'
          '`[inline](alsonope.md)`\n'
          '[real](ok.md)\n';
      final links = LinkChecker.extractLocalLinks(md);
      expect(links.map((l) => l.target), ['ok.md']);
    });

    test('HTML img/a 也检查', () {
      const md = '<img src="pic.png">\n<a href="page.md">p</a>\n';
      final links = LinkChecker.extractLocalLinks(md);
      expect(links.map((l) => l.target), ['pic.png', 'page.md']);
    });

    test('百分号编码的中文路径会还原', () {
      const md = '[中文](%E4%B8%AD%E6%96%87.md)';
      final links = LinkChecker.extractLocalLinks(
        md,
        sourceRelativePath: 'notes/readme.md',
      );
      expect(links.single.target, 'notes/中文.md');
    });
  });

  group('resolveTarget', () {
    test('相对引用基于所在目录，.. 不会越过仓库根', () {
      expect(
        LinkChecker.resolveTarget('../x.md', fromFile: 'a/b/c.md'),
        'a/x.md',
      );
      expect(
        LinkChecker.resolveTarget('../../../../x.md', fromFile: 'a/b/c.md'),
        'x.md',
      );
    });

    test('以 / 开头相对仓库根', () {
      expect(
        LinkChecker.resolveTarget('/assets/a.png', fromFile: 'a/b/c.md'),
        'assets/a.png',
      );
    });

    test('去掉 query 与锚点；外部协议返回 null', () {
      expect(
        LinkChecker.resolveTarget('x.md?raw=1#sec', fromFile: 'a/c.md'),
        'a/x.md',
      );
      expect(
        LinkChecker.resolveTarget('https://a.b/c', fromFile: 'c.md'),
        isNull,
      );
      expect(LinkChecker.resolveTarget('#local', fromFile: 'c.md'), isNull);
      expect(LinkChecker.resolveTarget('//cdn/x', fromFile: 'c.md'), isNull);
    });
  });

  test('checkSync 只报真正缺失的本地目标', () {
    final root = Directory(
      'temp/link-check-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    File('${root.path}${Platform.pathSeparator}b.md').writeAsStringSync('# b');
    File('${root.path}${Platform.pathSeparator}a.md').writeAsStringSync(
      '[ok](b.md)\n![bad](img/missing.png)\n[ext](https://example.com)\n',
    );

    final broken = LinkChecker.checkSync(repoRoot: root.path);
    expect(broken.length, 1);
    expect(broken.single.sourceRelativePath, 'a.md');
    expect(broken.single.target, 'img/missing.png');
    expect(broken.single.isImage, isTrue);
  });

  test('checkSync validates page anchors and reference-style links', () {
    final root = Directory(
      'temp/link-anchor-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    File('${root.path}${Platform.pathSeparator}b.md')
        .writeAsStringSync('# Hello World\n\n## 中文 标题\n\n## Same\n\n## Same\n');
    File('${root.path}${Platform.pathSeparator}page.html')
        .writeAsStringSync('<div id="custom"></div>');
    File('${root.path}${Platform.pathSeparator}a.md').writeAsStringSync(
      '[self ok](#标题)\n'
      '[self custom](#custom)\n'
      '[self bad](#missing)\n'
      '[cross ok](b.md#hello-world)\n'
      '[cross cjk](b.md#%E4%B8%AD%E6%96%87-%E6%A0%87%E9%A2%98)\n'
      '[cross dup](b.md#same-1)\n'
      '[cross bad](b.md#nope)\n'
      '[ref bad][badref]\n'
      '![ref img][pic]\n'
      '[html anchor](page.html#missing-ok)\n'
      '\n'
      '# 标题\n'
      '<a id="custom"></a>\n'
      '[badref]: b.md#missing-anchor\n'
      '[pic]: img/missing-ref.png\n',
    );

    final broken = LinkChecker.checkSync(repoRoot: root.path);
    expect(
      broken
          .map((b) => '${b.sourceRelativePath} -> ${b.displayTarget}')
          .toList(),
      [
        'a.md -> a.md#missing',
        'a.md -> b.md#missing-anchor',
        'a.md -> b.md#nope',
        'a.md -> img/missing-ref.png',
      ],
    );
    expect(broken.first.isImage, isFalse);
    expect(broken.last.isImage, isTrue);
  });
}
