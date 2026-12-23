import '../i18n/app_strings.dart';

/// Git LFS 指针文件识别：`git-lfs` 在克隆时若未拉取大文件内容，工作区里留下的
/// 是一个约 130 字节的文本指针（`version https://git-lfs.github.com/spec/v1`）。
///
/// 离线阅读器无法联网换回真实内容，但可以识别并明确告诉用户「这是 LFS 指针」，
/// 而不是把指针当成正文/代码展示。仅做纯文本读取，不调用 git-lfs。
class LfsPointer {
  const LfsPointer({this.oid, this.size});

  /// `oid sha256:...` 的算法前缀与十六进制值。
  final String? oid;

  /// `size <字节>`；解析失败为 null。
  final int? size;
}

/// 判断 [text] 是否是 Git LFS 指针文件（最多检查开头几行与整体长度）。
///
/// 指针规范：首行 `version https://git-lfs.github.com/spec/v1`，随后
/// `oid sha256:<64 位十六进制>` 和 `size <十进制字节数>`。为了容忍手工编辑
/// 或未来扩展键，这里只要求首行版本匹配且整体很短。
bool isLfsPointer(String text) => parseLfsPointer(text) != null;

/// 解析 LFS 指针；不是指针时返回 null。
LfsPointer? parseLfsPointer(String text) {
  var content = text;
  if (content.startsWith('\uFEFF')) content = content.substring(1);
  content = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  // 真实指针只有几十到一百多字节；留足余量，避免把正文里恰好引用该 URL
  // 的文档误判成指针。
  if (content.length > 2048) return null;
  final lines = content.split('\n');
  if (lines.isEmpty) return null;
  if (lines.first.trim() != 'version https://git-lfs.github.com/spec/v1') {
    return null;
  }
  String? oid;
  int? size;
  for (final raw in lines.skip(1)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('oid ')) {
      oid = line.substring(4).trim();
    } else if (line.startsWith('size ')) {
      size = int.tryParse(line.substring(5).trim());
    }
  }
  return LfsPointer(oid: oid, size: size);
}

/// 把 LFS 指针换成阅读页可渲染的 Markdown 提示。
///
/// 两套渲染引擎（Web markdown-it 与原生 markdown_widget）都能正常展示
/// blockquote，因此这段提示在两处外观一致；原始指针仍保留在 Raw 源码里。
String lfsPointerNoticeMarkdown(
  LfsPointer pointer, {
  AppStrings strings = AppStrings.en,
}) {
  final buffer = StringBuffer()
    ..writeln('> ${strings('lfs.noticeTitle')}')
    ..writeln('>')
    ..writeln('> ${strings('lfs.noticeBody')}');
  if (pointer.size != null && pointer.size! >= 0) {
    buffer.writeln('>');
    buffer.writeln(
      '> ${strings('lfs.noticeSize', args: {'size': pointer.size})}',
    );
  }
  if (pointer.oid != null && pointer.oid!.isNotEmpty) {
    buffer.writeln('>');
    buffer.writeln('> ${strings('lfs.noticeOid', args: {'oid': pointer.oid})}');
  }
  return buffer.toString();
}
