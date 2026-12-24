import 'package:flutter/widgets.dart';

import '../i18n/app_strings.dart';
import '../utils/text_encoding.dart';

/// 编码名称的本地化标签（UTF-8 / GBK / UTF-16 等）。
String encodingDisplayName(BuildContext context, TextFileEncoding encoding) {
  final key = switch (encoding) {
    TextFileEncoding.utf8 => 'code.encoding.utf8',
    TextFileEncoding.utf8Bom => 'code.encoding.utf8Bom',
    TextFileEncoding.gbk => 'code.encoding.gbk',
    TextFileEncoding.utf16le => 'code.encoding.utf16le',
    TextFileEncoding.utf16be => 'code.encoding.utf16be',
  };
  return context.s(key);
}

/// 换行风格的本地化标签（LF / CRLF / CR / 混用 / 无换行）。
String lineEndingDisplayName(BuildContext context, TextLineEnding ending) {
  final key = switch (ending) {
    TextLineEnding.lf => 'code.lineEnding.lf',
    TextLineEnding.crlf => 'code.lineEnding.crlf',
    TextLineEnding.cr => 'code.lineEnding.cr',
    TextLineEnding.mixed => 'code.lineEnding.mixed',
    TextLineEnding.none => 'code.lineEnding.none',
  };
  return context.s(key);
}
