import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web reader pages load only the synced markdown-reader-kit assets', () {
    for (final page in [
      'assets/reader/index.html',
      'assets/reader/print.html',
    ]) {
      final html = File(page).readAsStringSync();
      expect(html, contains('vendor/markdown-reader.css'), reason: page);
      expect(html, contains('vendor/markdown-reader.js'), reason: page);
      for (final obsolete in [
        'vendor/markdown-it.min.js',
        'vendor/markdown-it-task-lists.min.js',
        'vendor/markdown-it-footnote.min.js',
        'vendor/markdown-it-anchor.umd.js',
        'vendor/purify.min.js',
        'vendor/highlight.min.js',
        'vendor/hljs-languages.min.js',
        'vendor/katex.min.js',
        'vendor/katex-auto-render.min.js',
        'vendor/katex.min.css',
        'vendor/github.min.css',
        'vendor/github-dark.min.css',
      ]) {
        expect(
          html,
          isNot(contains(obsolete)),
          reason: '$page still loads $obsolete',
        );
      }
    }
  });

  test('host scripts delegate rendering to markdown-reader-kit', () {
    final reader = File('assets/reader/reader.js').readAsStringSync();
    final print = File('assets/reader/print.js').readAsStringSync();
    for (final script in [reader, print]) {
      expect(script, contains('window.MarkdownReader.createReader'));
      expect(script, contains("scriptUrl: 'mermaid.min.js'"));
      expect(script, contains('transformHtml:'));
      expect(script, contains('ALLOWED_URI_REGEXP'));
      for (final obsolete in [
        'window.markdownit',
        'window.DOMPurify',
        'window.renderMathInElement',
        'window.hljs',
        'md.use(window.',
        'protectTableMathPipes',
        'renderMermaidBlocks',
      ]) {
        expect(script, isNot(contains(obsolete)), reason: obsolete);
      }
    }
    expect(reader, contains('features: { anchors: false }'));
    expect(print, contains('features: { anchors: false, codeCopy: false }'));
    expect(print, contains('imagePlaceholder: false'));
  });

  test('vendored runtime files and license texts are present', () {
    const expectedVendor = [
      'assets/reader/vendor/markdown-reader.js',
      'assets/reader/vendor/markdown-reader.css',
      'assets/reader/vendor/mermaid.min.js',
      'assets/reader/vendor/fonts/KaTeX_Main-Regular.woff2',
      'LICENSES/markdown-reader-kit-MIT.txt',
      'LICENSES/markdown-it-MIT.txt',
      'LICENSES/markdown-it-footnote-MIT.txt',
      'LICENSES/dompurify-Apache-2.0.txt',
      'LICENSES/dompurify-MPL-2.0.txt',
      'LICENSES/highlight.js-BSD-3-Clause.txt',
      'LICENSES/katex-MIT.txt',
      'LICENSES/mermaid-MIT.txt',
      'LICENSES/mermaid-THIRD_PARTY_NOTICES.txt',
      'LICENSES/argparse-PSF-2.0.txt',
      'LICENSES/entities-BSD-2-Clause.txt',
      'LICENSES/linkify-it-MIT.txt',
      'LICENSES/mdurl-MIT.txt',
      'LICENSES/punycode.js-MIT.txt',
      'LICENSES/uc.micro-MIT.txt',
    ];
    for (final path in expectedVendor) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'missing $path');
      expect(file.lengthSync(), greaterThan(0), reason: 'empty $path');
    }
    for (final obsolete in [
      'assets/reader/vendor/markdown-it.min.js',
      'assets/reader/vendor/katex.min.css',
      'assets/reader/vendor/purify.min.js',
      'assets/reader/vendor/mermaid.min.js.old',
      'LICENSES/markdown-it-anchor-Unlicense.txt',
      'LICENSES/markdown-it-task-lists-ISC.txt',
    ]) {
      expect(File(obsolete).existsSync(), isFalse, reason: obsolete);
    }
    final fonts = Directory('assets/reader/vendor/fonts')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.woff2'));
    expect(fonts.length, 20);
    final syncScript = File('tool/sync_reader_vendor.dart').readAsStringSync();
    expect(syncScript, contains("kReaderKitVersion = '1.0.0'"));
    expect(
      File('LICENSES/markdown-reader-kit-MIT.txt').readAsStringSync(),
      contains('MIT License'),
    );
  });
}
