import 'package:material_ui/material_ui.dart';

/// 二进制资产在文件树和查看页使用的图标。
IconData artifactIconForExtension(String extension) {
  final ext = extension.toLowerCase();
  const document = {'.doc', '.docx', '.odt', '.rtf', '.epub', '.mobi', '.azw3'};
  const spreadsheet = {'.xls', '.xlsx', '.ods'};
  const presentation = {'.ppt', '.pptx', '.odp'};
  const audio = {
    '.mp3',
    '.wav',
    '.flac',
    '.ogg',
    '.oga',
    '.opus',
    '.m4a',
    '.aac',
    '.wma',
    '.aiff',
    '.aif',
    '.mid',
    '.midi',
  };
  const video = {
    '.mp4',
    '.m4v',
    '.avi',
    '.mov',
    '.mkv',
    '.webm',
    '.ogv',
    '.3gp',
    '.wmv',
    '.flv',
    '.mpg',
    '.mpeg',
  };
  const archive = {
    '.zip',
    '.gz',
    '.bz2',
    '.xz',
    '.tar',
    '.rar',
    '.7z',
    '.jar',
    '.apk',
    '.ipa',
    '.dmg',
    '.iso',
    '.img',
    '.msi',
    '.deb',
    '.rpm',
    '.pkg',
  };
  const font = {'.ttf', '.otf', '.woff', '.woff2', '.eot'};
  const design = {
    '.psd',
    '.ai',
    '.sketch',
    '.fig',
    '.xd',
    '.eps',
    '.ps',
    '.ico',
    '.icns',
  };
  if (ext == '.pdf') return Icons.picture_as_pdf_outlined;
  if (document.contains(ext)) return Icons.description_outlined;
  if (spreadsheet.contains(ext)) return Icons.table_chart_outlined;
  if (presentation.contains(ext)) return Icons.slideshow_outlined;
  if (audio.contains(ext)) return Icons.audiotrack_outlined;
  if (video.contains(ext)) return Icons.movie_outlined;
  if (archive.contains(ext)) return Icons.folder_zip_outlined;
  if (font.contains(ext)) return Icons.font_download_outlined;
  if (design.contains(ext)) return Icons.brush_outlined;
  return Icons.insert_drive_file_outlined;
}
