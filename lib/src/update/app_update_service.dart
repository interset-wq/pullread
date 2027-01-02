import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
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

/// Application ID suffix used by the universal (all-ABI) Android APK.
const String kUniversalApplicationIdSuffix = '.universal';

/// Whether [packageName] belongs to the dedicated universal Android build.
bool isUniversalAppPackage(String? packageName) =>
    packageName != null && packageName.endsWith(kUniversalApplicationIdSuffix);

/// Public GitHub proxy prefixes used as fallback download/check channels when
/// the release asset is hosted on GitHub. Probed concurrently so the fastest
/// working channel is used first; the official GitHub URL remains the final
/// fallback. Downloads from mirrors are only accepted after verifying the
/// release asset's SHA-256 digest.
const List<String> kDefaultUpdateMirrorPrefixes = <String>[
  'https://gh-proxy.com/',
  'https://ghfast.top/',
  'https://ghproxy.net/',
];

/// Bytes sampled from each candidate during the download-channel probe.
const int kUpdateProbeBytes = 64 * 1024;

/// A published GitHub release that can be offered to the user.
class AppRelease {
  const AppRelease({
    required this.tagName,
    required this.version,
    required this.releaseUri,
    required this.notes,
    this.apkUri,
    this.apkSize,
    this.apkSha256,
  });

  final String tagName;
  final AppVersion version;
  final Uri releaseUri;
  final String notes;

  /// Release APK asset matching this build's application package, when the
  /// release includes one.
  final Uri? apkUri;
  final int? apkSize;

