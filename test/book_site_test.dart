import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_site.dart';

BookOutline _outline({
  String rootPath = '',
  List<BookChapter> chapters = const [],
}) => BookOutline(
  rootPath: rootPath,
  title: '测试书',
  chapters: chapters,
  source: BookOutlineSource.summary,
);

void main() {
  group('BookSite', () {
    test('书根 README 作为首页路由 #/，其他章节生成相对路由', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          rootPath: 'docs',
          chapters: const [
            BookChapter(title: '开始', path: 'docs/start.md'),
            BookChapter(title: '进阶', path: 'docs/guide/next.md', depth: 1),
          ],
        ),
        homePath: 'docs/README.md',
      );

      expect(site.pages, hasLength(3));
      final home = site.pages.first;
      expect(home.path, 'docs/README.md');
      expect(home.title, 'Home');
      expect(home.route, '');
      expect(home.isHome, isTrue);
      expect(site.pages[1].route, 'start');
      expect(site.pages[2].route, 'guide/next');
      expect(site.initialPath, 'docs/README.md');
      expect(site.initialPage.path, 'docs/README.md');
    });

    test('首页已在章节里时保留原位置与标题，不重复添加', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          chapters: const [
            BookChapter(title: '总览', path: 'README.md'),
            BookChapter(title: '第一章', path: 'ch1.md'),
          ],
        ),
        homePath: 'README.md',
      );

      expect(site.pages, hasLength(2));
      expect(site.pages.first.title, '总览');
      expect(site.pages.first.route, '');
      expect(site.pages.first.isHome, isTrue);
    });

    test('目录编号跳过首页，嵌套章节按层级编号', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          chapters: const [
            BookChapter(title: '总览', path: 'README.md'),
            BookChapter(title: '第一章', path: 'ch1.md'),
            BookChapter(title: '1.1', path: 'ch1/a.md', depth: 1),
            BookChapter(title: '第二章', path: 'ch2.md'),
          ],
        ),
        homePath: 'README.md',
        numbering: true,
      );

      expect(site.pages[0].number, isNull);
      expect(site.pages[1].number, '1');
      expect(site.pages[2].number, '1.1');
      expect(site.pages[3].number, '2');
    });

    test('编号与首页互不影响：无首页时首章从 1 开始', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          chapters: const [
            BookChapter(title: '第一章', path: 'ch1.md'),
            BookChapter(title: '第二章', path: 'ch2.md'),
          ],
        ),
        numbering: true,
      );
      expect(site.pages.map((p) => p.number), ['1', '2']);
    });

    test('初始页优先请求章节，其次首页；未知路径回退', () {
      final outline = _outline(
        chapters: const [
          BookChapter(title: '第一章', path: 'ch1.md'),
          BookChapter(title: '第二章', path: 'ch2.md'),
        ],
      );
      final requested = BookSite.fromOutline(
        outline: outline,
        homePath: 'README.md',
        initialPath: 'ch2.md',
      );
      expect(requested.initialPath, 'ch2.md');

      final unknown = BookSite.fromOutline(
        outline: outline,
        homePath: 'README.md',
        initialPath: 'missing.md',
      );
      expect(unknown.initialPath, 'README.md');

      final noHome = BookSite.fromOutline(outline: outline);
      expect(noHome.initialPath, 'ch1.md');
    });

    test('同名不同扩展名的章节路由去重', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          chapters: const [
            BookChapter(title: 'A md', path: 'docs/a.md'),
            BookChapter(title: 'A mdx', path: 'docs/a.mdx'),
          ],
        ),
      );
      expect(site.pages.map((p) => p.route), ['docs/a', 'docs/a-2']);
    });

    test('pageForRoute 容忍斜杠、扩展名与 README 别名', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          rootPath: 'docs',
          chapters: const [BookChapter(title: '开始', path: 'docs/start.md')],
        ),
        homePath: 'docs/README.md',
      );
      expect(site.pageForRoute('/start/')?.path, 'docs/start.md');
      expect(site.pageForRoute('start.md')?.path, 'docs/start.md');
      expect(site.pageForRoute('')?.path, 'docs/README.md');
      expect(site.pageForRoute('README')?.path, 'docs/README.md');
      expect(site.pageForRoute('missing'), isNull);
    });

    test('outline metadata is available for exported title pages', () {
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: '',
          title: 'Metadata Book',
          author: 'Jane Doe',
          description: 'A description',
          coverPath: 'cover.png',
          source: BookOutlineSource.summary,
          chapters: [BookChapter(title: 'One', path: 'one.md')],
        ),
      );
      expect(site.author, 'Jane Doe');
      expect(site.description, 'A description');
      expect(site.coverPath, 'cover.png');
    });

    test('overallProgress combines page index and chapter scroll fraction', () {
      final site = BookSite.fromOutline(
        outline: _outline(
          chapters: const [
            BookChapter(title: 'One', path: 'one.md'),
            BookChapter(title: 'Two', path: 'two.md'),
            BookChapter(title: 'Three', path: 'three.md'),
            BookChapter(title: 'Four', path: 'four.md'),
          ],
        ),
        homePath: 'README.md',
      );
      expect(site.pageCount, 5);
      expect(site.homeTargetPath, 'README.md');
      expect(site.overallProgress(0), 0);
      expect(site.overallProgress(0, chapterFraction: 0.5), closeTo(0.1, 1e-9));
      expect(site.overallProgress(4, chapterFraction: 1), 1);
      expect(
        site.overallProgress(99, chapterFraction: 2),
        1,
        reason: 'stale indexes/fractions must be clamped',
      );
      expect(site.overallProgress(-1), 0);
      expect(site.overallProgress(0, chapterFraction: double.nan), 0);
      expect(site.progressAtPath('two.md', chapterFraction: 0.5), 0.5);
      expect(site.progressAtPath('deleted.md'), 0);
    });

    test(
      'homeTargetPath prefers the home page and falls back to first page',
      () {
        final withHome = BookSite.fromOutline(
          outline: _outline(
            chapters: const [
              BookChapter(title: 'One', path: 'one.md'),
              BookChapter(title: 'Two', path: 'two.md'),
            ],
          ),
          homePath: 'README.md',
        );
        expect(withHome.homeTargetPath, 'README.md');

        final noHome = BookSite.fromOutline(
          outline: _outline(
            chapters: const [BookChapter(title: 'One', path: 'one.md')],
          ),
        );
        expect(noHome.homeTargetPath, 'one.md');
      },
    );
  });

  group('BookSite.findHomePath', () {
    test('按 README > readme > index 的优先级寻找书根首页', () {
      expect(
        BookSite.findHomePath('docs', [
          'docs/index.md',
          'docs/readme.md',
          'docs/README.md',
        ]),
        'docs/README.md',
      );
      expect(
        BookSite.findHomePath('docs', ['docs/index.md', 'docs/readme.md']),
        'docs/readme.md',
      );
      expect(
        BookSite.findHomePath('/docs/', ['docs/index.md']),
        'docs/index.md',
      );
    });

    test('没有书根首页或只有子目录 README 时返回 null', () {
      expect(BookSite.findHomePath('', ['docs/README.md']), isNull);
      expect(BookSite.findHomePath('docs', ['docs/ch1/README.md']), isNull);
    });
  });
}
