import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/notes/markdown_source.dart';
import 'package:pullread/src/ui/image_cache.dart';
import 'package:pullread/src/ui/image_prefetch.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory docs;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('image-prefetch-test-');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    ImageDiskCache.resetForTest();
  });

  tearDown(() {
    ImageDiskCache.resetForTest();
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Windows handle cleanup
    }
  });

  group('collectImageUrls', () {
    test('支持内联、引用式、HTML src 与 srcset 并忽略代码段', () {
      const body = '''
![a](https://example.com/a.png "标题")
![b](<https://example.com/b c.png>)

![ref][Logo]
![short]

[logo]: https://example.com/ref.png "ref title"
[short]: https://example.com/short.png

<img src="https://example.com/html.jpg" width="100">
<img src='https://example.com/single.gif' srcset="https://example.com/s1.webp 1x, https://example.com/s2.webp 2x">

`![inline](https://example.com/code-inline.png)`

```md
![fenced](https://example.com/code-fence.png)
<img src="https://example.com/code-img.png">
```

<pre>
<img src="https://example.com/code-pre.png">
</pre>

![after](https://example.com/after.png)
''';
      final urls = collectImageUrls(body);
      expect(
        urls,
        containsAllInOrder([
          'https://example.com/a.png',
          'https://example.com/b c.png',
          'https://example.com/html.jpg',
          'https://example.com/s1.webp',
          'https://example.com/s2.webp',
        ]),
      );
      expect(urls, contains('https://example.com/ref.png'));
      expect(urls, contains('https://example.com/short.png'));
      expect(urls, contains('https://example.com/after.png'));
      expect(urls.any((u) => u.contains('code-')), isFalse);
    });
  });

  group('buildImagePrefetchPlanSync', () {
    test('扫描远程图片并去重，跳过徽章、非 HTTP 与忽略文件', () {
      final repo = Directory(p.join(docs.path, 'repo'))..createSync();
      File(p.join(repo.path, 'a.md')).writeAsStringSync('''
# A
![one](https://example.com/one.png)
![dup](https://example.com/one.png)
![badge](https://img.shields.io/badge/x-y-blue)
![data](data:image/png;base64,AAAA)
![local](img/local.png)
<img src="https://example.com/two.jpg">
```md
![fence](https://example.com/fenced.png)
```
''');
      File(p.join(repo.path, 'b.md')).writeAsStringSync('''
[ref]: https://example.com/ref.png
![r][ref]
''');
      File(p.join(repo.path, 'skip.md'))
          .writeAsStringSync('![skipped](https://example.com/skipped.png)');
      File(p.join(repo.path, 'note.ipynb')).writeAsStringSync(
        jsonEncode({
          'cells': [
            {
              'cell_type': 'markdown',
              'metadata': {},
              'source': ['![nb](https://example.com/notebook.png)'],
            },
          ],
        }),
      );
      File(p.join(repo.path, 'plain.txt'))
          .writeAsStringSync('![txt](https://example.com/txt.png)');

      final plan = buildImagePrefetchPlanSync(
        repo.path,
        customRules: const ['skip.md'],
      );
      expect(plan.fileCount, 2, reason: '只有两篇未忽略的 markdown');
      expect(
        plan.urls,
        unorderedEquals([
          'https://example.com/one.png',
          'https://example.com/two.jpg',
          'https://example.com/ref.png',
        ]),
      );
      // 同一文档内保持出现顺序，重复 URL 去重。
      expect(
        plan.urls.indexOf('https://example.com/one.png'),
        lessThan(plan.urls.indexOf('https://example.com/two.jpg')),
      );
      expect(plan.isEmpty, isFalse);
    });

    test('无远程图片时计划为空', () {
      final repo = Directory(p.join(docs.path, 'empty'))..createSync();
      File(p.join(repo.path, 'a.md')).writeAsStringSync('![local](a.png)');
      final plan = buildImagePrefetchPlanSync(repo.path);
      expect(plan.isEmpty, isTrue);
      expect(plan.fileCount, 1);
    });

    test('onlyPaths limits the plan to the chapters of a book', () {
      final repo = Directory(p.join(docs.path, 'book'))..createSync();
      Directory(p.join(repo.path, 'docs')).createSync();
      File(p.join(repo.path, 'docs', 'ch1.md'))
          .writeAsStringSync('![one](https://example.com/ch1.png)');
      File(p.join(repo.path, 'docs', 'ch2.md'))
          .writeAsStringSync('![two](https://example.com/ch2.png)');
      File(p.join(repo.path, 'appendices.md'))
          .writeAsStringSync('![three](https://example.com/extra.png)');

      final plan = buildImagePrefetchPlanSync(
        repo.path,
        onlyPaths: {'docs/ch1.md'},
      );
      expect(plan.fileCount, 1);
      expect(plan.urls, ['https://example.com/ch1.png']);
    });
  });

  group('ImageDiskCache + fetchRemoteImageBytes', () {
    const url = 'https://example.com/pic.png';

    test('200 下载后写缓存与校验器；未过期时直接复用缓存', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.headers['If-None-Match'], isNull);
        return http.Response.bytes(_png, 200, headers: {'etag': '"v1"'});
      });
      final first = await fetchRemoteImageBytes(url, client: client);
      expect(first, _png);
      expect(calls, 1);
      expect(await ImageDiskCache.read(url), _png);
      expect((await ImageDiskCache.readValidators(url))?.etag, '"v1"');

      final second = await fetchRemoteImageBytes(url, client: client);
      expect(second, _png);
      expect(calls, 1, reason: '未过期缓存不应再发请求');
    });

    test('过期缓存带 If-None-Match 条件请求，304 保留旧图并刷新 mtime', () async {
      await ImageDiskCache.store(url, _png);
      await ImageDiskCache.storeValidators(url, '"v1"', null);
      final cacheFile = File(
        p.join(docs.path, 'imgcache', ImageDiskCache.keyFor(url)),
      );
      final oldTime = DateTime.now().subtract(const Duration(days: 10));
      cacheFile.setLastModifiedSync(oldTime);

      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.headers['If-None-Match'], '"v1"');
        return http.Response('', 304);
      });
      final bytes = await fetchRemoteImageBytes(url, client: client);
      expect(bytes, _png);
      expect(calls, 1);
      expect(
        cacheFile.statSync().modified.isAfter(
          DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        isTrue,
      );
    });

    test('过期缓存下载失败或 200 新图时按预期回退/更新', () async {
      await ImageDiskCache.store(url, _png);
      final cacheFile = File(
        p.join(docs.path, 'imgcache', ImageDiskCache.keyFor(url)),
      );
      cacheFile.setLastModifiedSync(
        DateTime.now().subtract(const Duration(days: 10)),
      );

      final failing = MockClient((_) async => http.Response('err', 500));
      expect(await fetchRemoteImageBytes(url, client: failing), _png);

      final freshBytes = [0xFF, 0xD8, 0xFF, 7, 8];
      final updating = MockClient(
        (_) async => http.Response.bytes(freshBytes, 200),
      );
      expect(await fetchRemoteImageBytes(url, client: updating), freshBytes);
      expect(await ImageDiskCache.read(url), freshBytes);
    });

    test('force=true 绕开缓存且失败返回 null；非 HTTP 地址直接拒绝', () async {
      await ImageDiskCache.store(url, _png);
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('no', 404);
      });
      expect(
        await fetchRemoteImageBytes(url, force: true, client: client),
        isNull,
      );
      expect(calls, 1);
      // 缓存仍在，离线阅读仍可用
      expect(await ImageDiskCache.read(url), _png);

      expect(
        await fetchRemoteImageBytes('file:///etc/passwd', client: client),
        isNull,
      );
      expect(
        await fetchRemoteImageBytes('ftp://x/y.png', client: client),
        isNull,
      );
      expect(calls, 1);
    });
  });

  group('prefetchImages', () {
    test('复用已缓存、下载新图、统计失败并报告进度', () async {
      const cached = 'https://example.com/cached.png';
      const fresh = 'https://example.com/fresh.png';
      const broken = 'https://example.com/broken.png';
      await ImageDiskCache.store(cached, _png);

      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.toString() == fresh) {
          return http.Response.bytes([1, 2, 3], 200);
        }
        return http.Response('nope', 500);
      });

      final events = <ImagePrefetchProgress>[];
      final result = await prefetchImages(
        urls: [cached, fresh, broken, 'data:image/png;base64,AA'],
        client: client,
        onProgress: events.add,
      );

      expect(requested, [fresh, broken]);
      expect(result.total, 4);
      expect(result.downloaded, 1);
      expect(result.reused, 1);
      expect(result.failed, 2);
      expect(result.cancelled, isFalse);
      expect(result.completed, 2);
      expect(result.failedUrls, [broken, 'data:image/png;base64,AA']);
      expect(await ImageDiskCache.read(fresh), [1, 2, 3]);
      expect(events.isNotEmpty, isTrue);
      expect(events.last.done, isTrue);
      expect(events.last.completed, 4);
    });

    test('刷新模式重新下载已缓存图片', () async {
      const url = 'https://example.com/pic.png';
      await ImageDiskCache.store(url, [9, 9]);
      final client = MockClient((_) async => http.Response.bytes(_png, 200));
      final result = await prefetchImages(
        urls: const [url],
        refresh: true,
        client: client,
      );
      expect(result.downloaded, 1);
      expect(result.reused, 0);
      expect(await ImageDiskCache.read(url), _png);
    });

    test('取消令牌在两张图之间生效，已完成的保留统计', () async {
      final token = ImagePrefetchCancelToken();
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        token.cancel();
        return http.Response.bytes(_png, 200);
      });
      final result = await prefetchImages(
        urls: const ['https://example.com/1.png', 'https://example.com/2.png'],
        cancelToken: token,
        client: client,
      );
      expect(requested, ['https://example.com/1.png']);
      expect(result.downloaded, 1);
      expect(result.completed, 1);
      expect(result.cancelled, isTrue);
      expect(result.failed, 0);
    });
  });

  group('LocalReaderServer 远程图片代理', () {
    test('缓存命中时离线返回图片与安全响应头，非法 URL 返回 400', () async {
      const remote = 'https://example.com/remote/logo.png';
      await ImageDiskCache.store(remote, _png);

      final repo = Directory(p.join(docs.path, 'repo'))..createSync();
      final server = await LocalReaderServer.start(
        repoRoot: repo.path,
        noteRelativePath: 'note.md',
        markdown: '# T',
        title: 'T',
      );
      final client = HttpClient();
      try {
        final uri = Uri.parse(
          '${server.origin}/routes/img?url=${Uri.encodeQueryComponent(remote)}',
        );
        final request = await client.getUrl(uri);
        final response = await request.close();
        final bytes = await response.fold<List<int>>(
          [],
          (all, chunk) => all..addAll(chunk),
        );
        expect(response.statusCode, HttpStatus.ok);
        expect(bytes, _png);
        expect(response.headers.contentType?.mimeType, 'image/png');
        expect(response.headers.value('cache-control'), 'no-store');
        expect(response.headers.value('x-content-type-options'), 'nosniff');

        // 未提供 url 或协议非法时直接 400，不触发网络请求。
        final badReq = await client.getUrl(
          Uri.parse('${server.origin}/routes/img'),
        );
        final badRes = await badReq.close();
        await badRes.drain<void>();
        expect(badRes.statusCode, HttpStatus.badRequest);

        final localReq = await client.getUrl(
          Uri.parse(
            '${server.origin}/routes/img?url=${Uri.encodeQueryComponent('file:///tmp/a.png')}',
          ),
        );
        final localRes = await localReq.close();
        await localRes.drain<void>();
        expect(localRes.statusCode, HttpStatus.badRequest);

        // 前端脚本包含代理重写与可重试占位逻辑，CSP 收紧为同源图片。
        final scriptReq = await client.getUrl(
          Uri.parse('${server.origin}/reader/reader.js'),
        );
        final scriptRes = await scriptReq.close();
        final script = await utf8.decodeStream(scriptRes);
        expect(script, contains("new URL('../routes/img', base)"));
        expect(script, contains('resolveKitImage'));
        expect(script, contains('imageResolver: resolveKitImage'));
        expect(script, contains("url.searchParams.set('refresh', '1')"));
        final vendorReq = await client.getUrl(
          Uri.parse('${server.origin}/reader/vendor/markdown-reader.js'),
        );
        final vendorRes = await vendorReq.close();
        final vendor = await utf8.decodeStream(vendorRes);
        expect(vendor, contains('image-offline'));

        final htmlReq = await client.getUrl(
          Uri.parse('${server.origin}/reader/index.html'),
        );
        final htmlRes = await htmlReq.close();
        await htmlRes.drain<void>();
        final csp = htmlRes.headers.value('content-security-policy') ?? '';
        expect(csp, contains("img-src 'self' data:"));
        expect(csp, isNot(contains('img-src *')));
      } finally {
        client.close(force: true);
        await server.close();
      }
    });
  });
}
