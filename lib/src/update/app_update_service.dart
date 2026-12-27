import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_version.dart';

/// GitHub API endpoint for the latest stable release.
const String kLatestReleaseApiUrl =
    'https://api.github.com/repos/interset-wq/pullread/releases/latest';

/// Public GitHub Releases page used as a fallback or for iOS/manual download.
const String kReleasesPageUrl =
    'https://github.com/interset-wq/pullread/releases';

/// Maximum accepted APK download size (guards against runaway downloads).
const int kMaxUpdateApkBytes = 300 * 1024 * 1024;

/// A published GitHub release that can be offered to the user.
class AppRelease {
  const AppRelease({
    required this.tagName,
    required this.version,
    required this.releaseUri,
    required this.notes,
    this.apkUri,
    this.apkSize,
  });

  final String tagName;
  final AppVersion version;
  final Uri releaseUri;
  final String notes;

  /// Universal release APK asset, when the release includes one.
  final Uri? apkUri;
  final int? apkSize;
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.release,
  });

  final AppVersion currentVersion;

  /// Non-null only when a newer stable release exists.
  final AppRelease? release;

  bool get updateAvailable => release != null;
}

enum UpdateCheckError { noVersion, network, http, invalidPayload }

class UpdateCheckException implements Exception {
  const UpdateCheckException(this.error, this.message);

  final UpdateCheckError error;
  final String message;

  @override
  String toString() => 'UpdateCheckException(${error.name}): $message';
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message);

  final String message;

  @override
  String toString() => 'UpdateDownloadException: $message';
}

