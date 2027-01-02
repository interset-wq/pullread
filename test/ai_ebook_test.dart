import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_ebook.dart';
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_epub.dart';
import 'package:pullread/src/books/book_outline.dart';
import 'package:pullread/src/books/book_site.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/notes/note_scanner.dart';

void _write(Directory root, String relative, String content) {
  final file = File(
    '${root.path}${Platform.pathSeparator}'
    '${relative.replaceAll('/', Platform.pathSeparator)}',
  );
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

void main() {
  test('source lists directories and reads bounded document excerpts', () {
    final temp = Directory.systemTemp.createTempSync('pullread-ai-source-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    _write(temp, 'README.md', '# Repository\n\nStart here.');
    _write(temp, 'docs/intro.md', '# Intro\n${'x' * 300}');
    _write(temp, 'docs/advanced/deep.md', '# Deep');
    _write(temp, '_sidebar.md', '- [Home](README.md)');
    _write(temp, 'image.png', 'binary');
    _write(temp, 'node_modules/pkg/readme.md', '# Ignored');
    _write(temp, '.hidden.md', '# Hidden');

    final source = AiEbookSource.fromPaths(temp.path, [
      'README.md',
      'docs/intro.md',
      'docs/advanced/deep.md',
      '_sidebar.md',
      'image.png',
      'node_modules/pkg/readme.md',
      '.hidden.md',
      'docs/../escape.md',
    ]);
    expect(
      source.documentPaths,
      containsAll(<String>[
        'README.md',
        'docs/intro.md',
        'docs/advanced/deep.md',
        '_sidebar.md',
      ]),
    );
    expect(source.documentPaths, isNot(contains('image.png')));
    expect(source.documentPaths, isNot(contains('.hidden.md')));
    expect(source.documentPaths, isNot(contains('node_modules/pkg/readme.md')));
    expect(source.documentPaths, isNot(contains('docs/../escape.md')));

    final root = source.listDirectory('');
    expect(root.ok, isTrue);
    expect(root.content, contains('docs/ (2 documents)'));
    expect(root.content, contains('README.md'));
    expect(root.content, contains('_sidebar.md'));
    expect(root.content, isNot(contains('image.png')));

    final sub = source.listDirectory('docs');
    expect(sub.ok, isTrue);
    expect(sub.content, contains('docs/advanced/ (1 documents)'));
    expect(sub.content, contains('docs/intro.md'));

    expect(source.listDirectory('missing').ok, isFalse);
    expect(source.listDirectory('docs/intro.md').ok, isFalse);

    final read = source.readDocument('docs/intro.md', maxChars: 20);
    expect(read.ok, isTrue);
    expect(read.content, contains('file: docs/intro.md'));
    expect(read.content, contains('# Intro'));
    expect(read.content, contains('truncated'));
    expect(source.readDocument('image.png').ok, isFalse);
    expect(source.readDocument('../outside.md').ok, isFalse);
  });

  test('parseAiEbookIndex accepts fenced docsify lists and JSON fallback', () {
    final existing = <String>{
      'a.md',
      'nested/b.md',
      '_sidebar.md',
      'SUMMARY.md',
    };
    final fenced = parseAiEbookIndex('''
Here is the index:
```markdown
- [Alpha](a.md)
  - [Beta](nested/b.md)
- [Sidebar](_sidebar.md)
- [Summary](SUMMARY.md)
- [Missing](missing.md)
```
''', existingPaths: existing);
    expect(fenced.map((c) => c.path).toList(), ['a.md', 'nested/b.md']);
    expect(fenced.map((c) => c.depth).toList(), [0, 1]);

    final json = parseAiEbookIndex(
      '[{"title":"Alpha","path":"a.md","depth":1},'
      '{"title":"Nope","path":"missing.md"}]',
      existingPaths: existing,
    );
    expect(json, hasLength(1));
    expect(json.single.path, 'a.md');
    expect(json.single.title, 'Alpha');
    expect(json.single.depth, 1);

    expect(parseAiEbookIndex('', existingPaths: existing), isEmpty);
    expect(
      parseAiEbookIndex('- [Alpha](a.md)', existingPaths: const <String>{}),
      isEmpty,
    );
  });

  test(
    'legacy generated chapter and description survive store, outline and site',
    () {
      final temp = Directory.systemTemp.createTempSync('pullread-ai-ebook-');
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final book = UserBook(
        id: 'ai1',
        title: 'AI Guide',
        rootPath: 'ai-books/ai1',
        description: 'A generated guide.',
        chapters: const [
          UserChapter(
            path: 'ai-books/ai1/01-intro.md',
            title: 'Intro',
            content: '# Intro\n\nGenerated body.',
          ),
        ],
      );
      expect(UserBookStore.save(temp.path, [book]), isTrue);

      final stored = UserBookStore.read(temp.path).single;
      expect(stored.description, 'A generated guide.');
      expect(stored.chapters.single.isGenerated, isTrue);
      expect(stored.chapters.single.content, contains('Generated body.'));

      final outline = BookOutlineReader.read(
        temp.path,
        'ai-books/ai1',
        const <NoteFile>[],
      );
      expect(outline, isNotNull);
      expect(outline!.description, 'A generated guide.');
      expect(outline.chapters, hasLength(1));
      expect(outline.chapters.single.isGenerated, isTrue);
      expect(outline.chapters.single.content, contains('Generated body.'));
      expect(
        File(
          '${temp.path}${Platform.pathSeparator}ai-books'
          '${Platform.pathSeparator}ai1${Platform.pathSeparator}01-intro.md',
        ).existsSync(),
        isFalse,
      );

      final site = BookSite.fromOutline(
        outline: outline,
        numbering: false,
        initialPath: outline.chapters.first.path,
      );
      expect(site.pages.single.content, contains('Generated body.'));
      expect(site.pages.single.isGenerated, isTrue);
    },
  );

  test('legacy virtual chapter paths reject traversal segments', () {
    final temp = Directory.systemTemp.createTempSync('pullread-ai-path-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    UserBookStore.save(temp.path, [
      UserBook(
        id: 'bad',
        title: 'Bad',
        rootPath: 'ai-books/bad',
        chapters: const [
          UserChapter(path: '../outside.md', title: 'Outside', content: 'nope'),
          UserChapter(path: 'ai-books/bad/ok.md', title: 'Ok', content: 'ok'),
        ],
      ),
    ]);
    final outline = BookOutlineReader.read(
      temp.path,
      'ai-books/bad',
      const <NoteFile>[],
    );
    expect(outline!.chapters.map((c) => c.path), ['ai-books/bad/ok.md']);
  });

  test('legacy generated chapter content is validated and size bounded', () {
    final withContent = UserChapter.fromJson({
      'p': 'ai-books/x/1.md',
      't': 'One',
      'c': 'Body',
    });
    expect(withContent!.content, 'Body');
    expect(withContent.isGenerated, isTrue);

    final blank = UserChapter.fromJson({
      'p': 'ai-books/x/1.md',
      't': 'One',
      'c': '   ',
    });
    expect(blank!.content, isNull);
    expect(blank.isGenerated, isFalse);

    final huge = UserChapter.fromJson({
      'p': 'ai-books/x/1.md',
      't': 'One',
      'c': 'x' * (UserChapter.maxGeneratedContentChars + 1),
    });
    expect(huge!.content, isNull);
  });

  test('legacy EPUB export embeds generated chapter Markdown', () async {
    final temp = Directory.systemTemp.createTempSync('pullread-ai-epub-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final result = await BookEpubExporter.build(
      repoRoot: temp.path,
      title: 'AI Book',
      description: 'Generated book',
      chapters: const [
        BookChapter(
          title: 'Generated Chapter',
          path: 'ai-books/x/01-intro.md',
          content: '## Generated Chapter\n\nBody from .meta.',
        ),
      ],
    );
    expect(result.chapterCount, 1);
    final archive = ZipDecoder().decodeBytes(result.bytes);
    final chapter = utf8.decode(
      archive.findFile('OEBPS/chapter-1.xhtml')!.content,
    );
    expect(chapter, contains('Body from .meta.'));
    expect(chapter, contains('generated-chapter'));
  });

  test('BookChapter equality includes generated content', () {
    const a = BookChapter(title: 'T', path: 'a.md', content: 'one');
    const b = BookChapter(title: 'T', path: 'a.md', content: 'two');
    const c = BookChapter(title: 'T', path: 'a.md', content: 'one');
    expect(a, isNot(b));
    expect(a, c);
  });
}
