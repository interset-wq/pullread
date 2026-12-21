import 'dart:async';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../notes/ipynb.dart';
import '../notes/markdown_source.dart';
import '../notes/note_scanner.dart';
import '../utils/text_encoding.dart';
import 'image_cache.dart';

/// 离线图片预缓存：扫描仓库笔记里的远程图片地址，逐张下载进
/// [ImageDiskCache]（与阅读时共用 200MB LRU 预算）。
///
/// - 已有缓存默认跳过（复用预算与带宽）；失败项可重试；
/// - [ImagePrefetchCancelToken] 在每张图之间协作取消；
/// - 进度回调提供总数/完成数/复用/失败与当前地址，供对话框展示。
class ImagePrefetchPlan {
  const ImagePrefetchPlan({required this.fileCount, required this.urls});

  final int fileCount;
  final List<String> urls;

  bool get isEmpty => urls.isEmpty;
}

class ImagePrefetchCancelToken {
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;
}

class ImagePrefetchProgress {
  const ImagePrefetchProgress({
    required this.total,
    required this.completed,
    required this.downloaded,
    required this.reused,
    required this.failed,
    required this.currentUrl,
    required this.done,
  });

  final int total;
  final int completed;
  final int downloaded;
  final int reused;
  final int failed;
  final String currentUrl;
  final bool done;

  double? get fraction =>
      total == 0 ? (done ? 1 : null) : (completed / total).clamp(0.0, 1.0);
}

class ImagePrefetchResult {
  const ImagePrefetchResult({
    required this.total,
    required this.downloaded,
    required this.reused,
    required this.failed,
    required this.failedUrls,
    required this.cancelled,
  });

  final int total;
  final int downloaded;
  final int reused;
  final int failed;
  final List<String> failedUrls;
  final bool cancelled;

  int get completed => downloaded + reused;
}

/// 扫描仓库并生成远程图片计划；无网络请求，可放到后台 isolate 执行。
///
/// 跳过隐藏规则命中的文件、代码块内示例、徽章装饰图（shields/contrib/
/// star-history）与 data/file 等非 HTTP(S) 地址；按文档出现顺序去重。
ImagePrefetchPlan buildImagePrefetchPlanSync(
  String repoRoot, {
  bool useDefaults = true,
  List<String> customRules = const [],
  Set<String>? onlyPaths,
}) {
  final scanner = NoteScanner(
    useDefaults: useDefaults,
    customRules: customRules,
  );
  final files = scanner.scan(repoRoot).where((file) {
    if (!file.isMarkdown) return false;
    if (onlyPaths != null &&
        !onlyPaths.contains(file.relativePath.replaceAll('\\', '/'))) {
      return false;
    }
    // notebook 正文是 JSON 且图片多为内嵌 data，远程图片较少；不解析 JSON
    return file.extension != '.ipynb';
  }).toList();
  final seen = <String>{};
  final urls = <String>[];
  for (final file in files) {
    String raw;
    try {
      raw = decodeTextBytes(File(file.absolutePath).readAsBytesSync());
    } on Object {
      continue;
    }
    var body = FrontMatter.parse(raw).body;
    if (file.extension == '.mdx') body = stripMdxModuleSyntax(body);
    if (file.extension == '.ipynb') {
      try {
        body = IpynbConverter.toMarkdown(raw);
      } on Object {
        continue;
      }
    }
    for (final rawUrl in collectImageUrls(body)) {
      final url = rawUrl.trim();
      if (!isRemoteImageUrl(url) || _isDecorativeBadge(url)) continue;
      if (seen.add(url)) urls.add(url);
    }
  }
  return ImagePrefetchPlan(
    fileCount: files.length,
    urls: List<String>.unmodifiable(urls),
  );
}

Future<ImagePrefetchPlan> buildImagePrefetchPlanInBackground(
  String repoRoot, {
  bool useDefaults = true,
  List<String> customRules = const [],
  Set<String>? onlyPaths,
}) {
  return Isolate.run(
    () => buildImagePrefetchPlanSync(
      repoRoot,
      useDefaults: useDefaults,
      customRules: customRules,
      onlyPaths: onlyPaths,
    ),
  );
}

/// 是否为可下载的远程图片地址（仅 HTTP/HTTPS，排除 data/file 等）。
bool isRemoteImageUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
}

bool _isDecorativeBadge(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'img.shields.io' ||
      host == 'shields.io' ||
      host == 'contrib.rocks' ||
      host == 'api.star-history.com' ||
      host.endsWith('.shields.io');
}

