import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_outline.dart';
import 'package:pullread/src/books/book_site.dart';
import 'package:pullread/src/notes/note_scanner.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-docsify-test-');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  void write(String relative, String content) {
    final file = File('${temp.path}${Platform.pathSeparator}$relative');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  List<NoteFile> scan() => NoteScanner().scan(temp.path);

  group('DocsifyConfig parser', () {
    test('parses full literal without executing JS', () {
      final config = DocsifyConfig.parse(r'''
<html><body><script>
/* before */
window.$docsify = {
  name: `Test Book`,
  loadSidebar: 'toc.md',
  loadNavbar: true,
  coverpage: "cover.md",
  basePath: '/content/',
  homepage: 'guide/welcome',
  ext: '.md',
  relativePath: true,
  subMaxLevel: 3,
  maxLevel: 2,
  alias: {
    '/old': '/guide/intro',
    '/legacy/*': '/guide/$1',
  },
  notFoundPage: '_404.md',
  auto2top: false,
  // trailing comment
};
</script></body></html>
''');
      expect(config, isNotNull);
      expect(config!.name, 'Test Book');
      expect(config.sidebarFile, 'toc.md');
      expect(config.loadSidebar, isTrue);
      expect(config.loadNavbar, isTrue);
      expect(config.navbarFile, '_navbar.md');
      expect(config.coverpage, isTrue);
      expect(config.coverpageFile, 'cover.md');
      expect(config.basePath, '/content/');
      expect(config.homepage, 'guide/welcome');
      expect(config.ext, 'md');
      expect(config.relativePath, isTrue);
      expect(config.subMaxLevel, 3);
      expect(config.maxLevel, 2);
      expect(config.alias['/old'], '/guide/intro');
      expect(config.notFoundPage, '_404.md');
      expect(config.auto2top, isFalse);
    });

    test('supports assignment inside a function returning an object', () {
      final config = DocsifyConfig.parse('''
<script>
window.\$docsify = function () {
  return { loadSidebar: 'custom.md', homepage: 'start' };
};
</script>
''');
      expect(config, isNotNull);
      expect(config!.loadSidebar, isTrue);
      expect(config.sidebarFile, 'custom.md');
      expect(config.homepage, 'start');
    });

    test('alias as a string is preserved as global alias', () {
      final config = DocsifyConfig.parse(
        r"<script>window.$docsify={loadSidebar:true,alias:'/all'}</script>",
      );
      expect(config, isNotNull);
      expect(config!.aliasAll, '/all');
    });
  });

  group('docsify routing fixtures', () {
    test('nested docs site with basePath, alias, homepage and mixed paths', () {
      write('docs/index.html', r'''
<script>
window.$docsify = {
  name: 'Test Book',
  loadSidebar: 'toc.md',
  basePath: '/content/',
  homepage: 'guide/welcome',
  alias: {
    '/old': '/guide/intro',
    '/legacy/*': '/guide/$1',
  },
};
</script>
''');
      write('docs/content/toc.md', '''
# 目录
- [Welcome](guide/welcome.md)
- [Intro](#/guide/intro)
  - [Nested](guide/nested.md)
- [Old](#/old)
- [Legacy](#/legacy/nested)
- [中文](#/guide/%E4%B8%AD%E6%96%87%E8%B7%AF%E5%BE%84)
- [Mixed](guide/%E4%B8%AD%E6%96%87%20%E8%B7%AF%E5%BE%84.md)
- [Cover](_coverpage.md)
- [External](https://example.com/doc)
- [Anchored](#/guide/intro?id=section)
''');
      write('docs/content/guide/welcome.md', '# Welcome\n');
      write('docs/content/guide/intro.md', '# Intro\n');
      write('docs/content/guide/nested.md', '# Nested\n');
      write('docs/content/guide/中文路径.md', '# 中文\n');
      write('docs/content/guide/中文 路径.md', '# Mixed\n');
      write('docs/content/_coverpage.md', '# Cover\n');
      write('docs/content/_navbar.md', '- [GitHub](https://example.com)\n');

      final files = scan();
      final outline = BookOutlineReader.read(temp.path, 'docs', files);
      expect(outline, isNotNull);
      expect(outline!.format, BookFormat.docsify);
      expect(outline.title, 'Test Book');
      expect(outline.docsify?.basePath, '/content/');
      expect(outline.homepagePath, 'docs/content/guide/welcome.md');
      expect(outline.chapters.map((c) => c.path), [
        'docs/content/guide/welcome.md',
        'docs/content/guide/intro.md',
        'docs/content/guide/nested.md',
        'docs/content/guide/中文路径.md',
        'docs/content/guide/中文 路径.md',
      ]);
      expect(outline.chapters[2].depth, 1);
      expect(
        outline.chapters.any((c) => c.path.contains('_coverpage')),
        isFalse,
      );

      final site = BookSite.fromOutline(outline: outline);
      expect(site.contentBasePath, 'docs/content');
      expect(site.pages, hasLength(5));
      expect(site.initialPath, 'docs/content/guide/welcome.md');
      expect(site.initialPage.route, '');
      expect(
        site.pageForRoute('guide/welcome')?.path,
        'docs/content/guide/welcome.md',
      );
      expect(site.pageForRoute('old')?.path, 'docs/content/guide/intro.md');
      expect(
        site.pageForRoute('/guide/intro.md')?.path,
        'docs/content/guide/intro.md',
      );
      expect(
        site.pageForRoute('legacy/nested')?.path,
        'docs/content/guide/nested.md',
      );
      expect(
        site.pageForRoute('guide/%E4%B8%AD%E6%96%87%E8%B7%AF%E5%BE%84')?.path,
        'docs/content/guide/中文路径.md',
      );
      expect(
        site.pageForRoute('guide/中文 路径')?.path,
        'docs/content/guide/中文 路径.md',
      );
      expect(site.pageForRoute('missing/page'), isNull);

      final roots = BookOutlineReader.discover(temp.path, files);
      expect(roots.map((r) => r.path), ['docs']);
      expect(roots.single.title, 'Test Book');
      expect(roots.single.chapterCount, 5);
    });

    test('datawhalechina-style root docsify opens as a complete book', () {
      write('index.html', r'''
<!DOCTYPE html>
<html>
<body>
<script>
  window.$docsify = {
    name: 'Hello-Agents',
    loadSidebar: true,
    subMaxLevel: 2,
    homepage: 'README',
  }
</script>
<script src="//cdn.jsdelivr.net/npm/docsify@4"></script>
</body>
</html>
''');
      write('README.md', '# Hello-Agents\n');
      write('_sidebar.md', '''
# 目录
- [前言](README.md)
- [第一章](chapters/ch1.md)
  - [1.1 初识](chapters/ch1.md#section)
- [第二&章](#/chapters/ch2%20%E7%AB%A0)
- [重复](#/chapters/ch1)
- [外部](https://example.com/repo)
''');
      write('chapters/ch1.md', '# 第一章\n');
      write('chapters/ch2 章.md', '# 第二章\n');
      write('_coverpage.md', '# Cover\n');
      write('_navbar.md', '- [GitHub](https://example.com)\n');

      final files = scan();
      final outline = BookOutlineReader.read(temp.path, '', files);
      expect(outline, isNotNull);
      expect(outline!.format, BookFormat.docsify);
      expect(outline.title, 'Hello-Agents');
      expect(outline.source, BookOutlineSource.sidebar);
      expect(outline.homepagePath, 'README.md');
      expect(outline.chapters.map((c) => c.path), [
        'README.md',
        'chapters/ch1.md',
        'chapters/ch2 章.md',
      ]);
      expect(outline.chapters[1].depth, 0);

      final site = BookSite.fromOutline(outline: outline);
      expect(site.pages.map((p) => p.path), [
        'README.md',
        'chapters/ch1.md',
        'chapters/ch2 章.md',
      ]);
      expect(site.initialPage.path, 'README.md');
      expect(site.pageForRoute('')?.path, 'README.md');
      expect(site.pageForRoute('chapters/ch2 章')?.path, 'chapters/ch2 章.md');
      expect(
        site.pageForRoute('chapters/ch2%20%E7%AB%A0')?.path,
        'chapters/ch2 章.md',
      );
      expect(site.pageForRoute('not-there'), isNull);
    });

    test(
      'custom sidebar in nested folder resolves links relative to sidebar',
      () {
        write('index.html', r'''
<script>
window.$docsify = { name: 'Nested Sidebar', loadSidebar: 'nav/toc.md' };
</script>
''');
        write(
          'nav/toc.md',
          '- [Guide](guide/intro.md)\n- [Root Link](/root.md)\n',
        );
        write('nav/guide/intro.md', '# Intro\n');
        write('root.md', '# Root\n');

        final files = scan();
        final outline = BookOutlineReader.read(temp.path, '', files);
        expect(outline, isNotNull);
        expect(outline!.chapters.map((c) => c.path), [
          'nav/guide/intro.md',
          'root.md',
        ]);
      },
    );

    test('explicit homepage outside sidebar is included and selected', () {
      write('index.html', r'''
<script>
window.$docsify = {
  loadSidebar: true,
  homepage: 'start',
  coverpage: true,
  loadNavbar: true,
};
</script>
''');
      write('_sidebar.md', '- [Chapter](chapter.md)\n');
      write('chapter.md', '# Chapter\n');
      write('start.md', '# Start\n');
      write('_coverpage.md', '# Cover\n');
      write('_navbar.md', '- [Home](start.md)\n');

      final files = scan();
      final outline = BookOutlineReader.read(temp.path, '', files);
      expect(outline, isNotNull);
      expect(outline!.homepagePath, 'start.md');
      expect(outline.chapters.map((c) => c.path), ['start.md', 'chapter.md']);

      final site = BookSite.fromOutline(outline: outline);
      expect(site.initialPage.path, 'start.md');
      expect(site.pages.where((p) => p.isHome).single.path, 'start.md');
      expect(site.pageForRoute('start')?.path, 'start.md');
      expect(site.pageForRoute('chapter')?.path, 'chapter.md');
    });
  });
}
