import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pullread/src/update/app_update_service.dart';
import 'package:pullread/src/update/app_version.dart';

void main() {
  Map<String, Object?> releaseJson({
    String tag = 'v3.3.0',
    String name = 'app-release.apk',
  }) => {
    'tag_name': tag,
    'html_url': 'https://github.com/interset-wq/pullread/releases/tag/$tag',
    'body': '### Added\n- In-app updates',
    'draft': false,
    'prerelease': false,
    'assets': [
      {
        'name': 'PullRead-unsigned.ipa',
        'browser_download_url': 'https://example.test/ios.ipa',
        'size': 10,
      },
      {
        'name': name,
        'browser_download_url': 'https://example.test/$name',
        'size': 6,
      },
    ],
  };

  group('AppVersion', () {
    test('parses strict versions with optional v and build metadata', () {
      expect(AppVersion.tryParse('v3.2.0'), const AppVersion(3, 2, 0));
      expect(AppVersion.tryParse('3.2.0+52'), const AppVersion(3, 2, 0));
      expect(AppVersion.tryParse('3.10.1'), const AppVersion(3, 10, 1));
      expect(AppVersion.tryParse('v3.2'), isNull);
      expect(AppVersion.tryParse('3.2.0-beta'), isNull);
      expect(AppVersion.tryParse(''), isNull);
    });

    test('orders components numerically', () {
      expect(
        const AppVersion(3, 10, 0),
        greaterThan(const AppVersion(3, 2, 9)),
      );
      expect(const AppVersion(3, 2, 1), greaterThan(const AppVersion(3, 2, 0)));
      expect(const AppVersion(3, 2, 0) > const AppVersion(3, 2, 0), isFalse);
    });
  });

  group('AppUpdateService.check', () {
    test('returns the universal APK when a newer release exists', () async {
      http.Request? captured;
      final service = AppUpdateService(
        currentVersion: '3.2.0+52',
        latestReleaseUri: Uri.parse('https://api.example.test/latest'),
        client: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode(releaseJson()), 200);
        }),
      );

      final result = await service.check();
      expect(captured?.headers['User-Agent'], 'PullRead/3.2.0');
      expect(result.currentVersion, const AppVersion(3, 2, 0));
      expect(result.updateAvailable, isTrue);
      final release = result.release!;
      expect(release.tagName, 'v3.3.0');
      expect(release.version, const AppVersion(3, 3, 0));
      expect(release.apkUri, Uri.parse('https://example.test/app-release.apk'));
      expect(release.apkSize, 6);
      expect(release.releaseUri.toString(), contains('/releases/tag/v3.3.0'));
      expect(release.notes, contains('In-app updates'));
    });

    test(
      'falls back to the arm64 split APK when universal is missing',
      () async {
        final service = AppUpdateService(
          currentVersion: '3.2.0',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode(releaseJson(name: 'app-arm64-v8a-release.apk')),
              200,
            ),
          ),
        );
        final result = await service.check();
        expect(
          result.release!.apkUri,
          Uri.parse('https://example.test/app-arm64-v8a-release.apk'),
        );
      },
    );

    test('reports up to date for equal or older releases', () async {
      final service = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode(releaseJson(tag: 'v3.2.0')), 200),
        ),
      );
      final result = await service.check();
      expect(result.updateAvailable, isFalse);
      expect(result.release, isNull);
    });

    test('fails cleanly when the current version is unavailable', () async {
      final service = AppUpdateService(versionLoader: () async => null);
      await expectLater(
        service.check(),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.error,
            'error',
            UpdateCheckError.noVersion,
          ),
        ),
      );
    });

    test('maps HTTP and malformed payload failures', () async {
      final httpError = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient((_) async => http.Response('nope', 503)),
      );
      await expectLater(
        httpError.check(),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.error,
            'error',
            UpdateCheckError.http,
          ),
        ),
      );

      final badJson = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient((_) async => http.Response('{bad', 200)),
      );
      await expectLater(
        badJson.check(),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.error,
            'error',
            UpdateCheckError.invalidPayload,
          ),
        ),
      );

      final badTag = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode(releaseJson(tag: 'nightly')), 200),
        ),
      );
      await expectLater(
        badTag.check(),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.error,
            'error',
            UpdateCheckError.invalidPayload,
          ),
        ),
      );
    });

    test('maps socket failures to network errors', () async {
      final service = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient((_) async {
          throw const SocketException('offline');
        }),
      );
      await expectLater(
        service.check(),
        throwsA(
          isA<UpdateCheckException>().having(
            (e) => e.error,
            'error',
            UpdateCheckError.network,
          ),
        ),
      );
    });
  });

  group('AppUpdateService.downloadApk', () {
    final release = AppRelease(
      tagName: 'v3.3.0',
      version: const AppVersion(3, 3, 0),
      releaseUri: Uri.parse('https://example.test/release'),
      notes: '',
      apkUri: Uri.parse('https://example.test/app-release.apk'),
      apkSize: 6,
    );

    test('streams the APK, reports progress and cleans stale files', () async {
      final temp = Directory.systemTemp.createTempSync('pullread-update-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final updates = Directory('${temp.path}/updates')..createSync();
      File('${updates.path}/old.apk').writeAsStringSync('old');
      final progress = <(int, int?)>[];
      final service = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient.streaming((request, _) async {
          expect(request.url.path, '/app-release.apk');
          return http.StreamedResponse(
            Stream.fromIterable([
              [1, 2],
              [3, 4, 5, 6],
            ]),
            200,
            contentLength: 6,
          );
        }),
      );

      final file = await service.downloadApk(
        release,
        directory: temp,
        onProgress: (received, total) => progress.add((received, total)),
      );

      expect(file.existsSync(), isTrue);
      expect(await file.readAsBytes(), [1, 2, 3, 4, 5, 6]);
      expect(File('${file.path}.part').existsSync(), isFalse);
      expect(File('${updates.path}/old.apk').existsSync(), isFalse);
      expect(progress, contains((6, 6)));
    });

    test('rejects incomplete downloads and leaves no partial APK', () async {
      final temp = Directory.systemTemp.createTempSync('pullread-update-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final service = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient.streaming((_, _) async {
          return http.StreamedResponse(
            Stream.fromIterable([
              [1, 2, 3],
            ]),
            200,
            contentLength: 6,
          );
        }),
      );

      await expectLater(
        service.downloadApk(release, directory: temp),
        throwsA(isA<UpdateDownloadException>()),
      );
      final updates = Directory('${temp.path}/updates');
      if (updates.existsSync()) {
        expect(
          updates.listSync().whereType<File>().where(
            (f) => f.path.contains('PullRead-v3.3.0'),
          ),
          isEmpty,
        );
      }
    });

    test('rejects HTTP errors and missing APK assets', () async {
      final temp = Directory.systemTemp.createTempSync('pullread-update-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final service = AppUpdateService(
        currentVersion: '3.2.0',
        client: MockClient.streaming((_, _) async {
          return http.StreamedResponse(const Stream.empty(), 404);
        }),
      );
      await expectLater(
        service.downloadApk(release, directory: temp),
        throwsA(isA<UpdateDownloadException>()),
      );

      final noAsset = AppRelease(
        tagName: 'v3.3.0',
        version: const AppVersion(3, 3, 0),
        releaseUri: Uri.parse('https://example.test/release'),
        notes: '',
      );
      await expectLater(
        service.downloadApk(noAsset, directory: temp),
        throwsA(isA<UpdateDownloadException>()),
      );
    });
  });
}
