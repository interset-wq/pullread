import 'dart:convert';
import 'dart:io';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/code_view.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';
import 'package:pullread/src/ui/reader/standalone_preview_policy.dart';
import 'package:pullread/src/ui/standalone_preview_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('standalone preview navigation policy', () {
    final root = Uri.parse('http://127.0.0.1:4567/t/token/preview/');

    test('allows only same-origin preview paths in the main frame', () {
      expect(
        standalonePreviewNavigation(
          Uri.parse('http://127.0.0.1:4567/t/token/preview/docs/a.html'),
          previewRoot: root,
          isMainFrame: true,
        ),
        StandalonePreviewNavigation.allow,
      );
      expect(
        standalonePreviewNavigation(
          Uri.parse('http://127.0.0.1:4567/t/token/repo/img.png'),
          previewRoot: root,
          isMainFrame: true,
        ),
        StandalonePreviewNavigation.block,
      );
      expect(
        standalonePreviewNavigation(
          Uri.parse('http://127.0.0.1:4567/t/other-token/preview/a.html'),
          previewRoot: root,
          isMainFrame: true,
        ),
        StandalonePreviewNavigation.block,
      );
      for (final url in [
        'http://127.0.0.1:4567/t/token/preview/../api/note',
        'http://127.0.0.1:4567/t/token/preview/docs/a%2Fb.html',
        'http://127.0.0.1:4567/t/token/preview/docs/..%2F..%2Fsecret.png',
      ]) {
        expect(
          standalonePreviewNavigation(
            Uri.parse(url),
            previewRoot: root,
            isMainFrame: true,
          ),
          StandalonePreviewNavigation.block,
          reason: url,
        );
      }
    });

    test(
      'opens external links outside and blocks subframes/unknown schemes',
      () {
        for (final url in [
          'https://example.com/page',
          'http://example.com/',
          'mailto:user@example.com',
          'tel:+123456',
        ]) {
          expect(
            standalonePreviewNavigation(
              Uri.parse(url),
              previewRoot: root,
              isMainFrame: true,
            ),
            StandalonePreviewNavigation.openExternal,
            reason: url,
          );
        }
        for (final url in [
          'file:///etc/passwd',
          'javascript:alert(1)',
          'data:text/html,hello',
          'intent://scan',
        ]) {
          expect(
            standalonePreviewNavigation(
              Uri.parse(url),
              previewRoot: root,
              isMainFrame: true,
            ),
            StandalonePreviewNavigation.block,
            reason: url,
          );
        }
        expect(
          standalonePreviewNavigation(
            Uri.parse('http://127.0.0.1:4567/t/token/preview/docs/a.html'),
            previewRoot: root,
            isMainFrame: false,
          ),
          StandalonePreviewNavigation.block,
        );
      },
    );

    test('CSP disables scripts by default and limits everything to self', () {
      final disabled = standalonePreviewCsp(allowScripts: false);
      expect(disabled, contains("script-src 'none'"));
      expect(disabled, contains("object-src 'none'"));
      expect(disabled, contains("form-action 'none'"));
      expect(disabled, isNot(contains('unsafe-eval')));
      final enabled = standalonePreviewCsp(allowScripts: true);
      expect(enabled, contains("script-src 'self' 'unsafe-inline'"));
      expect(enabled, contains("frame-src 'none'"));
      expect(enabled, isNot(contains('script-src none')));
    });
  });

  group('standalone preview server', () {
    HttpOverrides.global = null;

    late Directory repo;
    late Directory outside;
    late LocalReaderServer server;

    setUp(() async {
      repo = await Directory.systemTemp.createTemp('pullread-preview-repo-');
      outside = await Directory.systemTemp.createTemp(
        'pullread-preview-outside-',
      );
      final docs = Directory(p.join(repo.path, 'docs'));
      await docs.create(recursive: true);
      await File(p.join(docs.path, 'demo.html')).writeAsString(
        '<!doctype html><html><body><h1>Hello</h1>'
        '<link rel="stylesheet" href="style.css">'
        '<script src="app.js"></script>'
        '<a href="https://example.com">out</a></body></html>',
      );
      await File(p.join(docs.path, 'style.css'))
          .writeAsString('body{color:red}');
      await File(p.join(docs.path, 'app.js'))
          .writeAsString("console.log('ok')");
      await File(p.join(docs.path, 'secret.txt')).writeAsString('secret');
      await File(p.join(docs.path, '.env')).writeAsString('TOKEN=secret');
      await File(p.join(docs.path, 'logo.png')).writeAsBytes([1, 2, 3, 4]);
      await File(p.join(docs.path, 'gbk.html'))
          .writeAsBytes(gbk.encode('<html><body><h1>你好</h1></body></html>'));
      await File(p.join(docs.path, 'diagram.svg')).writeAsString(
        '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
        '<rect width="10" height="10"/></svg>',
      );
      await File(p.join(outside.path, 'leak.png')).writeAsBytes([9, 9, 9]);
      server = await LocalReaderServer.startStandalonePreview(
        repoRoot: repo.path,
        relativePath: 'docs/demo.html',
      );
    });

    tearDown(() async {
      await server.close();
      if (repo.existsSync()) repo.deleteSync(recursive: true);
      if (outside.existsSync()) outside.deleteSync(recursive: true);
    });

    test('serves HTML with CSP matching the script permission', () async {
      final disabledUri = server.standalonePreviewUri(allowScripts: false);
      expect(disabledUri.path, endsWith('/preview/docs/demo.html'));
      expect(disabledUri.queryParameters['scripts'], '0');
      final disabled = await _get(disabledUri);
      expect(disabled.status, HttpStatus.ok);
      expect(disabled.headers['content-type'], contains('text/html'));
      expect(disabled.headers['cache-control'], contains('no-store'));
      expect(disabled.headers['x-content-type-options'], 'nosniff');
      expect(
        disabled.headers['content-security-policy'],
        contains("script-src 'none'"),
      );
      expect(disabled.body, contains('<h1>Hello</h1>'));

      final enabled = await _get(
        server.standalonePreviewUri(allowScripts: true),
      );
      expect(enabled.status, HttpStatus.ok);
      expect(
        enabled.headers['content-security-policy'],
        contains("script-src 'self' 'unsafe-inline'"),
      );
    });

    test(
      'serves whitelisted assets and blocks secrets, dotfiles and traversal',
      () async {
        final css = await _get(
          Uri.parse('${server.origin}/preview/docs/style.css'),
        );
        expect(css.status, HttpStatus.ok);
        expect(css.headers['content-type'], contains('text/css'));
        expect(css.body, contains('color:red'));

        final js = await _get(
          Uri.parse('${server.origin}/preview/docs/app.js'),
        );
        expect(js.status, HttpStatus.ok);
        expect(js.headers['content-type'], contains('javascript'));

        final png = await _get(
          Uri.parse('${server.origin}/preview/docs/logo.png'),
        );
        expect(png.status, HttpStatus.ok);
        expect(png.headers['content-type'], contains('image/png'));
        expect(png.bytes, [1, 2, 3, 4]);

        final secret = await _get(
          Uri.parse('${server.origin}/preview/docs/secret.txt'),
        );
        expect(secret.status, HttpStatus.forbidden);

        final dotfile = await _get(
          Uri.parse('${server.origin}/preview/docs/.env'),
        );
        expect(dotfile.status, HttpStatus.forbidden);

        final traversal = await _get(
          Uri.parse('${server.origin}/preview/%2E%2E/outside/leak.png'),
        );
        expect(
          traversal.status,
          anyOf(HttpStatus.forbidden, HttpStatus.notFound),
        );

        final missing = await _get(
          Uri.parse('${server.origin}/preview/docs/missing.png'),
        );
        expect(missing.status, HttpStatus.notFound);

        final wrongToken = await _get(
          Uri.parse(
            'http://127.0.0.1:${Uri.parse(server.origin).port}'
            '/t/wrong-token/preview/docs/demo.html',
          ),
        );
        expect(wrongToken.status, HttpStatus.notFound);
      },
    );

    test('decodes GBK markup and serves SVG as an image document', () async {
      final gbkPage = await _get(
        Uri.parse('${server.origin}/preview/docs/gbk.html?scripts=0'),
      );
      expect(gbkPage.status, HttpStatus.ok);
      expect(gbkPage.headers['content-type'], contains('text/html'));
      expect(gbkPage.body, contains('你好'));

      final svg = await _get(
        Uri.parse('${server.origin}/preview/docs/diagram.svg?scripts=0'),
      );
      expect(svg.status, HttpStatus.ok);
      expect(svg.headers['content-type'], contains('image/svg+xml'));
      expect(svg.headers['content-security-policy'], isNotNull);
      expect(svg.body, contains('<svg'));
    });

    test('blocks symlinks that escape the repository', () async {
      final link = Link(p.join(repo.path, 'docs', 'escape.png'));
      var created = false;
      try {
        link.createSync(p.join(outside.path, 'leak.png'));
        created = true;
      } on Object {
        // 某些平台不允许普通用户创建符号链接。
      }
      if (!created) return;
      addTearDown(() {
        if (link.existsSync()) link.deleteSync();
      });
      final response = await _get(
        Uri.parse('${server.origin}/preview/docs/escape.png'),
      );
      expect(response.status, anyOf(HttpStatus.forbidden, HttpStatus.notFound));
    });
  });

  testWidgets('source mode shows decoded markup, encoding and line endings', (
    tester,
  ) async {
    final repo = Directory.systemTemp.createTempSync('pullread-preview-ui-');
    addTearDown(() {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    });
    final docs = Directory(p.join(repo.path, 'docs'))..createSync();
    final file = File(p.join(docs.path, 'page.html'))
      ..writeAsStringSync('<h1>Hello</h1>\n<p>Body</p>\n');
    final note = NoteFile(
      relativePath: 'docs/page.html',
      absolutePath: file.path,
      modified: file.statSync().modified,
      sizeBytes: file.lengthSync(),
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: StandalonePreviewPage(repoRoot: repo.path, note: note),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('page.html'), findsOneWidget);
    final code = tester.widget<CodeView>(find.byType(CodeView));
    expect(code.content, contains('<h1>Hello</h1>'));
    expect(code.language, 'xml');
    expect(code.encodingLabel, 'UTF-8');
    expect(code.lineEndingLabel, 'LF');
    // 当前测试宿主不是 Android/iOS，无 WebView 时停在源码视图。
    expect(find.byKey(const ValueKey('preview-mode-toggle')), findsNothing);
  });
}

class _Response {
  const _Response(this.status, this.headers, this.bytes);

  final int status;
  final Map<String, String> headers;
  final List<int> bytes;

  String get body => utf8.decode(bytes, allowMalformed: true);
}

Future<_Response> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    final headers = <String, String>{};
    final bytes = await response.fold<List<int>>(
      <int>[],
      (all, chunk) => all..addAll(chunk),
    );
    response.headers.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(', ');
    });
    return _Response(response.statusCode, headers, bytes);
  } finally {
    client.close(force: true);
  }
}