/// Checks GitHub Releases for a newer stable version and downloads its APK.
class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    String? currentVersion,
    Future<String?> Function()? versionLoader,
    Uri? latestReleaseUri,
    Duration timeout = const Duration(seconds: 12),
    Duration streamIdleTimeout = const Duration(seconds: 30),
  }) : this._(
         client,
         currentVersion,
         versionLoader ?? _defaultVersionLoader,
         latestReleaseUri ?? Uri.parse(kLatestReleaseApiUrl),
         timeout,
         streamIdleTimeout,
       );

  AppUpdateService._(
    this._client,
    this._currentVersion,
    this._versionLoader,
    this._latestReleaseUri,
    this._timeout,
    this._streamIdleTimeout,
  );

  final http.Client? _client;
  final String? _currentVersion;
  final Future<String?> Function() _versionLoader;
  final Uri _latestReleaseUri;
  final Duration _timeout;
  final Duration _streamIdleTimeout;

  static Future<String?> _defaultVersionLoader() async =>
      (await readAppVersionInfo())?.versionName;

  Future<UpdateCheckResult> check() async {
    final rawVersion = _currentVersion ?? await _versionLoader();
    final current = AppVersion.tryParse(rawVersion);
    if (current == null) {
      throw const UpdateCheckException(
        UpdateCheckError.noVersion,
        'The running app version could not be determined',
      );
    }
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(
            _latestReleaseUri,
            headers: {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
              'User-Agent': 'PullRead/$current',
            },
          )
          .timeout(_timeout);
      if (response.statusCode != 200) {
        throw UpdateCheckException(
          UpdateCheckError.http,
          'GitHub Releases returned HTTP ${response.statusCode}',
        );
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException catch (e) {
        throw UpdateCheckException(
          UpdateCheckError.invalidPayload,
          'Release response is not valid JSON: ${e.message}',
        );
      }
      if (decoded is! Map) {
        throw const UpdateCheckException(
          UpdateCheckError.invalidPayload,
          'Release response is not an object',
        );
      }
      final release = _parseRelease(decoded.cast<Object?, Object?>());
      return UpdateCheckResult(
        currentVersion: current,
        release: release.version > current ? release : null,
      );
    } on UpdateCheckException {
      rethrow;
    } on TimeoutException catch (e) {
      throw UpdateCheckException(
        UpdateCheckError.network,
        'Update check timed out: $e',
      );
    } on IOException catch (e) {
      throw UpdateCheckException(
        UpdateCheckError.network,
        'Could not reach GitHub Releases: $e',
      );
    } on http.ClientException catch (e) {
      throw UpdateCheckException(
        UpdateCheckError.network,
        'Could not reach GitHub Releases: $e',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  AppRelease _parseRelease(Map<Object?, Object?> json) {
    if (json['draft'] == true || json['prerelease'] == true) {
      throw const UpdateCheckException(
        UpdateCheckError.invalidPayload,
        'Latest release is a draft or prerelease',
      );
    }
    final tag = json['tag_name'];
    if (tag is! String) {
      throw const UpdateCheckException(
        UpdateCheckError.invalidPayload,
        'Release is missing tag_name',
      );
    }
    final version = AppVersion.tryParse(tag);
    if (version == null) {
      throw UpdateCheckException(
        UpdateCheckError.invalidPayload,
        'Unsupported release tag: $tag',
      );
    }
    final releaseUri =
        _httpsUri(json['html_url']) ??
        Uri.parse('$kReleasesPageUrl/tag/${Uri.encodeComponent(tag)}');
    final rawBody = json['body'];
    final notes = rawBody is String ? rawBody.trim() : '';

    Uri? apkUri;
    int? apkSize;
    final assets = json['assets'];
    if (assets is List) {
      // Prefer the universal APK; fall back to the arm64 split when needed.
      for (final wanted in const [
        'app-release.apk',
        'app-arm64-v8a-release.apk',
      ]) {
        for (final asset in assets) {
          if (asset is! Map) continue;
          if (asset['name'] != wanted) continue;
          final uri = _httpsUri(asset['browser_download_url']);
          if (uri == null) continue;
          apkUri = uri;
          final size = asset['size'];
          apkSize = size is num ? size.toInt() : null;
          break;
        }
        if (apkUri != null) break;
      }
    }
    return AppRelease(
      tagName: tag,
      version: version,
      releaseUri: releaseUri,
      notes: notes,
      apkUri: apkUri,
      apkSize: apkSize,
    );
  }

  Uri? _httpsUri(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  /// Streams the release APK into the app cache `updates/` directory.
  ///
  /// The file is written to a `.part` file first and only renamed into place
  /// after a complete download, so a failed transfer never leaves a partial
  /// APK that the system installer could open.
  Future<File> downloadApk(
    AppRelease release, {
    Directory? directory,
    void Function(int received, int? total)? onProgress,
  }) async {
    final uri = release.apkUri;
    if (uri == null) {
      throw const UpdateDownloadException('Release has no APK asset');
    }
    final temp = directory ?? await getTemporaryDirectory();
    final root = Directory(p.join(temp.path, 'updates'));
    final safeVersion = release.version.toString().replaceAll(
      RegExp(r'[^0-9A-Za-z._-]'),
      '_',
    );
    final target = File(p.join(root.path, 'PullRead-v$safeVersion.apk'));
    final part = File('${target.path}.part');
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    IOSink? sink;
    try {
      await root.create(recursive: true);
      final request = http.Request('GET', uri)
        ..headers['User-Agent'] = 'PullRead/${release.version}';
      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode != 200) {
        throw UpdateDownloadException(
          'APK download returned HTTP ${response.statusCode}',
        );
      }
      final contentLength = response.contentLength;
      final expected = contentLength != null && contentLength > 0
          ? contentLength
          : release.apkSize;
      if (expected != null && expected > kMaxUpdateApkBytes) {
        throw UpdateDownloadException(
          'APK is larger than the $kMaxUpdateApkBytes byte limit',
        );
      }
      if (await part.exists()) await part.delete();
      sink = part.openWrite();
      var received = 0;
      await for (final chunk in response.stream.timeout(_streamIdleTimeout)) {
        received += chunk.length;
        if (received > kMaxUpdateApkBytes) {
          throw UpdateDownloadException(
            'APK is larger than the $kMaxUpdateApkBytes byte limit',
          );
        }
        sink.add(chunk);
        onProgress?.call(received, expected);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (expected != null && received != expected) {
        throw UpdateDownloadException(
          'APK download ended at $received of $expected bytes',
        );
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      for (final entity in root.listSync()) {
        if (entity is File && entity.path != target.path) {
          try {
            entity.deleteSync();
          } on Object {
            // Best-effort cleanup of older cached updates.
          }
        }
      }
      onProgress?.call(received, expected ?? received);
      return target;
    } on UpdateDownloadException {
      rethrow;
    } on TimeoutException catch (e) {
      throw UpdateDownloadException('APK download timed out: $e');
    } on IOException catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } on http.ClientException catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } finally {
      try {
        await sink?.close();
      } on Object {
        // Ignore close errors after a failed transfer.
      }
      try {
        if (await part.exists()) await part.delete();
      } on Object {
        // Best-effort cleanup of the partial file.
      }
      if (ownsClient) client.close();
    }
  }
}
