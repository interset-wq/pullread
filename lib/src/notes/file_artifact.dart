import 'dart:typed_data';

/// Built-in, offline previewable document kinds.
enum DocumentPreviewKind { pdf, docx, spreadsheet, presentation }

/// Returns the built-in viewer kind for [extension], or null when the app
/// should keep the system-viewer/hex fallback path.
DocumentPreviewKind? documentPreviewKindForExtension(String extension) {
  return switch (extension.toLowerCase()) {
    '.pdf' => DocumentPreviewKind.pdf,
    '.docx' => DocumentPreviewKind.docx,
    '.xlsx' || '.xls' || '.ods' => DocumentPreviewKind.spreadsheet,
    '.pptx' => DocumentPreviewKind.presentation,
    _ => null,
  };
}

/// 二进制资产的通用 MIME 类型（Android 平台预览 Intent 用）。
String mimeTypeForExtension(String extension) {
  final ext = extension.toLowerCase();
  return switch (ext) {
    '.pdf' => 'application/pdf',
    '.doc' => 'application/msword',
    '.docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.odt' => 'application/vnd.oasis.opendocument.text',
    '.rtf' => 'application/rtf',
    '.xls' => 'application/vnd.ms-excel',
    '.xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.ods' => 'application/vnd.oasis.opendocument.spreadsheet',
    '.ppt' => 'application/vnd.ms-powerpoint',
    '.pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.odp' => 'application/vnd.oasis.opendocument.presentation',
    '.epub' => 'application/epub+zip',
    '.mobi' => 'application/x-mobipocket-ebook',
    '.azw3' => 'application/vnd.amazon.ebook',
    '.zip' => 'application/zip',
    '.gz' => 'application/gzip',
    '.bz2' => 'application/x-bzip2',
    '.xz' => 'application/x-xz',
    '.tar' => 'application/x-tar',
    '.rar' => 'application/vnd.rar',
    '.7z' => 'application/x-7z-compressed',
    '.jar' => 'application/java-archive',
    '.apk' => 'application/vnd.android.package-archive',
    '.ipa' => 'application/octet-stream',
    '.dmg' => 'application/x-apple-diskimage',
    '.iso' => 'application/x-iso9660-image',
    '.img' => 'application/octet-stream',
    '.msi' => 'application/x-msi',
    '.deb' => 'application/vnd.debian.binary-package',
    '.rpm' => 'application/x-rpm',
    '.pkg' => 'application/octet-stream',
    '.exe' => 'application/vnd.microsoft.portable-executable',
    '.dll' || '.so' || '.dylib' => 'application/octet-stream',
    '.bin' ||
    '.o' ||
    '.obj' ||
    '.a' ||
    '.lib' ||
    '.pdb' ||
    '.pyc' ||
    '.pyo' => 'application/octet-stream',
    '.class' => 'application/java-vm',
    '.dex' => 'application/vnd.android.dex',
    '.wasm' => 'application/wasm',
    '.swf' => 'application/x-shockwave-flash',
    '.ttf' => 'font/ttf',
    '.otf' => 'font/otf',
    '.woff' => 'font/woff',
    '.woff2' => 'font/woff2',
    '.eot' => 'application/vnd.ms-fontobject',
    '.ico' => 'image/x-icon',
    '.icns' => 'image/x-icns',
    '.psd' => 'image/vnd.adobe.photoshop',
    '.ai' || '.eps' || '.ps' => 'application/postscript',
    '.sketch' || '.fig' || '.xd' => 'application/octet-stream',
    '.sqlite' || '.sqlite3' || '.db' => 'application/vnd.sqlite3',
    '.tif' || '.tiff' => 'image/tiff',
    '.heic' => 'image/heic',
    '.heif' => 'image/heif',
    '.raw' => 'image/x-dcraw',
    '.mp3' => 'audio/mpeg',
    '.wav' => 'audio/wav',
    '.flac' => 'audio/flac',
    '.ogg' || '.oga' => 'audio/ogg',
    '.opus' => 'audio/opus',
    '.m4a' => 'audio/mp4',
    '.aac' => 'audio/aac',
    '.wma' => 'audio/x-ms-wma',
    '.aiff' || '.aif' => 'audio/aiff',
    '.mid' || '.midi' => 'audio/midi',
    '.mp4' => 'video/mp4',
    '.m4v' => 'video/x-m4v',
    '.avi' => 'video/x-msvideo',
    '.mov' => 'video/quicktime',
    '.mkv' => 'video/x-matroska',
    '.webm' => 'video/webm',
    '.ogv' => 'video/ogg',
    '.3gp' => 'video/3gpp',
    '.wmv' => 'video/x-ms-wmv',
    '.flv' => 'video/x-flv',
    '.mpg' || '.mpeg' => 'video/mpeg',
    _ => 'application/octet-stream',
  };
}

/// 每行展示的字节数。
const int kHexDumpBytesPerRow = 16;

/// 将一段文件字节格式化为经典十六进制 + ASCII 预览。
///
/// [offset] 是首字节在文件中的绝对偏移，用于左侧地址列；最后一行不足
/// [bytesPerRow] 时右侧补空格，ASCII 不可打印字节显示为 `.`。
String formatHexDump(
  Uint8List bytes, {
  required int offset,
  int bytesPerRow = kHexDumpBytesPerRow,
}) {
  assert(bytesPerRow > 0);
  if (bytes.isEmpty) return '';
  final lines = <String>[];
  for (var start = 0; start < bytes.length; start += bytesPerRow) {
    final end = start + bytesPerRow < bytes.length
        ? start + bytesPerRow
        : bytes.length;
    final row = bytes.sublist(start, end);
    final address = (offset + start).toRadixString(16).padLeft(8, '0');
    final hex = row
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(' ')
        .padRight(bytesPerRow * 3 - 1, ' ');
    final ascii = row
        .map(
          (byte) =>
              byte >= 0x20 && byte <= 0x7e ? String.fromCharCode(byte) : '.',
        )
        .join();
    lines.add('$address  $hex  |$ascii|');
  }
  return lines.join('\n');
}
