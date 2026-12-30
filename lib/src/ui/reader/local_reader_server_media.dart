part of 'local_reader_server.dart';

/// Remote image proxy: accepts only http/https URLs and replays the disk
/// cache first. Failures return 502 so the reader shows a retry placeholder.
Future<OfflineResponse> _remoteImageResponse(OfflineRequest request) async {
  final url = (request.uri.queryParameters['url'] ?? '').trim();
  if (!isRemoteImageUrl(url)) {
    throw const OfflineHttpException(400, 'Bad Request');
  }
  final force = request.uri.queryParameters['refresh'] == '1';
  final bytes = await fetchRemoteImageBytes(url, force: force);
  if (bytes == null || bytes.isEmpty) {
    throw const OfflineHttpException(502, 'Image Unavailable');
  }
  return OfflineResponse.bytes(
    bytes,
    contentType: _sniffImageContentType(bytes, Uri.parse(url).path),
    cacheControl: 'no-store',
    supportsRanges: false,
  );
}

/// Sniffs image type from magic bytes, falling back to the URL extension.
String _sniffImageContentType(Uint8List bytes, String urlPath) {
  bool startsWith(List<int> sig) {
    if (bytes.length < sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[i] != sig[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (startsWith(const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (startsWith(const [0x52, 0x49, 0x46, 0x46]) &&
      bytes.length >= 12 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (startsWith(const [0x42, 0x4D])) return 'image/bmp';
  if (startsWith(const [0x00, 0x00, 0x01, 0x00])) return 'image/x-icon';
  final head = String.fromCharCodes(bytes.take(512)).toLowerCase();
  if (head.contains('<svg') || head.contains('<?xml')) {
    return 'image/svg+xml';
  }
  final ext = p.url.extension(urlPath).toLowerCase();
  return _extendedMediaTypes[ext] ?? 'application/octet-stream';
}

const _extendedMediaTypes = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.avif': 'image/avif',
  '.bmp': 'image/bmp',
  '.ico': 'image/x-icon',
  '.svg': 'image/svg+xml',
};

/// URL-encodes each segment of a repository-relative path while keeping `/`.
String _encodePath(String relative) {
  if (relative.isEmpty) return '';
  return relative
      .split('/')
      .where((segment) => segment.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');
}