  /// Lower-case SHA-256 hex digest reported by the GitHub release metadata.
  final String? apkSha256;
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
    String? currentPackageName,
    Future<String?> Function()? packageNameLoader,
    Uri? latestReleaseUri,
    List<String>? mirrorPrefixes,
    Duration timeout = const Duration(seconds: 12),
    Duration streamIdleTimeout = const Duration(seconds: 30),
    Duration probeTimeout = const Duration(seconds: 3),
  }) : this._(
         client,
         currentVersion,
         versionLoader ?? _defaultVersionLoader,
         currentPackageName,
         packageNameLoader ?? _defaultPackageNameLoader,
         latestReleaseUri ?? Uri.parse(kLatestReleaseApiUrl),
         mirrorPrefixes ?? kDefaultUpdateMirrorPrefixes,
         timeout,
         streamIdleTimeout,
         probeTimeout,
       );

  AppUpdateService._(
    this._client,
    this._currentVersion,
    this._versionLoader,
    this._currentPackageName,
    this._packageNameLoader,
    this._latestReleaseUri,
    this._mirrorPrefixes,
    this._timeout,
    this._streamIdleTimeout,
    this._probeTimeout,
  );

  final http.Client? _client;
  final String? _currentVersion;
  final Future<String?> Function() _versionLoader;
  final String? _currentPackageName;
  final Future<String?> Function() _packageNameLoader;
  final Uri _latestReleaseUri;
  final List<String> _mirrorPrefixes;
  final Duration _timeout;
  final Duration _streamIdleTimeout;
  final Duration _probeTimeout;

  static Future<String?> _defaultVersionLoader() async =>
      (await readAppVersionInfo())?.versionName;

  static Future<String?> _defaultPackageNameLoader() async =>
      (await readAppVersionInfo())?.packageName;

  Future<UpdateCheckResult> check() async {
    final rawVersion = _currentVersion ?? await _versionLoader();
    final current = AppVersion.tryParse(rawVersion);
    if (current == null) {
      throw const UpdateCheckException(
        UpdateCheckError.noVersion,
        'The running app version could not be determined',
      );
    }
    final packageName = _currentPackageName ?? await _packageNameLoader();
    final universalBuild = isUniversalAppPackage(packageName);
    final candidates = _releaseCheckCandidates();
    if (candidates.length == 1) {
      return _checkFromUri(candidates.single, current, universalBuild);
    }
    return _raceCheck(candidates, current, universalBuild);
  }

  List<Uri> _releaseCheckCandidates() {
    final candidates = <Uri>[_latestReleaseUri];
    if (_latestReleaseUri.host.toLowerCase() != 'api.github.com') {
      return candidates;
    }
    final original = _latestReleaseUri.toString();
    for (final prefix in _mirrorPrefixes) {
      final candidate = _mirrorUri(prefix, original);
      if (candidate != null && !candidates.contains(candidate)) {
        candidates.add(candidate);
      }
    }
    return candidates;
  }

  Future<UpdateCheckResult> _raceCheck(
    List<Uri> candidates,
    AppVersion current,
    bool universalBuild,
  ) {
    final completer = Completer<UpdateCheckResult>();
    var remaining = candidates.length;
    Object? firstError;
    StackTrace? firstStack;
    for (final uri in candidates) {
      unawaited(
        _checkFromUri(uri, current, universalBuild).then(
          (result) {
            if (!completer.isCompleted) completer.complete(result);
          },
          onError: (Object error, StackTrace stack) {
            remaining--;
            firstError ??= error;
            firstStack ??= stack;
            if (remaining == 0 && !completer.isCompleted) {
              completer.completeError(firstError!, firstStack);
            }
          },
        ),
      );
    }
    return completer.future;
  }

  Future<UpdateCheckResult> _checkFromUri(
    Uri uri,
    AppVersion current,
    bool universalBuild,
  ) async {
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(
            uri,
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
      final release = _parseRelease(
        decoded.cast<Object?, Object?>(),
        universalBuild: universalBuild,
      );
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

  AppRelease _parseRelease(
    Map<Object?, Object?> json, {
    required bool universalBuild,
  }) {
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
    String? apkSha256;
    final assets = json['assets'];
    if (assets is List) {
      // The arm64 build and the universal fallback have different application
      // IDs, so each build must download the matching asset. The legacy
      // app-release.apk fallback keeps older main-package releases readable.
      final wantedAssets = universalBuild
          ? const ['app-universal-release.apk']
          : const ['app-arm64-v8a-release.apk', 'app-release.apk'];
      for (final wanted in wantedAssets) {
        for (final asset in assets) {
          if (asset is! Map) continue;
          if (asset['name'] != wanted) continue;
          final uri = _httpsUri(asset['browser_download_url']);
          if (uri == null) continue;
          apkUri = uri;
          final size = asset['size'];
          apkSize = size is num ? size.toInt() : null;
          apkSha256 = _sha256Digest(asset['digest']);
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
      apkSha256: apkSha256,
    );
  }

  String? _sha256Digest(Object? raw) {
    if (raw is! String) return null;
    final value = raw.trim().toLowerCase();
    if (!value.startsWith('sha256:')) return null;
    final hex = value.substring(7);
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
    return hex;
  }

  Uri? _httpsUri(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  List<Uri> _downloadCandidates(AppRelease release) {
    final uri = release.apkUri!;
    final candidates = <Uri>[uri];
    // Mirrors are only used when the release metadata provides a SHA-256
    // digest so a proxy cannot substitute different APK bytes unnoticed.
    if (release.apkSha256 == null || uri.host.toLowerCase() != 'github.com') {
      return candidates;
    }
    final original = uri.toString();
    for (final prefix in _mirrorPrefixes) {
      final candidate = _mirrorUri(prefix, original);
      if (candidate != null && !candidates.contains(candidate)) {
        candidates.add(candidate);
      }
    }
    return candidates;
  }

  Uri? _mirrorUri(String prefix, String original) {
    final trimmed = prefix.trim();
    if (trimmed.isEmpty) return null;
    final normalized = trimmed.endsWith('/') ? trimmed : '$trimmed/';
    final uri = Uri.tryParse('$normalized$original');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  Future<List<Uri>> _orderDownloadCandidates(
    List<Uri> candidates,
    AppRelease release,
  ) async {
    if (candidates.length <= 1) return candidates;
    final probes = await Future.wait([
      for (var i = 0; i < candidates.length; i++)
        _probe(
          candidates[i],
          release,
        ).then((speed) => (index: i, uri: candidates[i], speed: speed)),
    ]);
    probes.sort((a, b) {
      final sa = a.speed;
      final sb = b.speed;
      if (sa == null && sb == null) return a.index.compareTo(b.index);
      if (sa == null) return 1;
      if (sb == null) return -1;
      final bySpeed = sb.compareTo(sa);
      return bySpeed != 0 ? bySpeed : a.index.compareTo(b.index);
    });
    return [for (final probe in probes) probe.uri];
  }

  /// Samples a small range from a candidate channel to estimate throughput.
  /// Returns bytes-per-second, or null when the channel is unusable.
  Future<double?> _probe(Uri uri, AppRelease release) async {
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    final stopwatch = Stopwatch()..start();
    try {
      final probe = () async {
        final request = http.Request('GET', uri)
          ..headers['User-Agent'] = 'PullRead/${release.version}'
          ..headers['Range'] = 'bytes=0-${kUpdateProbeBytes - 1}';
        final response = await client.send(request);
        if (response.statusCode != 200 && response.statusCode != 206) {
          return null;
        }
        var bytes = 0;
        await for (final chunk in response.stream.timeout(_streamIdleTimeout)) {
          bytes += chunk.length;
          if (bytes >= kUpdateProbeBytes) break;
        }
        stopwatch.stop();
        if (bytes <= 0) return null;
        final elapsed = stopwatch.elapsedMilliseconds;
        return elapsed <= 0 ? bytes * 1000.0 : bytes * 1000 / elapsed;
      }();
      return await probe.timeout(_probeTimeout);
    } on Object {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Streams the release APK into the app cache `updates/` directory using
  /// the fastest working channel, falling back to the remaining channels.
  ///
  /// The file is written to a `.part` file first and only renamed into place
  /// after a complete, checksum-verified download, so a failed transfer never
  /// leaves a partial APK that the system installer could open.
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
    try {
      await root.create(recursive: true);
      final candidates = await _orderDownloadCandidates(
        _downloadCandidates(release),
        release,
      );
      UpdateDownloadException? lastError;
      for (final candidate in candidates) {
        try {
          await _downloadFromUri(
            candidate,
            release,
            part,
            onProgress: onProgress,
          );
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
          return target;
        } on UpdateDownloadException catch (error) {
          lastError = error;
          try {
            if (await part.exists()) await part.delete();
          } on Object {
            // Best-effort cleanup before trying the next channel.
          }
        }
      }
      throw lastError ??
          const UpdateDownloadException('Could not download APK');
    } on UpdateDownloadException {
      rethrow;
    } on IOException catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } on Object {
        // Best-effort cleanup of the partial file.
      }
    }
  }

  Future<void> _downloadFromUri(
    Uri uri,
    AppRelease release,
    File part, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    IOSink? sink;
    try {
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
      final digestSink = release.apkSha256 == null ? null : _DigestSink();
      final hashSink = digestSink == null
          ? null
          : sha256.startChunkedConversion(digestSink);
      var received = 0;
      await for (final chunk in response.stream.timeout(_streamIdleTimeout)) {
        received += chunk.length;
        if (received > kMaxUpdateApkBytes) {
          throw UpdateDownloadException(
            'APK is larger than the $kMaxUpdateApkBytes byte limit',
          );
        }
        hashSink?.add(chunk);
        sink.add(chunk);
        onProgress?.call(received, expected);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      hashSink?.close();
      if (expected != null && received != expected) {
        throw UpdateDownloadException(
          'APK download ended at $received of $expected bytes',
        );
      }
      if (release.apkSha256 != null &&
          digestSink?.value?.toString() != release.apkSha256) {
        throw const UpdateDownloadException(
          'APK checksum did not match the release metadata',
        );
      }
      onProgress?.call(received, expected ?? received);
    } on UpdateDownloadException {
      rethrow;
    } on TimeoutException catch (e) {
      throw UpdateDownloadException('APK download timed out: $e');
    } on IOException catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } on http.ClientException catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } on Object catch (e) {
      throw UpdateDownloadException('Could not download APK: $e');
    } finally {
      try {
        await sink?.close();
      } on Object {
        // Ignore close errors after a failed transfer.
      }
      if (ownsClient) client.close();
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}
