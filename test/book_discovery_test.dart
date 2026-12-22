import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_index.dart';
import 'package:pullread/src/books/book_outline.dart';
import 'package:pullread/src/books/book_shelf.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/notes/note_scanner.dart';

void main() {
  late Directory parent;
  late Directory repo;

  setUp(() {
    parent = Directory.systemTemp.createTempSync('pullread-book-discovery-');
    repo = Directory('${parent.path}${Platform.pathSeparator}repo')
      ..createSync();
  });

  tearDown(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  void write(String relative, String content) {
    final file = File(
      '${repo.path}${Platform.pathSeparator}'
      '${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  List<NoteFile> scan() => NoteScanner().scan(repo.path);

  test('detects docsify, mdBook, MkDocs, Docusaurus and VitePress books', () {
    // Docsify book with a nested root.
    write('books/docs/index.html', r'''
<script>window.$docsify = { name: 'Docsify Book', loadSidebar: true };</script>
''');
    write('books/docs/_sidebar.md', '- [Intro](intro.md)\n- [Next](next.md)\n');
    write('books/docs/intro.md', '# Intro\n');
    write('books/docs/next.md', '# Next\n');

    // mdBook with metadata and src/SUMMARY.md.
    write('books/md/book.toml', '''
[book]
title = "MD Book"
authors = ["Alice", "Bob"]
description = "An mdBook fixture"
src = "src"
''');
    write(
      'books/md/src/SUMMARY.md',
      '# Summary\n\n- [Start](start.md)\n- [Next](next.md)\n',
    );
    write('books/md/src/start.md', '# Start\n');
    write('books/md/src/next.md', '# Next\n');

    // MkDocs with nested nav entries and metadata.
    write('books/mk/mkdocs.yml', '''
site_name: Mk Book
site_author: Carol
site_description: Mk description
docs_dir: docs
nav:
  - Home: index.md
  - Guide:
      - Intro: guide/intro.md
      - Deep:
          - More: guide/more.md
''');
    write('books/mk/docs/index.md', '# Home\n');
    write('books/mk/docs/guide/intro.md', '# Intro\n');
    write('books/mk/docs/guide/more.md', '# More\n');

    // Docusaurus with config, sidebars and docs.
    write(
      'books/docu/docusaurus.config.js',
      "module.exports = { title: 'Docu Book', tagline: 'Docu tagline' };\n",
    );
    write('books/docu/sidebars.js', "module.exports = { docs: ['intro'] };\n");
    write('books/docu/docs/intro.md', '# Intro\n');
    write('books/docu/docs/guide/start.md', '# Start\n');
    write('books/docu/docs/guide/next.md', '# Next\n');

    // VitePress config inside docs/.vitepress.
    write(
      'books/vp/docs/.vitepress/config.ts',
      "export default { title: 'VP Book', description: 'VP description' };\n",
    );
    write('books/vp/docs/index.md', '# Home\n');
    write('books/vp/docs/guide/one.md', '# One\n');
    write('books/vp/docs/guide/two.md', '# Two\n');

    final files = scan();
    final roots = BookOutlineReader.discover(repo.path, files);
    final byPath = {for (final root in roots) root.path: root};

    expect(
      byPath.keys,
      containsAll([
        'books/docs',
        'books/md',
        'books/mk',
        'books/docu',
        'books/vp/docs',
      ]),
    );
    expect(byPath.containsKey(''), isFalse);

    final docsify = byPath['books/docs']!;
    expect(docsify.format, BookFormat.docsify);
    expect(docsify.title, 'Docsify Book');
    expect(docsify.chapterCount, 2);

    final mdbook = byPath['books/md']!;
    expect(mdbook.format, BookFormat.mdbook);
    expect(mdbook.title, 'MD Book');
    expect(mdbook.author, 'Alice / Bob');
    expect(mdbook.description, 'An mdBook fixture');
    expect(mdbook.chapterCount, 2);
    final mdOutline = BookOutlineReader.read(repo.path, 'books/md', files)!;
    expect(mdOutline.chapters.map((c) => c.path), [
      'books/md/src/start.md',
      'books/md/src/next.md',
    ]);

    final mkdocs = byPath['books/mk']!;
    expect(mkdocs.format, BookFormat.mkdocs);
    expect(mkdocs.title, 'Mk Book');
    expect(mkdocs.author, 'Carol');
    expect(mkdocs.description, 'Mk description');
    expect(mkdocs.chapterCount, 3);
    final mkOutline = BookOutlineReader.read(repo.path, 'books/mk', files)!;
    expect(mkOutline.source, BookOutlineSource.config);
    expect(mkOutline.chapters.map((c) => c.path), [
      'books/mk/docs/index.md',
      'books/mk/docs/guide/intro.md',
      'books/mk/docs/guide/more.md',
    ]);
    expect(mkOutline.chapters.map((c) => c.depth), [0, 1, 2]);

    final docusaurus = byPath['books/docu']!;
    expect(docusaurus.format, BookFormat.docusaurus);
    expect(docusaurus.title, 'Docu Book');
    expect(docusaurus.description, 'Docu tagline');
    expect(docusaurus.chapterCount, 3);

    final vitepress = byPath['books/vp/docs']!;
    expect(vitepress.format, BookFormat.vitepress);
    expect(vitepress.title, 'VP Book');
    expect(vitepress.description, 'VP description');
    expect(vitepress.chapterCount, 3);
  });

  test(
    'README chapter links and shipped covers are detected heuristically',
    () {
      write('README.md', '''
# My Notes Book

- [First](chapters/01-first.md)
- [Second](chapters/02-second.md)
- [Third](chapters/03-third.md)
''');
      write('chapters/01-first.md', '# First\n');
      write('chapters/02-second.md', '# Second\n');
      write('chapters/03-third.md', '# Third\n');
      write('assets/cover.png', 'not-a-real-image');
      // Dependency and build directories must never become book candidates.
      write('node_modules/pkg/README.md', '# Pkg\n');
      write('node_modules/pkg/a.md', '# A\n');
      write('node_modules/pkg/b.md', '# B\n');
      write('node_modules/pkg/c.md', '# C\n');
      write('build/docs/chapters/01.md', '# Build\n');

      final files = scan();
      final outline = BookOutlineReader.read(repo.path, '', files)!;
      expect(outline.format, BookFormat.markdown);
      expect(outline.title, 'My Notes Book');
      expect(outline.chapters.map((c) => c.path), [
        'chapters/01-first.md',
        'chapters/02-second.md',
        'chapters/03-third.md',
      ]);
      expect(outline.chapters.map((c) => c.title), [
        'First',
        'Second',
        'Third',
      ]);
      expect(outline.coverPath, 'assets/cover.png');

      final roots = BookOutlineReader.discover(repo.path, files);
      expect(roots.map((r) => r.path), ['']);
      expect(roots.single.coverPath, 'assets/cover.png');
      expect(roots.single.format, BookFormat.markdown);
    },
  );

  test('nested README-linked book root is discovered', () {
    write('books/guide/README.md', '''
# Nested Guide

- [One](01-one.md)
- [Two](02-two.md)
''');
    write('books/guide/01-one.md', '# One\n');
    write('books/guide/02-two.md', '# Two\n');

    final files = scan();
    final outline = BookOutlineReader.read(repo.path, 'books/guide', files)!;
    expect(outline.format, BookFormat.markdown);
    expect(outline.chapters.map((c) => c.path), [
      'books/guide/01-one.md',
      'books/guide/02-two.md',
    ]);
    final roots = BookOutlineReader.discover(repo.path, files);
    expect(roots.map((r) => r.path), ['books/guide']);
  });

  test('ordinary repositories with one README are not book candidates', () {
    write('README.md', '# A small tool\n');
    write('lib/main.dart', 'void main() {}\n');
    final files = scan();
    expect(BookOutlineReader.discover(repo.path, files), isEmpty);
  });

  test('docs/ and doc/ developer documentation are not book candidates', () {
    write('README.md', '''
# Developer tool

- [Contributing](docs/contributing.md)
- [Architecture](docs/architecture.md)
- [Deployment](docs/deployment.md)
''');
    write('docs/README.md', '# Docs\n');
    write('docs/contributing.md', '# Contributing\n');
    write('docs/architecture.md', '# Architecture\n');
    write('docs/deployment.md', '# Deployment\n');
    write('docs/guide/setup.md', '# Setup\n');
    write('doc/notes.md', '# Notes\n');
    write('doc/design/overview.md', '# Overview\n');
    write('doc/design/details.md', '# Details\n');
    write('src/main.dart', 'void main() {}\n');

    final files = scan();
    expect(BookOutlineReader.discover(repo.path, files), isEmpty);
  });

  test('source repository README linking project docs is not a book', () {
    write('README.md', '''
# PullRead

Mobile offline reader.

[`CONTRIBUTING.md`](CONTRIBUTING.md)
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)
[`SECURITY.md`](SECURITY.md)
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)
''');
    write('CONTRIBUTING.md', '# Contributing\n');
    write('CODE_OF_CONDUCT.md', '# Code of conduct\n');
    write('SECURITY.md', '# Security\n');
    write('THIRD_PARTY_NOTICES.md', '# Notices\n');
    write('design/icons/README.md', '# Icons\n');
    write('lib/main.dart', 'void main() {}\n');

    final files = scan();
    expect(
      BookOutlineReader.read(repo.path, '', files)?.format,
      isNot(BookFormat.markdown),
    );
    expect(BookOutlineReader.discover(repo.path, files), isEmpty);
  });

  test('front matter metadata and user book take priority over detection', () {
    write('README.md', '''
---
title: Front Matter Title
author: Dana
description: A short description
cover: images/cover.jpg
---

# Heading
''');
    write('chapters/01.md', '# One\n');
    write('chapters/02.md', '# Two\n');
    write('chapters/03.md', '# Three\n');
    write('images/cover.jpg', 'cover');

    final files = scan();
    final detected = BookOutlineReader.read(repo.path, '', files)!;
    expect(detected.title, 'Front Matter Title');
    expect(detected.author, 'Dana');
    expect(detected.description, 'A short description');
    expect(detected.coverPath, 'images/cover.jpg');

    UserBookStore.save(repo.path, [
      UserBook(
        id: 'user-1',
        title: 'My Ordered Book',
        chapters: const [
          UserChapter(path: 'chapters/03.md', title: 'Last'),
          UserChapter(path: 'chapters/01.md', title: 'First'),
        ],
      ),
    ]);
    final roots = BookOutlineReader.discover(repo.path, files);
    expect(roots, hasLength(1));
    expect(roots.single.source, BookOutlineSource.user);
    expect(roots.single.title, 'My Ordered Book');
    expect(roots.single.chapterCount, 2);
    final userOutline = BookOutlineReader.read(repo.path, '', files)!;
    expect(userOutline.chapters.map((c) => c.path), [
      'chapters/03.md',
      'chapters/01.md',
    ]);
  });

  test('BookIndex persists metadata, refreshes and removes stale candidates', () {
    write('docs/index.html', r'''
<script>window.$docsify = { name: 'Indexed Book', loadSidebar: true };</script>
''');
    write('docs/_sidebar.md', '- [One](one.md)\n- [Two](two.md)\n');
    write('docs/one.md', '# One\n');
    write('docs/two.md', '# Two\n');
    write('docs/assets/cover.png', 'cover');

    final first = BookIndex.refreshFromFiles(repo.path, scan());
    expect(first, hasLength(1));
    expect(first.single.format, BookFormat.docsify);
    expect(first.single.title, 'Indexed Book');
    expect(first.single.coverPath, 'docs/assets/cover.png');

    final indexFile = File(
      '${parent.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}book_index'
      '${Platform.pathSeparator}repo.json',
    );
    expect(indexFile.existsSync(), isTrue);
    expect(
      File('${repo.path}${Platform.pathSeparator}.meta').existsSync(),
      isFalse,
    );
    final cached = BookIndex.read(repo.path);
    expect(cached.single.title, 'Indexed Book');
    expect(cached.single.coverPath, 'docs/assets/cover.png');

    // Removing the site files makes the next refresh drop the stale entry.
    File(
      '${repo.path}${Platform.pathSeparator}docs${Platform.pathSeparator}index.html',
    ).deleteSync();
    File(
      '${repo.path}${Platform.pathSeparator}docs${Platform.pathSeparator}_sidebar.md',
    ).deleteSync();
    File(
      '${repo.path}${Platform.pathSeparator}docs${Platform.pathSeparator}one.md',
    ).deleteSync();
    File(
      '${repo.path}${Platform.pathSeparator}docs${Platform.pathSeparator}two.md',
    ).deleteSync();

    final second = BookIndex.refreshFromFiles(repo.path, scan());
    expect(second, isEmpty);
    expect(BookIndex.read(repo.path), isEmpty);

    BookIndex.remove(repo.path);
    expect(indexFile.existsSync(), isFalse);
  });

  test('BookIndex rejects malformed cache files', () {
    expect(BookIndex.decode('not json'), isNull);
    expect(BookIndex.decode('{"version":1,"books":{}}'), isNull);
    expect(BookIndex.decode(''), isNull);
  });

  test('BookShelf merges candidates and avoids duplicates', () {
    write('index.html', r'''
<script>window.$docsify = { name: 'Shelf Book', loadSidebar: true };</script>
''');
    write('_sidebar.md', '- [One](one.md)\n- [Two](two.md)\n');
    write('one.md', '# One\n');
    write('two.md', '# Two\n');

    final files = scan();
    BookIndex.refreshFromFiles(repo.path, files);
    final detected = BookShelf.entriesFor(repo.path);
    expect(detected, hasLength(1));
    expect(detected.single.isUser, isFalse);
    expect(detected.single.title, 'Shelf Book');
    expect(detected.single.format, BookFormat.docsify);

    final added = BookShelf.addDetected(repo.path, detected.single.detected!);
    expect(added, isNotNull);
    expect(added!.title, 'Shelf Book');

    final merged = BookShelf.entriesFor(repo.path);
    expect(merged, hasLength(1));
    expect(merged.single.isUser, isTrue);
    expect(merged.single.userBook!.id, added.id);
    expect(merged.single.detected?.format, BookFormat.docsify);

    final again = BookShelf.addDetected(repo.path, detected.single.detected!);
    expect(again!.id, added.id);
    expect(UserBookStore.read(repo.path), hasLength(1));
  });
}
