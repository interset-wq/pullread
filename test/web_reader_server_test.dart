import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/books/book.dart';
import 'package:pullread/src/books/book_outline.dart';
import 'package:pullread/src/books/book_site.dart';
import 'package:pullread/src/notes/ipynb.dart';
import 'package:pullread/src/notes/ipynb_images.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test 默认把 HttpClient 替换成总是返回 400 的假实现；这里要访问
  // 本机回环服务，显式恢复真实实现。
  HttpOverrides.global = null;

  late Directory repo;
  late Directory outside;
  late LocalReaderServer server;

  setUp(() async {
    repo = await Directory.systemTemp.createTemp('pullread-web-repo-');
    outside = await Directory.systemTemp.createTemp('pullread-web-outside-');
    await Directory(p.join(repo.path, 'docs')).create();
    await File(p.join(repo.path, 'docs', 'a.png')).writeAsBytes([1, 2, 3, 4]);
    await File(p.join(repo.path, 'docs', 'notes.txt')).writeAsString('secret');
    await File(p.join(outside.path, 'leak.png')).writeAsBytes([9, 9, 9]);
    server = await LocalReaderServer.start(
      repoRoot: repo.path,
      noteRelativePath: 'docs/note.md',
      markdown: '# 标题\n\n<div data-x="a > b">正文</div>',
      title: '演示笔记',
      meta: const {
        'tags': ['flutter', '笔记'],
        'date': '2026-12-17',
        'author': '张三',
        'description': '演示摘要',
        'cover': 'docs/a.png',
      },
    );
  });

  tearDown(() async {
    await server.close();
    await repo.delete(recursive: true);
    await outside.delete(recursive: true);
  });

  test('提供离线前端资源并带 CSP', () async {
    final response = await _get(
      Uri.parse('${server.origin}/reader/index.html'),
    );
    expect(response.status, HttpStatus.ok);
    expect(response.body, contains('reader.js'));
    expect(response.body, contains('ui.js'));
    expect(response.body, contains('vendor/markdown-reader.js'));
    expect(response.body, contains('vendor/markdown-reader.css'));
    expect(response.body, contains('vendor/webview-content-kit.js'));
    expect(response.body, contains('../config/ui.js'));
    expect(response.headers['content-security-policy'], isNotNull);
    expect(response.headers['x-content-type-options'], 'nosniff');

    // markdown-reader-kit 发布的浏览器运行时与本地字体必须真正打进包。
    final bundle = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-reader.js'),
    );
    expect(bundle.status, HttpStatus.ok);
    expect(bundle.body, contains('MarkdownReader'));
    final css = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-reader.css'),
    );
    expect(css.status, HttpStatus.ok);
    expect(css.body, contains('.markdown-alert'));
    final font = await _get(
      Uri.parse(
        '${server.origin}/reader/vendor/fonts/KaTeX_Main-Regular.woff2',
      ),
    );
    expect(font.status, HttpStatus.ok);
    expect(font.bytes, isNotEmpty);

    // Mermaid 按需从同源加载，必须打进包且以 JS 类型返回（CSP script-src 'self'）。
    final mermaid = await _get(
      Uri.parse('${server.origin}/reader/vendor/mermaid.min.js'),
    );
    expect(mermaid.status, HttpStatus.ok);
    expect(mermaid.headers['content-type'], contains('javascript'));
    expect(mermaid.body, contains('globalThis.mermaid'));
    final bridge = await _get(
      Uri.parse('${server.origin}/reader/vendor/webview-content-kit.js'),
    );
    expect(bridge.status, HttpStatus.ok);
    expect(bridge.headers['content-type'], contains('javascript'));
    expect(bridge.body, contains('WebViewContentKit'));
    final readerJs = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(readerJs.body, contains('window.MarkdownReader.createReader'));
    expect(readerJs.body, contains('initKitReader'));
    expect(readerJs.body, contains('transformKitHtml'));
    expect(readerJs.body, contains('sanitizeOptions'));
    expect(readerJs.body, contains('window.WebViewContentKit.attach'));
    expect(readerJs.body, contains("channelName: 'Reader'"));
  });

  test('文内查找支持全词匹配与循环开关', () async {
    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains('function find(query, options)'));
    expect(script.body, contains('kitReader.find(query, options || {})'));
    expect(script.body, contains('function findNext(direction, wrap)'));
    expect(script.body, contains("typeof wrap === 'boolean'"));
    expect(script.body, contains('find: find'));
  });

  test('Mermaid 超大图跳过渲染并保留源码提示', () async {
    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains('maxSourceChars: 20000'));
    expect(script.body, contains('maxSourceLines: 500'));
    expect(script.body, contains("scriptUrl: 'mermaid.min.js'"));
    final bundle = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-reader.js'),
    );
    expect(bundle.body, contains('mermaid-too-large'));
  });

  test('提供固定 A4 布局的 PDF 打印页面与资源', () async {
    final html = await _get(Uri.parse('${server.origin}/reader/print.html'));
    expect(html.status, HttpStatus.ok);
    expect(html.body, contains('print.js'));
    expect(html.body, contains('print.css'));
    expect(html.body, contains('vendor/markdown-reader.js'));
    expect(html.body, contains('vendor/markdown-reader.css'));
    expect(
      html.headers['content-security-policy'],
      contains("script-src 'self'"),
    );

    final script = await _get(Uri.parse('${server.origin}/reader/print.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.headers['content-type'], contains('javascript'));
    expect(script.body, contains('__pullreadPdfReady'));
    expect(script.body, contains('__pullreadPdfError'));
    expect(script.body, contains('window.MarkdownReader.createReader'));
    expect(script.body, contains('await kit.render('));
    expect(script.body, contains('transformPrintHtml'));
    expect(script.body, contains('imagePlaceholder: false'));
    expect(script.body, contains("new URL('../api/page'"));
    expect(script.body, contains("assetBaseUrl: new URL('vendor/'"));
    expect(script.body, contains("scriptUrl: 'mermaid.min.js'"));
    expect(script.body, contains('buildCoverPage'));
    expect(script.body, contains('buildGeneratedCover'));
    expect(script.body, contains('buildPullreadFooter'));
    expect(script.body, contains('print-cover-art'));
    expect(script.body, contains('print-pullread'));

    final css = await _get(Uri.parse('${server.origin}/reader/print.css'));
    expect(css.status, HttpStatus.ok);
    expect(css.headers['content-type'], contains('text/css'));
    expect(css.body, contains('@page'));
    expect(css.body, contains('break-before: page'));
    expect(css.body, contains('white-space: pre-wrap'));
    expect(css.body, contains('.print-cover-art'));
    expect(css.body, contains('.print-pullread'));

    final noteUri = server.printUri();
    expect(noteUri.path, startsWith('/t/'));
    expect(noteUri.path, endsWith('/reader/print.html'));
    expect(noteUri.queryParameters.containsKey('mode'), isFalse);
    expect(server.printUri(book: true).queryParameters['mode'], 'book');
  });

  test('ui.js 注入当前语言与本地化标签', () async {
    final localized = await LocalReaderServer.start(
      repoRoot: repo.path,
      noteRelativePath: 'docs/note.md',
      markdown: '# 标题',
      title: '演示笔记',
      ui: const {'loading': '正在渲染…', 'footnoteLabel': '脚注'},
      lang: 'zh-CN',
    );
    try {
      final html = await _get(
        Uri.parse('${localized.origin}/reader/index.html'),
      );
      expect(html.status, HttpStatus.ok);
      expect(html.body, contains('<script src="../config/ui.js"></script>'));

      final ui = await _get(Uri.parse('${localized.origin}/config/ui.js'));
      expect(ui.status, HttpStatus.ok);
      expect(ui.headers['content-type'], contains('javascript'));
      expect(ui.headers['cache-control'], contains('no-store'));
      expect(ui.body, contains('window["__PULLREAD_LANG__"] = "zh-CN";'));
      expect(ui.body, contains('"loading":"正在渲染…"'));
      expect(ui.body, contains('"footnoteLabel":"脚注"'));
    } finally {
      await localized.close();
    }
  });

  test('代码块与 Mermaid 提供复制按钮并走剪贴板桥', () async {
    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains('onCopy: function (text)'));
    expect(script.body, contains("post({ type: 'copy', text: text })"));
    final bundle = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-reader.js'),
    );
    expect(bundle.body, contains('code-copy-wrap'));
    expect(bundle.body, contains('code-lang'));

    final css = await _get(Uri.parse('${server.origin}/reader/reader.css'));
    expect(css.status, HttpStatus.ok);
    expect(css.body, contains('.code-copy-wrap'));
    expect(css.body, contains('.code-copy'));
    expect(css.body, contains('.code-lang'));
  });

  test('批注选区桥、高亮重锚定与选区工具条资源齐全', () async {
    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains("type: 'selectionAction'"));
    expect(script.body, contains("type: 'annotationTap'"));
    expect(script.body, contains("type: 'annotationsAnchored'"));
    expect(script.body, contains('function setAnnotations'));
    expect(script.body, contains('function applyAnnotations'));
    expect(script.body, contains('function scrollToAnnotation'));
    expect(script.body, contains('function requestBookmarkExcerpt'));
    expect(script.body, contains('annotation-toolbar'));
    expect(script.body, contains('function setSelectionMenuMode'));
    expect(script.body, contains('function runCurrentSelectionAction'));
    expect(script.body, contains("selectionMenuMode === 'native'"));
    expect(script.body, contains('setSelectionMenuMode: setSelectionMenuMode'));
    expect(
      script.body,
      contains('applySelectionAction: runCurrentSelectionAction'),
    );
    expect(script.body, contains('annotation-toolbar-dock-top'));
    expect(script.body, contains('function setChromeInsets'));
    expect(script.body, contains('setChromeInsets: setChromeInsets'));
    expect(script.body, contains('chromeInsetTop'));

    final css = await _get(Uri.parse('${server.origin}/reader/reader.css'));
    expect(css.status, HttpStatus.ok);
    expect(css.body, contains('mark.annotation-hit'));
    expect(css.body, contains('.annotation-toolbar'));
    expect(css.body, contains('.annotation-hit.color-green'));
    expect(
      css.body,
      contains('.annotation-toolbar.annotation-toolbar-dock-top'),
    );
    expect(
      css.body,
      contains('.annotation-toolbar.annotation-toolbar-dock-bottom'),
    );
    expect(css.body, contains('env(safe-area-inset-top'));
    expect(css.body, contains('--reader-inset-top'));
    expect(css.body, contains('--reader-inset-bottom'));
    expect(css.body, contains('var(--reader-inset-top, 0px)'));
    expect(css.body, contains('scroll-padding-top'));
  });

  test('排版、图片与脚注交互资源齐全', () async {
    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains('setTypography: applyTypography'));
    expect(script.body, contains('function applyWideTable'));
    expect(script.body, contains('setWideTable: applyWideTable'));
    expect(
      script.body,
      contains("classList.toggle('reader-table-wrap', wrap)"),
    );
    expect(script.body, contains('BODY_FONTS'));
    expect(script.body, contains("var initialFontFamily = params.get('ff')"));
    expect(script.body, contains("type: 'imageTap'"));
    expect(script.body, contains('handleFootnoteLink'));
    expect(script.body, contains('footnote-return'));
    expect(script.body, contains('aria-label'));
    expect(script.body, contains('aria-current'));

    final css = await _get(Uri.parse('${server.origin}/reader/reader.css'));
    expect(css.status, HttpStatus.ok);
    expect(css.body, contains('--reader-font-family'));
    expect(css.body, contains('--reader-text-align'));
    expect(css.body, contains('--reader-paragraph-spacing'));
    expect(css.body, contains('--reader-paragraph-indent'));
    expect(css.body, contains('.footnote-return'));
    expect(css.body, contains('.footnote-target'));
    expect(css.body, contains('.book-edge::before'));
    expect(css.body, contains('cursor: zoom-in'));
    expect(css.body, contains('.reader-table-wrap .table-scroll table'));
    expect(css.body, contains('overflow-wrap: anywhere'));
    final kitCss = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-reader.css'),
    );
    expect(kitCss.body, contains('.footnotes-title'));
  });

  test('返回当前笔记正文与相对路径基准地址', () async {
    final response = await _get(
      Uri.parse('${server.origin}/api/note?path=docs/note.md'),
    );
    expect(response.status, HttpStatus.ok);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    expect(json['markdown'], contains('data-x="a > b"'));
    expect(json['title'], '演示笔记');
    expect(json['meta'], {
      'tags': ['flutter', '笔记'],
      'date': '2026-12-17',
      'author': '张三',
      'description': '演示摘要',
      'cover': 'docs/a.png',
    });
    expect(json['noteBaseUrl'], '${server.origin}/repo/docs/');
    expect(json['repoBaseUrl'], '${server.origin}/repo/');
    final generatedCover = json['generatedCover'] as Map<String, dynamic>;
    expect(generatedCover['base'], matches(RegExp(r'^#[0-9a-f]{6}$')));
    expect(generatedCover['initial'], '演');
  });

  test('notebook 单篇内嵌图片改写到侧存储路由并受 token 保护', () async {
    final pngBytes = [137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3];
    final markdown = IpynbConverter.toMarkdown(
      jsonEncode({
        'cells': [
          {
            'cell_type': 'code',
            'source': ['plot()'],
            'outputs': [
              {
                'output_type': 'display_data',
                'data': {
                  'image/png': base64Encode(pngBytes),
                  'text/plain': ['<Figure size 640x480 with 1 Axes>'],
                },
              },
              {
                'output_type': 'display_data',
                'data': {
                  'image/svg+xml': [
                    '<svg xmlns="http://www.w3.org/2000/svg">'
                        '<rect width="1" height="1"/></svg>',
                  ],
                },
              },
            ],
          },
        ],
        'metadata': {
          'language_info': {'name': 'python'},
        },
        'nbformat': 4,
      }),
    );
    final notebookServer = await LocalReaderServer.start(
      repoRoot: repo.path,
      noteRelativePath: 'docs/nb.ipynb',
      markdown: markdown,
      title: 'Notebook',
    );
    try {
      final res = await _get(Uri.parse('${notebookServer.origin}/api/note'));
      expect(res.status, HttpStatus.ok);
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final served = json['markdown'] as String;
      expect(markdown, contains(IpynbImageStore.scheme));
      expect(served, isNot(contains(IpynbImageStore.scheme)));
      expect(served, isNot(contains('<Figure size')));
      final refs = RegExp(r'!\[[^\]]*\]\(([^)]+)\)')
          .allMatches(served)
          .map((m) => m.group(1)!)
          .toList();
      expect(refs, hasLength(2));
      expect(refs.every((ref) => ref.startsWith('../../ipynb/')), isTrue);

      final base = Uri.parse(json['noteBaseUrl'] as String);
      final pngRes = await _get(base.resolve(refs.first));
      expect(pngRes.status, HttpStatus.ok);
      expect(pngRes.headers['content-type'], startsWith('image/png'));
      expect(pngRes.bytes, pngBytes);
      expect(pngRes.headers['x-content-type-options'], 'nosniff');
      expect(pngRes.headers['cache-control'], contains('no-store'));

      final svgRes = await _get(base.resolve(refs.last));
      expect(svgRes.status, HttpStatus.ok);
      expect(svgRes.headers['content-type'], startsWith('image/svg+xml'));
      expect(svgRes.headers['content-security-policy'], isNotNull);

      for (final bad in [
        'deadbeefdeadbeef.png',
        '0000000000000000.svg',
        'not-a-key.png',
        '..%2F..%2Fetc%2Fpasswd',
      ]) {
        final response = await _get(
          Uri.parse('${notebookServer.origin}/ipynb/$bad'),
        );
        expect(response.status, HttpStatus.notFound, reason: bad);
      }
    } finally {
      await notebookServer.close();
    }
  });

  test('notebook 根目录图片使用同级相对引用', () async {
    final bytes = [4, 3, 2, 1, 9];
    final markdown = IpynbConverter.toMarkdown(
      jsonEncode({
        'cells': [
          {
            'cell_type': 'code',
            'source': ['img'],
            'outputs': [
              {
                'output_type': 'display_data',
                'data': {'image/png': base64Encode(bytes)},
              },
            ],
          },
        ],
        'metadata': {
          'language_info': {'name': 'python'},
        },
        'nbformat': 4,
      }),
    );
    final notebookServer = await LocalReaderServer.start(
      repoRoot: repo.path,
      noteRelativePath: 'root.ipynb',
      markdown: markdown,
      title: 'Root Notebook',
    );
    try {
      final res = await _get(Uri.parse('${notebookServer.origin}/api/note'));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final served = json['markdown'] as String;
      final ref = RegExp(r'!\[[^\]]*\]\(([^)]+)\)')
          .firstMatch(served)!
          .group(1)!;
      expect(ref, startsWith('../ipynb/'));
      final base = Uri.parse(json['noteBaseUrl'] as String);
      final imgRes = await _get(base.resolve(ref));
      expect(imgRes.status, HttpStatus.ok);
      expect(imgRes.bytes, bytes);
    } finally {
      await notebookServer.close();
    }
  });

  test('读取仓库内图片', () async {
    final response = await _get(Uri.parse('${server.origin}/repo/docs/a.png'));
    expect(response.status, HttpStatus.ok);
    expect(response.headers['content-type'], startsWith('image/png'));
    expect(response.headers['accept-ranges'], 'bytes');
    expect(response.headers['content-range'], isNull);
    expect(response.bytes, [1, 2, 3, 4]);
  });

  test('媒体响应按 Range 返回 206 与 Content-Range', () async {
    Future<_Response> range(String value) => _get(
      Uri.parse('${server.origin}/repo/docs/a.png'),
      headers: {HttpHeaders.rangeHeader: value},
    );

    final middle = await range('bytes=1-2');
    expect(middle.status, HttpStatus.partialContent);
    expect(middle.headers['accept-ranges'], 'bytes');
    expect(middle.headers['content-range'], 'bytes 1-2/4');
    expect(middle.headers['content-length'], '2');
    expect(middle.bytes, [2, 3]);

    final openEnded = await range('bytes=2-');
    expect(openEnded.status, HttpStatus.partialContent);
    expect(openEnded.headers['content-range'], 'bytes 2-3/4');
    expect(openEnded.bytes, [3, 4]);

    final suffix = await range('bytes=-2');
    expect(suffix.status, HttpStatus.partialContent);
    expect(suffix.headers['content-range'], 'bytes 2-3/4');
    expect(suffix.bytes, [3, 4]);

    final suffixTooLong = await range('bytes=-99');
    expect(suffixTooLong.status, HttpStatus.partialContent);
    expect(suffixTooLong.headers['content-range'], 'bytes 0-3/4');
    expect(suffixTooLong.bytes, [1, 2, 3, 4]);

    final clamped = await range('bytes=2-99');
    expect(clamped.status, HttpStatus.partialContent);
    expect(clamped.headers['content-range'], 'bytes 2-3/4');
    expect(clamped.bytes, [3, 4]);
  });

  test('非法、多段或越界 Range 返回 416', () async {
    Future<_Response> range(String value) => _get(
      Uri.parse('${server.origin}/repo/docs/a.png'),
      headers: {HttpHeaders.rangeHeader: value},
    );

    for (final header in [
      'bytes=4-',
      'bytes=4-5',
      'bytes=3-1',
      'bytes=0-1,2-3',
      'bytes=abc',
      'bytes=-',
      'bytes=-0',
      'items=0-1',
    ]) {
      final response = await range(header);
      expect(
        response.status,
        HttpStatus.requestedRangeNotSatisfiable,
        reason: header,
      );
      expect(response.headers['accept-ranges'], 'bytes', reason: header);
      expect(response.headers['content-range'], 'bytes */4', reason: header);
      expect(response.body, 'Range Not Satisfiable', reason: header);
    }
  });

  test('空媒体文件全量读取返回 200 且 Range 为 416', () async {
    await File(p.join(repo.path, 'docs', 'empty.mp4')).writeAsBytes(const []);
    final full = await _get(Uri.parse('${server.origin}/repo/docs/empty.mp4'));
    expect(full.status, HttpStatus.ok);
    expect(full.headers['accept-ranges'], 'bytes');
    expect(full.headers['content-length'], '0');
    expect(full.bytes, isEmpty);

    final range = await _get(
      Uri.parse('${server.origin}/repo/docs/empty.mp4'),
      headers: {HttpHeaders.rangeHeader: 'bytes=0-'},
    );
    expect(range.status, HttpStatus.requestedRangeNotSatisfiable);
    expect(range.headers['accept-ranges'], 'bytes');
    expect(range.headers['content-range'], 'bytes */0');
  });

  test('拒绝仓库内非媒体文件', () async {
    final response = await _get(
      Uri.parse('${server.origin}/repo/docs/notes.txt'),
    );
    expect(response.status, HttpStatus.forbidden);
  });

  test('拒绝路径穿越到仓库外', () async {
    final escaped = p.basename(outside.path);
    final response = await _get(
      Uri.parse('${server.origin}/repo/..%2F..%2F$escaped%2Fleak.png'),
    );
    expect(response.status, anyOf(HttpStatus.forbidden, HttpStatus.notFound));
    expect(response.body, isNot(contains('999')));
  });

  test('拒绝指向仓库外的软链接', () async {
    final link = Link(p.join(repo.path, 'docs', 'escape.png'));
    await link.create(p.join(outside.path, 'leak.png'));
    final response = await _get(
      Uri.parse('${server.origin}/repo/docs/escape.png'),
    );
    expect(response.status, anyOf(HttpStatus.forbidden, HttpStatus.notFound));
    expect(response.bytes, isNot(contains(9)));
  });

  test('拒绝绝对路径与目录请求', () async {
    final absolute = await _get(
      Uri.parse('${server.origin}/repo//etc/passwd.png'),
    );
    expect(absolute.status, anyOf(HttpStatus.forbidden, HttpStatus.notFound));
    final directory = await _get(Uri.parse('${server.origin}/repo/docs'));
    expect(directory.status, HttpStatus.forbidden);
  });

  test('打开页 URL 携带排版参数', () async {
    final uri = server.documentUri(
      dark: true,
      fontSize: 18,
      lineHeight: 1.6,
      pageMargin: 24,
      fraction: 0.5,
      heading: 2,
      anchor: 'intro',
      fontFamily: 'serif',
      textAlign: 'justify',
      paragraphSpacing: 1.2,
      paragraphIndent: 1.5,
    );
    expect(uri.path, endsWith('/reader/index.html'));
    final query = uri.queryParameters;
    expect(query['path'], 'docs/note.md');
    expect(query['theme'], 'dark');
    expect(query['font'], '18');
    expect(query['lh'], '1.60');
    expect(query['margin'], '24');
    expect(query['progress'], '0.5000');
    expect(query['heading'], '2');
    expect(query['anchor'], 'intro');
    expect(query['ff'], 'serif');
    expect(query['align'], 'justify');
    expect(query['ps'], '1.20');
    expect(query['pi'], '1.50');
  });

  test('snippet 模式携带参数并上报正文实际高度', () async {
    final uri = server.documentUri(
      dark: false,
      fontSize: 16,
      lineHeight: 1.75,
      pageMargin: 16,
      fraction: 0,
      heading: -1,
      snippet: true,
    );
    expect(uri.queryParameters['snippet'], '1');
    final normal = server.documentUri(
      dark: false,
      fontSize: 16,
      lineHeight: 1.75,
      pageMargin: 16,
      fraction: 0,
      heading: -1,
    );
    expect(normal.queryParameters.containsKey('snippet'), isFalse);

    final script = await _get(Uri.parse('${server.origin}/reader/reader.js'));
    expect(
      script.body,
      contains("document.body.classList.add('reader-snippet')"),
    );
    expect(script.body, contains('function measureSnippetHeight'));
    expect(script.body, contains("type: 'contentHeight'"));
    final css = await _get(Uri.parse('${server.origin}/reader/reader.css'));
    expect(css.body, contains('body.reader-snippet'));
  });

  test('样式表用变量承接行距与页边距', () async {
    final response = await _get(
      Uri.parse('${server.origin}/reader/reader.css'),
    );
    expect(response.status, HttpStatus.ok);
    expect(response.body, contains('--reader-line-height'));
    expect(
      response.body,
      contains('padding: calc(10px + var(--reader-inset-top, 0px))'),
    );
  });

  group('Pages 模式书站', () {
    late Directory bookRepo;

    setUp(() async {
      bookRepo = await Directory.systemTemp.createTemp('pullread-book-site-');
      await File(p.join(bookRepo.path, 'README.md'))
          .writeAsString('# 书首页\n\n欢迎阅读。');
      await Directory(p.join(bookRepo.path, 'docs')).create();
      await File(p.join(bookRepo.path, 'docs', 'ch1.md')).writeAsString(
        '---\ntitle: 第一章标题\ndate: 2026-12-17\nauthor: 作者\n'
        'description: 章节摘要\ncover: ch1.png\ntags:\n  - 章节\n  - 测试\n'
        '---\n# 第一章\n\n'
        '关键词正文 <div data-x="a > b">嵌套 HTML</div>',
      );
      await File(p.join(bookRepo.path, 'docs', 'ch2.mdx'))
          .writeAsString("import X from './x'\n# 第二章\n\n另一段关键词");
      await File(p.join(bookRepo.path, 'docs', 'ch1.png'))
          .writeAsBytes([5, 6, 7]);
    });

    tearDown(() async {
      await bookRepo.delete(recursive: true);
    });

    Future<(LocalReaderServer, BookSite)> startSite({
      bool obsidianCompat = false,
      Map<String, String> ui = const {},
    }) async {
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: '',
          title: '测试书站',
          author: '测试作者',
          description: '测试简介',
          coverPath: 'docs/ch1.png',
          source: BookOutlineSource.summary,
          chapters: [
            BookChapter(title: '第一章', path: 'docs/ch1.md'),
            BookChapter(title: '第二章', path: 'docs/ch2.mdx'),
          ],
        ),
        homePath: 'README.md',
        numbering: true,
        initialPath: 'docs/ch1.md',
      );
      final bookServer = await LocalReaderServer.startBook(
        repoRoot: bookRepo.path,
        site: site,
        obsidianCompat: obsidianCompat,
        ui: ui,
      );
      return (bookServer, site);
    }

    test('站点元数据、页面按需读取与相对媒体基准', () async {
      final (bookServer, _) = await startSite();
      try {
        final siteRes = await _get(Uri.parse('${bookServer.origin}/api/site'));
        expect(siteRes.status, HttpStatus.ok);
        final siteJson = jsonDecode(siteRes.body) as Map<String, dynamic>;
        expect(siteJson['mode'], 'book');
        expect(siteJson['title'], '测试书站');
        expect(siteJson['homePath'], 'README.md');
        expect(siteJson['initialPath'], 'docs/ch1.md');
        expect(siteJson['numbering'], isTrue);
        expect(siteJson['author'], '测试作者');
        expect(siteJson['description'], '测试简介');
        expect(siteJson['coverUrl'], '${bookServer.origin}/repo/docs/ch1.png');
        expect(siteJson['bookBaseUrl'], '${bookServer.origin}/repo/');
        final generatedCover =
            siteJson['generatedCover'] as Map<String, dynamic>;
        expect(generatedCover['base'], matches(RegExp(r'^#[0-9a-f]{6}$')));
        expect(generatedCover['second'], matches(RegExp(r'^#[0-9a-f]{6}$')));
        expect(generatedCover['accent'], matches(RegExp(r'^#[0-9a-f]{6}$')));
        expect(generatedCover['initial'], isNotEmpty);
        final pages = siteJson['pages'] as List<dynamic>;
        expect(pages, hasLength(3));
        expect((pages.first as Map)['route'], '');
        expect((pages.first as Map)['isHome'], isTrue);
        expect((pages[1] as Map)['route'], 'docs/ch1');
        expect((pages[1] as Map)['number'], '1');

        final pageRes = await _get(
          Uri.parse('${bookServer.origin}/api/page?path=docs/ch1.md'),
        );
        expect(pageRes.status, HttpStatus.ok);
        final pageJson = jsonDecode(pageRes.body) as Map<String, dynamic>;
        expect(pageJson['title'], '第一章标题');
        expect(pageJson['chapterTitle'], '第一章');
        expect(pageJson['path'], 'docs/ch1.md');
        expect(pageJson['route'], 'docs/ch1');
        expect(pageJson['index'], 1);
        expect(pageJson['markdown'], contains('关键词正文'));
        expect(pageJson['markdown'], contains('data-x="a > b"'));
        expect(pageJson['markdown'], isNot(contains('title:')));
        expect(pageJson['meta'], {
          'tags': ['章节', '测试'],
          'date': '2026-12-17',
          'author': '作者',
          'description': '章节摘要',
          'cover': 'ch1.png',
        });
        expect((pageJson['prev'] as Map)['route'], '');
        expect((pageJson['next'] as Map)['route'], 'docs/ch2');
        expect(pageJson['noteBaseUrl'], '${bookServer.origin}/repo/docs/');

        final mdxRes = await _get(
          Uri.parse('${bookServer.origin}/api/page?path=docs/ch2.mdx'),
        );
        expect(mdxRes.status, HttpStatus.ok);
        final mdxJson = jsonDecode(mdxRes.body) as Map<String, dynamic>;
        expect(mdxJson['markdown'], contains('第二章'));
        expect(mdxJson['markdown'], isNot(contains('import X')));

        final imgRes = await _get(
          Uri.parse('${bookServer.origin}/repo/docs/ch1.png'),
        );
        expect(imgRes.status, HttpStatus.ok);
        expect(imgRes.bytes, [5, 6, 7]);
      } finally {
        await bookServer.close();
      }
    });

    test('docsify basePath、alias 与 homepage 元数据', () async {
      await Directory(p.join(bookRepo.path, 'site', 'content'))
          .create(recursive: true);
      await File(p.join(bookRepo.path, 'site', 'content', 'start.md'))
          .writeAsString('# Start\n');
      await File(p.join(bookRepo.path, 'site', 'content', 'intro.md'))
          .writeAsString('# Intro\n');
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: 'site',
          title: 'Docsify Book',
          source: BookOutlineSource.sidebar,
          format: BookFormat.docsify,
          homepagePath: 'site/content/start.md',
          docsify: DocsifyConfig(
            sidebarFile: '_sidebar.md',
            loadSidebar: true,
            basePath: '/content/',
            homepage: 'start',
            alias: {'/old': '/intro'},
          ),
          chapters: [
            BookChapter(title: 'Start', path: 'site/content/start.md'),
            BookChapter(title: 'Intro', path: 'site/content/intro.md'),
          ],
        ),
      );
      final bookServer = await LocalReaderServer.startBook(
        repoRoot: bookRepo.path,
        site: site,
      );
      try {
        expect(site.contentBasePath, 'site/content');
        final siteRes = await _get(Uri.parse('${bookServer.origin}/api/site'));
        final siteJson = jsonDecode(siteRes.body) as Map<String, dynamic>;
        expect(siteJson['contentBasePath'], 'site/content');
        expect(
          siteJson['bookBaseUrl'],
          '${bookServer.origin}/repo/site/content/',
        );
        expect(siteJson['homepageRoute'], '');
        expect(siteJson['aliases'], {'/old': '/intro'});

        final aliased = await _get(
          Uri.parse('${bookServer.origin}/api/page?route=old'),
        );
        expect(aliased.status, HttpStatus.ok);
        final pageJson = jsonDecode(aliased.body) as Map<String, dynamic>;
        expect(pageJson['path'], 'site/content/intro.md');
        expect(
          pageJson['noteBaseUrl'],
          '${bookServer.origin}/repo/site/content/',
        );
      } finally {
        await bookServer.close();
      }
    });

    test('拒绝书单外路径与缺失参数', () async {
      final (bookServer, _) = await startSite();
      try {
        final traversal = await _get(
          Uri.parse(
            '${bookServer.origin}/api/page?path=${Uri.encodeComponent('../secret.md')}',
          ),
        );
        expect(traversal.status, HttpStatus.notFound);
        final missing = await _get(Uri.parse('${bookServer.origin}/api/page'));
        expect(missing.status, HttpStatus.badRequest);
        final note = await _get(Uri.parse('${bookServer.origin}/api/note'));
        expect(note.status, HttpStatus.notFound);
      } finally {
        await bookServer.close();
      }
    });

    test('AI 生成的虚拟章节按需读取并进入全文检索', () async {
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: 'ai-books/demo',
          title: 'AI 电子书',
          source: BookOutlineSource.user,
          chapters: [
            BookChapter(
              title: '生成章节',
              path: 'ai-books/demo/01-intro.md',
              content: '# 生成章节\n\n这是保存在 .meta 中的独特生成正文。',
            ),
          ],
        ),
        initialPath: 'ai-books/demo/01-intro.md',
      );
      final bookServer = await LocalReaderServer.startBook(
        repoRoot: bookRepo.path,
        site: site,
      );
      try {
        final pageRes = await _get(
          Uri.parse(
            '${bookServer.origin}/api/page?path='
            '${Uri.encodeComponent('ai-books/demo/01-intro.md')}',
          ),
        );
        expect(pageRes.status, HttpStatus.ok);
        final pageJson = jsonDecode(pageRes.body) as Map<String, dynamic>;
        expect(pageJson['missing'], isNot(true));
        expect(pageJson['markdown'], contains('独特生成正文'));
        expect(pageJson['chapterTitle'], '生成章节');

        final searchRes = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('独特生成正文')}',
          ),
        );
        expect(searchRes.status, HttpStatus.ok);
        final searchJson = jsonDecode(searchRes.body) as Map<String, dynamic>;
        final results = searchJson['results'] as List<dynamic>;
        expect(results, hasLength(1));
        expect((results.first as Map)['path'], 'ai-books/demo/01-intro.md');
        expect(
          File(p.join(bookRepo.path, 'ai-books', 'demo', '01-intro.md'))
              .existsSync(),
          isFalse,
        );
      } finally {
        await bookServer.close();
      }
    });

    test('全书检索覆盖标题与正文并给出行内摘要', () async {
      final (bookServer, _) = await startSite();
      try {
        final res = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('关键词')}',
          ),
        );
        expect(res.status, HttpStatus.ok);
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final results = json['results'] as List<dynamic>;
        expect(results, hasLength(2));
        expect((results.first as Map)['path'], 'docs/ch1.md');
        expect((results.first as Map)['count'], 1);
        expect((results.first as Map)['snippet'], contains('关键词'));

        final titleRes = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('第二章')}',
          ),
        );
        final titleJson = jsonDecode(titleRes.body) as Map<String, dynamic>;
        final titleResults = titleJson['results'] as List<dynamic>;
        expect(titleResults, isNotEmpty);
        expect((titleResults.first as Map)['route'], 'docs/ch2');

        final emptyRes = await _get(
          Uri.parse('${bookServer.origin}/api/search?q='),
        );
        final emptyJson = jsonDecode(emptyRes.body) as Map<String, dynamic>;
        expect(emptyJson['results'], isEmpty);
      } finally {
        await bookServer.close();
      }
    });

    test('site 返回本地化标签、章节文件缺失时返回结构化占位', () async {
      final (bookServer, _) = await startSite(
        ui: const {'loadingChapter': 'Loading chapter…', 'retry': 'Retry'},
      );
      try {
        final siteRes = await _get(Uri.parse('${bookServer.origin}/api/site'));
        final siteJson = jsonDecode(siteRes.body) as Map<String, dynamic>;
        expect(siteJson['homeTargetPath'], 'README.md');
        expect(siteJson['ui'], {
          'loadingChapter': 'Loading chapter…',
          'retry': 'Retry',
        });

        await File(p.join(bookRepo.path, 'docs', 'ch2.mdx')).delete();
        final missingRes = await _get(
          Uri.parse('${bookServer.origin}/api/page?path=docs/ch2.mdx'),
        );
        expect(missingRes.status, HttpStatus.ok);
        final missing = jsonDecode(missingRes.body) as Map<String, dynamic>;
        expect(missing['missing'], isTrue);
        expect(missing['path'], 'docs/ch2.mdx');
        expect(missing['markdown'], '');
        expect((missing['prev'] as Map)['path'], 'docs/ch1.md');
        expect(missing['next'], isNull);
      } finally {
        await bookServer.close();
      }
    });

    test('全书检索给出首个命中位置比例，供跨章跳转', () async {
      final (bookServer, _) = await startSite();
      try {
        final res = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('关键词')}',
          ),
        );
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final results = json['results'] as List<dynamic>;
        final first = results.first as Map<String, dynamic>;
        final fraction = first['hitFraction'] as num;
        expect(fraction, greaterThan(0));
        expect(fraction, lessThan(1));

        final titleRes = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('第二章')}',
          ),
        );
        final titleJson = jsonDecode(titleRes.body) as Map<String, dynamic>;
        final titleHit =
            (titleJson['results'] as List<dynamic>).first
                as Map<String, dynamic>;
        expect(titleHit['route'], 'docs/ch2');
        if ((titleHit['count'] as int) > 0) {
          expect(titleHit['hitFraction'], isA<num>());
        }
      } finally {
        await bookServer.close();
      }
    });

    test('notebook 章节按 Markdown 转换后返回并带内嵌图', () async {
      final pngBytes = [137, 80, 78, 71, 7, 8, 9];
      await File(p.join(bookRepo.path, 'docs', 'nb.ipynb')).writeAsString(
        jsonEncode({
          'cells': [
            {
              'cell_type': 'markdown',
              'source': ['# Notebook 章节\n', r'公式 $a^2+b^2$'],
            },
            {
              'cell_type': 'code',
              'source': ['print(1)'],
              'outputs': [
                {
                  'output_type': 'stream',
                  'text': ['1\n'],
                },
              ],
            },
            {
              'cell_type': 'code',
              'source': ['plot()'],
              'outputs': [
                {
                  'output_type': 'display_data',
                  'data': {'image/png': base64Encode(pngBytes)},
                },
              ],
            },
          ],
          'metadata': {
            'language_info': {'name': 'python'},
          },
          'nbformat': 4,
        }),
      );
      final site = BookSite.fromOutline(
        outline: const BookOutline(
          rootPath: '',
          title: '测试书站',
          source: BookOutlineSource.summary,
          chapters: [BookChapter(title: 'Notebook', path: 'docs/nb.ipynb')],
        ),
      );
      final bookServer = await LocalReaderServer.startBook(
        repoRoot: bookRepo.path,
        site: site,
      );
      try {
        // 先检索（跳过图片解码），再打开页面（需要图片引用），验证缓存互不污染。
        final searchRes = await _get(
          Uri.parse(
            '${bookServer.origin}/api/search?q='
            '${Uri.encodeComponent('Notebook')}',
          ),
        );
        expect(searchRes.status, HttpStatus.ok);
        final searchJson = jsonDecode(searchRes.body) as Map<String, dynamic>;
        expect(searchJson['results'], isNotEmpty);

        final res = await _get(
          Uri.parse('${bookServer.origin}/api/page?path=docs/nb.ipynb'),
        );
        expect(res.status, HttpStatus.ok);
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final markdown = json['markdown'] as String;
        expect(markdown, contains('# Notebook 章节'));
        expect(markdown, contains('```python\nprint(1)\n```'));
        expect(markdown, contains('```\n1\n```'));
        expect(markdown, isNot(contains(IpynbImageStore.scheme)));
        final ref = RegExp(r'!\[[^\]]*\]\(([^)]+)\)')
            .firstMatch(markdown)!
            .group(1)!;
        expect(ref, startsWith('../../ipynb/'));
        final base = Uri.parse(json['noteBaseUrl'] as String);
        final imageRes = await _get(base.resolve(ref));
        expect(imageRes.status, HttpStatus.ok);
        expect(imageRes.headers['content-type'], startsWith('image/png'));
        expect(imageRes.bytes, pngBytes);
      } finally {
        await bookServer.close();
      }
    });

    test('Pages 模式资源包含预加载、目录定位、缺失占位与搜索跳转', () async {
      final (bookServer, _) = await startSite();
      try {
        final script = await _get(
          Uri.parse('${bookServer.origin}/reader/reader.js'),
        );
        expect(script.body, contains('function preloadNextChapter'));
        expect(script.body, contains('function ensureActiveTocVisible'));
        expect(script.body, contains('renderMissingChapter'));
        expect(script.body, contains('pendingFindQuery'));
        expect(script.body, contains("ready.search = searchQuery"));
        final css = await _get(
          Uri.parse('${bookServer.origin}/reader/reader.css'),
        );
        expect(css.body, contains('.book-missing'));
        expect(css.body, contains('.book-page-loading'));
        expect(css.body, contains('@keyframes pullread-loading'));
      } finally {
        await bookServer.close();
      }
    });

    test('Obsidian 兼容开启时章节正文转换双链、嵌入与行内标签', () async {
      await File(p.join(bookRepo.path, 'docs', 'ch1.md'))
          .writeAsString('# 第一章\n\n[[第二章|别名]] ![[ch1.png]] #章节');
      final (bookServer, _) = await startSite(obsidianCompat: true);
      try {
        final pageRes = await _get(
          Uri.parse('${bookServer.origin}/api/page?path=docs/ch1.md'),
        );
        expect(pageRes.status, HttpStatus.ok);
        final pageJson = jsonDecode(pageRes.body) as Map<String, dynamic>;
        final markdown = pageJson['markdown'] as String;
        expect(markdown, contains('[别名](%E7%AC%AC%E4%BA%8C%E7%AB%A0.md)'));
        expect(markdown, contains('![ch1.png](ch1.png)'));
        expect(markdown, contains('[#章节](pullread-tag:%E7%AB%A0%E8%8A%82)'));
      } finally {
        await bookServer.close();
      }
    });

    test('bookUri 携带站点、路由与排版参数', () async {
      final (bookServer, _) = await startSite();
      try {
        final uri = bookServer.bookUri(
          dark: true,
          fontSize: 20,
          lineHeight: 1.6,
          pageMargin: 24,
          route: 'docs/ch1',
          fraction: 0.25,
          heading: 3,
          anchor: 'intro',
          fontFamily: 'sans',
          textAlign: 'justify',
          paragraphSpacing: 0.8,
          paragraphIndent: 2,
        );
        expect(uri.path, endsWith('/reader/index.html'));
        final query = uri.queryParameters;
        expect(query['site'], '1');
        expect(query['page'], 'docs/ch1');
        expect(query['theme'], 'dark');
        expect(query['font'], '20');
        expect(query['lh'], '1.60');
        expect(query['margin'], '24');
        expect(query['progress'], '0.2500');
        expect(query['heading'], '3');
        expect(query['anchor'], 'intro');
        expect(query['ff'], 'sans');
        expect(query['align'], 'justify');
        expect(query['ps'], '0.80');
        expect(query['pi'], '2.00');
      } finally {
        await bookServer.close();
      }
    });
  });

  test('随机 token 不匹配时返回 404', () async {
    final origin = Uri.parse(server.origin);
    final response = await _get(
      Uri.parse(
        'http://127.0.0.1:${origin.port}/t/wrong-token/reader/index.html',
      ),
    );
    expect(response.status, HttpStatus.notFound);
  });
}

class _Response {
  const _Response(this.status, this.headers, this.bytes);

  final int status;
  final Map<String, String> headers;
  final List<int> bytes;

  String get body => utf8.decode(bytes, allowMalformed: true);
}

Future<_Response> _get(Uri uri, {Map<String, String>? headers}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    headers?.forEach((name, value) => request.headers.set(name, value));
    final response = await request.close();
    final responseHeaders = <String, String>{};
    final bytes = await response.fold<List<int>>(
      <int>[],
      (all, chunk) => all..addAll(chunk),
    );
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = values.join(', ');
    });
    return _Response(response.statusCode, responseHeaders, bytes);
  } finally {
    client.close(force: true);
  }
}