/// 顺序预取 [urls] 到磁盘缓存；可安全重入（已缓存的直接计为 reused）。
///
/// 单张图超时/非 200/网络异常计入 failed 并继续，不打断整批；取消在两张图
/// 之间生效（进行中的 HTTP 请求最多等 [timeout] 后收尾）。
Future<ImagePrefetchResult> prefetchImages({
  required List<String> urls,
  void Function(ImagePrefetchProgress progress)? onProgress,
  ImagePrefetchCancelToken? cancelToken,
  bool refresh = false,
  Duration timeout = const Duration(seconds: 30),
  http.Client? client,
}) async {
  final total = urls.length;
  var completed = 0;
  var downloaded = 0;
  var reused = 0;
  var failed = 0;
  final failedUrls = <String>[];
  var cancelled = false;

  void emit(String current) {
    onProgress?.call(
      ImagePrefetchProgress(
        total: total,
        completed: completed,
        downloaded: downloaded,
        reused: reused,
        failed: failed,
        currentUrl: current,
        done: completed >= total && !cancelled,
      ),
    );
  }

  emit(total == 0 ? '' : urls.first);
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    for (final raw in urls) {
      if (cancelToken?.isCancelled ?? false) {
        cancelled = true;
        break;
      }
      final url = raw.trim();
      if (!isRemoteImageUrl(url)) {
        failed++;
        failedUrls.add(url);
        completed++;
        emit(url);
        continue;
      }
      if (!refresh) {
        final cached = await ImageDiskCache.read(url);
        if (cached != null) {
          reused++;
          completed++;
          emit(url);
          continue;
        }
      }
      final bytes = await fetchRemoteImageBytes(
        url,
        force: true,
        timeout: timeout,
        client: httpClient,
      );
      if (bytes != null) {
        downloaded++;
      } else {
        failed++;
        failedUrls.add(url);
      }
      completed++;
      emit(url);
    }
  } finally {
    if (ownClient) httpClient.close();
  }
  if (cancelToken?.isCancelled ?? false) cancelled = true;
  onProgress?.call(
    ImagePrefetchProgress(
      total: total,
      completed: completed,
      downloaded: downloaded,
      reused: reused,
      failed: failed,
      currentUrl: '',
      done: completed >= total,
    ),
  );
  return ImagePrefetchResult(
    total: total,
    downloaded: downloaded,
    reused: reused,
    failed: failed,
    failedUrls: List<String>.unmodifiable(failedUrls),
    cancelled: cancelled,
  );
}

/// 读取远程图片字节并写入磁盘缓存（阅读代理与预缓存共用）。
///
/// - `force=false` 时优先使用未过期缓存；过期缓存发条件请求，304 刷新
///   mtime 继续用旧图，网络失败也回退旧图（弱网/离线不白屏）；
/// - `force=true` 无条件重新下载，失败返回 null（重新下载动作要真实反馈）。
Future<Uint8List?> fetchRemoteImageBytes(
  String url, {
  bool force = false,
  Duration timeout = const Duration(seconds: 30),
  http.Client? client,
}) async {
  if (!isRemoteImageUrl(url)) return null;
  try {
    final cached = force ? null : await ImageDiskCache.read(url);
    if (cached != null && !force) {
      final stale = await ImageDiskCache.isStale(url);
      if (!stale) return cached;
      // 过期缓存尝试带校验器刷新；失败时仍返回旧图。
      final fresh = await _downloadImage(
        url,
        conditional: true,
        timeout: timeout,
        client: client,
      );
      if (fresh.bytes != null) {
        await ImageDiskCache.store(url, fresh.bytes!);
        return fresh.bytes;
      }
      if (fresh.notModified) {
        await ImageDiskCache.touch(url);
        return cached;
      }
      return cached;
    }
    final fresh = await _downloadImage(
      url,
      conditional: !force,
      timeout: timeout,
      client: client,
    );
    if (fresh.bytes != null) {
      await ImageDiskCache.store(url, fresh.bytes!);
      return fresh.bytes;
    }
    if (fresh.notModified) {
      final old = await ImageDiskCache.read(url);
      if (old != null) await ImageDiskCache.touch(url);
      return old;
    }
    return null;
  } on Object {
    return null;
  }
}

class _DownloadResult {
  const _DownloadResult({this.bytes, this.notModified = false});

  final Uint8List? bytes;
  final bool notModified;
}

Future<_DownloadResult> _downloadImage(
  String url, {
  required bool conditional,
  required Duration timeout,
  http.Client? client,
}) async {
  final headers = <String, String>{'User-Agent': 'Mozilla/5.0'};
  if (conditional && !_isDecorativeBadge(url)) {
    final v = await ImageDiskCache.readValidators(url);
    if (v?.etag != null) {
      headers['If-None-Match'] = v!.etag!;
    } else if (v?.lastModified != null) {
      headers['If-Modified-Since'] = v!.lastModified!;
    }
  }
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    final res = await httpClient
        .get(Uri.parse(url), headers: headers)
        .timeout(timeout);
    if (res.statusCode == 304) {
      return const _DownloadResult(notModified: true);
    }
    if (res.statusCode == 200) {
      final bytes = res.bodyBytes;
      if (bytes.isEmpty) return const _DownloadResult();
      await ImageDiskCache.storeValidators(
        url,
        res.headers['etag'],
        res.headers['last-modified'],
      );
      return _DownloadResult(bytes: bytes);
    }
    return const _DownloadResult();
  } on Object {
    return const _DownloadResult();
  } finally {
    if (ownClient) httpClient.close();
  }
}
