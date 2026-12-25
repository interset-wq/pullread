import 'dart:convert';
import 'dart:typed_data';

import '../i18n/app_strings.dart';
import 'html_safe_markdown.dart';
import 'ipynb_images.dart';

/// Jupyter Notebook（.ipynb）→ Markdown 的轻量转换。
///
/// 展示级转换：markdown/code/raw 单元转为对应 Markdown；代码单元的输出保留
/// stdout/stderr 文本、text/plain，并尽量显示富输出——
/// - `image/png|jpeg|gif|svg`：解码后存进 [IpynbImageStore]，正文里只留
///   `pullread-ipynb://…` 短引用（复制全文/文内查找不会被 base64 污染）；
///   matplotlib 的 `<Figure ...>` 文本占位在有图时直接丢弃；
/// - `text/html` 里的简单表格降级成 Markdown 表格（pandas `df.head()`），
///   其它 HTML 输出只保留安全子集（标题/段落/强调/代码/列表/引用/链接）
///   并转成 Markdown，脚本样式与交互标签被剥离；解析不了就回退
///   text/plain，再不行给占位提示；
/// - stdout/stderr 清理 ANSI 控制序列，其它不支持的富输出或输出类型显示占位，
///   避免输出静默消失。
class IpynbConverter {
  /// 转换为 Markdown 源文本；解析失败时抛 [FormatException]。
  ///
  /// [includeImages] 为 false 时跳过内嵌图片（正文检索只需文字）：
  /// 不解 base64、不占内存，也不会把图片引用当成可搜索文本。
  static String toMarkdown(
    String source, {
    bool includeImages = true,
    AppStrings strings = AppStrings.en,
  }) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException catch (e) {
      throw FormatException(
        strings('ipynb.parseFailed', args: {'message': e.message}),
      );
    }
    if (json is! Map<String, dynamic> || json['cells'] is! List) {
      throw FormatException(strings('ipynb.invalidStructure'));
    }
    final cells = json['cells'] as List;
    final out = <String>[];
    for (final cell in cells) {
      if (cell is! Map<String, dynamic>) continue;
      final type = cell['cell_type'] as String?;
      final src = _joinSource(cell['source']);
      switch (type) {
        case 'markdown':
          if (src.isNotEmpty) out.add(src);
        case 'code':
          final lang = _cellLanguage(cell, json);
          out.add(_fence(src, lang));
          final outputMd = _outputsToMarkdown(
            cell['outputs'],
            includeImages: includeImages,
            strings: strings,
          );
          if (outputMd.isNotEmpty) out.add(outputMd);
        case 'raw':
          if (src.isNotEmpty) out.add(src);
      }
    }
    return out.join('\n\n');
  }

  static String _cellLanguage(
    Map<String, dynamic> cell,
    Map<String, dynamic> notebook,
  ) {
    final metadata = cell['metadata'];
    if (metadata is Map<String, dynamic>) {
      final langInfo = metadata['language_info'];
      if (langInfo is Map<String, dynamic> && langInfo['name'] is String) {
        return langInfo['name'] as String;
      }
    }
    // 回退到 notebook 级别语言
    final meta = notebook['metadata'];
    if (meta is Map<String, dynamic>) {
      final langInfo = meta['language_info'];
      if (langInfo is Map<String, dynamic> && langInfo['name'] is String) {
        return langInfo['name'] as String;
      }
    }
    return '';
  }

  /// source 可能是 string 或 string[]（每行含尾部 \n）。
  static String _joinSource(Object? source) {
    if (source is String) return source;
    if (source is List) {
      return source.map((e) => e.toString()).join();
    }
    return '';
  }

  static String _outputsToMarkdown(
    Object? outputs, {
    required bool includeImages,
    required AppStrings strings,
  }) {
    if (outputs is! List) return '';
    final blocks = <String>[];
    for (final output in outputs) {
      if (output is! Map<String, dynamic>) continue;
      final type = output['output_type'] as String?;
      switch (type) {
        case 'stream':
          final text = _stripAnsi(_joinSource(output['text']));
          if (text.isNotEmpty) blocks.add(_fence(text));
        case 'execute_result' || 'display_data':
          final data = output['data'];
          if (data is Map<String, dynamic>) {
            final block = _dataToMarkdown(
              data,
              includeImages: includeImages,
              strings: strings,
            );
            if (block != null) blocks.add(block);
          }
        case 'error':
          final ename = output['ename']?.toString() ?? 'Error';
          final evalue = _stripAnsi(output['evalue']?.toString() ?? '');
          blocks.add('> [!WARNING]\n> **$ename**: $evalue');
        default:
          if (type != null && type.isNotEmpty) {
            blocks.add(
              strings('ipynb.unsupportedOutputType', args: {'type': type}),
            );
          }
      }
    }
    return blocks.join('\n\n');
  }

  static String? _dataToMarkdown(
    Map<String, dynamic> data, {
    required bool includeImages,
    required AppStrings strings,
  }) {
    if (data.isEmpty) return null;
    if (includeImages) {
      final image = _imageMarkdown(data, strings);
      if (image != null) return image;
    }
    final html = _joinSource(data['text/html']);
    final table = _htmlTableMarkdown(data['text/html']);
    if (table != null) return table;
    if (html.isNotEmpty && !html.toLowerCase().contains('<table')) {
      final safeHtml = htmlOutputToMarkdown(html);
      if (safeHtml != null) return safeHtml;
    }
    final plain = _stripAnsi(_joinSource(data['text/plain']));
    if (plain.isNotEmpty) return _fence(plain);

    // 没有可显示的图片/文本时给出占位，避免富输出静默消失。
    final unsupported = <String>[];
    for (final mime in data.keys) {
      if (mime == 'text/plain') continue;
      if (!includeImages && _isImageMime(mime)) continue;
      final value = data[mime];
      if (value == null ||
          (value is String && value.isEmpty) ||
          (value is List && value.isEmpty)) {
        continue;
      }
      unsupported.add(mime);
    }
    if (unsupported.isEmpty) return null;
    if (unsupported.length == 1 && unsupported.first == 'text/html') {
      return strings('ipynb.htmlUnsupported');
    }
    return strings(
      'ipynb.unsupportedOutput',
      args: {'types': unsupported.join(strings('ipynb.listSeparator'))},
    );
  }

  static bool _isImageMime(String mime) =>
      _imageTypes.any((entry) => entry.$1 == mime);

  /// 终端控制序列：CSI（颜色/光标/清行等）、OSC（标题/超链接等）与其它 ESC 序列。
  static final RegExp _ansiEscape = RegExp(
    '\u001B(?:\\[[0-?]*[ -/]*[@-~]|\\][^\u0007\u001B]*(?:\u0007|\u001B\\\\)|[ -/]*[0-~])',
  );

  static String _stripAnsi(String text) => text.replaceAll(_ansiEscape, '');

  /// 围栏代码块：文本自带的换行不重复追加，避免正文里多出空行。
  static String _fence(String text, [String lang = '']) {
    final body = text.endsWith('\n') ? text : '$text\n';
    return '```$lang\n$body```';
  }

  /// 内嵌图片：优先位图（base64），svg 输出是文本。
  /// 返回 Markdown 图片语法；没有图片返回 null。
  static String? _imageMarkdown(Map<String, dynamic> data, AppStrings strings) {
    for (final (mime, ext) in _imageTypes) {
      final raw = data[mime];
      if (raw == null) continue;
      final Uint8List? bytes;
      if (mime == 'image/svg+xml') {
        final text = _joinSource(raw);
        bytes = text.isEmpty ? null : Uint8List.fromList(utf8.encode(text));
      } else {
        bytes = decodeBase64Payload(raw);
      }
      if (bytes == null || bytes.isEmpty) continue;
      final url = IpynbImageStore.put(bytes, ext: ext);
      return '![${strings('ipynb.imageAlt')}]($url)';
    }
    return null;
  }

  static const _imageTypes = [
    ('image/png', 'png'),
    ('image/jpeg', 'jpg'),
    ('image/gif', 'gif'),
    ('image/svg+xml', 'svg'),
  ];

  /// `text/html` 可能是 string 或 string[]；只有能降级成表格才返回内容。
  static String? _htmlTableMarkdown(Object? html) {
    final text = _joinSource(html);
    if (text.isEmpty || !text.contains('<table')) return null;
    return htmlTableToMarkdown(text);
  }
}
