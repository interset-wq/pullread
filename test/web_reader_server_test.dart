import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
    expect(response.body, contains('vendor/markdown-it.min.js'));
    expect(response.headers['content-security-policy'], isNotNull);
    expect(response.headers['x-content-type-options'], 'nosniff');

    // 目录资源必须真正打进包（pubspec 里 vendor/fonts 需要单独列出）。
    final script = await _get(
      Uri.parse('${server.origin}/reader/vendor/markdown-it.min.js'),
    );
    expect(script.status, HttpStatus.ok);
    expect(script.body, contains('markdown-it'));
    final extraLanguages = await _get(
      Uri.parse('${server.origin}/reader/vendor/hljs-languages.min.js'),
    );
    expect(extraLanguages.status, HttpStatus.ok);
    expect(extraLanguages.body, contains('registerLanguage("dart"'));
    final font = await _get(
      Uri.parse(
        '${server.origin}/reader/vendor/fonts/KaTeX_Main-Regular.woff2',
      ),
    );
    expect(font.status, HttpStatus.ok);
    expect(font.bytes, isNotEmpty);
  });

  test('返回当前笔记正文与相对路径基准地址', () async {
    final response = await _get(
      Uri.parse('${server.origin}/api/note?path=docs/note.md'),
    );
    expect(response.status, HttpStatus.ok);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    expect(json['markdown'], contains('data-x="a > b"'));
    expect(json['title'], '演示笔记');
    expect(json['noteBaseUrl'], '${server.origin}/repo/docs/');
    expect(json['repoBaseUrl'], '${server.origin}/repo/');
  });

  test('读取仓库内图片', () async {
    final response = await _get(Uri.parse('${server.origin}/repo/docs/a.png'));
    expect(response.status, HttpStatus.ok);
    expect(response.headers['content-type'], startsWith('image/png'));
    expect(response.bytes, [1, 2, 3, 4]);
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
    expect(response.status, HttpStatus.forbidden);
    expect(response.body, isNot(contains('999')));
  });

  test('拒绝指向仓库外的软链接', () async {
    final link = Link(p.join(repo.path, 'docs', 'escape.png'));
    await link.create(p.join(outside.path, 'leak.png'));
    final response = await _get(
      Uri.parse('${server.origin}/repo/docs/escape.png'),
    );
    expect(response.status, HttpStatus.forbidden);
    expect(response.bytes, isNot(contains(9)));
  });

  test('拒绝绝对路径与目录请求', () async {
    final absolute = await _get(
      Uri.parse('${server.origin}/repo//etc/passwd.png'),
    );
    expect(absolute.status, HttpStatus.forbidden);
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
  });

  test('样式表用变量承接行距与页边距', () async {
    final response = await _get(
      Uri.parse('${server.origin}/reader/reader.css'),
    );
    expect(response.status, HttpStatus.ok);
    expect(response.body, contains('--reader-line-height'));
    expect(response.body, contains('padding: 10px var(--reader-margin)'));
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

Future<_Response> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    final bytes = await response.fold<List<int>>(
      <int>[],
      (all, chunk) => all..addAll(chunk),
    );
    final headers = <String, String>{};
    response.headers.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(', ');
    });
    return _Response(response.statusCode, headers, bytes);
  } finally {
    client.close(force: true);
  }
}
