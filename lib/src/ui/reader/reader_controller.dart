import 'dart:io';

import '../../git/repo_meta.dart';
import '../../i18n/app_strings.dart';
import '../../local/local_folder_service.dart';
import '../../notes/code_outline.dart';
import '../../notes/ipynb.dart';
import '../../notes/lfs_pointer.dart';
import '../../notes/markdown_source.dart';
import '../../notes/note_scanner.dart';
import '../../notes/obsidian_syntax.dart';
import '../../notes/tag_overrides.dart';
import '../../notes/toc.dart';
import '../../theme/app_prefs.dart';
import '../../utils/text_encoding.dart';

/// 单篇文档的加载与解析状态。
///
/// 只负责“把文件变成可渲染的正文 + 元数据”，不碰 Scaffold、滚动、查找条等
/// 视图状态；WebView 阅读页继续持有这些 UI 状态，分屏/电子书共用同一份解析。
class ReaderController {
  ReaderController({
    required this.note,
    required this.repoRoot,
    this.strings = AppStrings.en,
  });

  final NoteFile note;
  final String repoRoot;
  final AppStrings strings;

  String? title;
  List<String> tags = const [];

  /// 最近一次加载解析出的 front-matter（notebook 为空）。
  FrontMatter? frontMatter;

  /// 阅读页展示用元数据（tags / date / author / description / cover）。
  Map<String, Object?> get metadata {
    final out = <String, Object?>{
      if (frontMatter != null) ...frontMatter!.toMetadataJson(),
    };
    out.remove('tags');
    if (tags.isNotEmpty) out['tags'] = List<String>.unmodifiable(tags);
    return out;
  }

  String? get date => frontMatter?.date;
  String? get author => frontMatter?.author;
  String? get description => frontMatter?.description;
  String? get cover => frontMatter?.cover;

  /// 渲染用正文（front-matter/ipynb 转换之后），与 [toc] 行号同一坐标系。
  String? bodySource;
  List<TocEntry> toc = const [];
  List<String> imageUrls = const [];

  /// 原始文件内容（Raw 视图、导出、编辑器回写使用）。
  String? rawSource;
  List<CodeSymbol> rawOutline = const [];

  /// 非空表示原文件是 Git LFS 指针；正文已替换为说明提示，Raw 仍保留原文。
  LfsPointer? lfsPointer;

  int readingMinutes = 0;

  String get displayTitle => title ?? note.fileName;

  bool get rawIsNotebook => note.absolutePath.toLowerCase().endsWith('.ipynb');

  String get rawLanguage => rawIsNotebook ? 'json' : 'markdown';

  /// 读取当前文件并刷新解析状态，返回渲染正文。
  ///
  /// [normalizeHtml] 为 false 时保留原始 Markdown/HTML（front-matter、ipynb、
  /// MDX 模块语法仍会处理），供 WebView 阅读器交给前端 markdown-it 渲染；
  /// 原生阅读器保持默认的正则清洗路径。
  Future<String> load({bool normalizeHtml = true}) async {
    String raw;
    try {
      raw = decodeTextBytes(await File(note.absolutePath).readAsBytes());
    } on FileSystemException catch (error) {
      // 带上路径与 OS 原因：长路径、权限、文件消失等在报错里能直接分辨
      throw FileSystemException(
        strings(
          'reader.readFailedMessage',
          args: {
            'message': error.message,
            'reason': error.osError?.message ?? error.message,
            'path': note.absolutePath,
          },
        ),
        note.absolutePath,
        error.osError,
      );
    }
    rawSource = raw;
    rawOutline = _buildRawOutline(raw);
    RepoMeta.touchLastOpened(repoRoot, note.relativePath);
    RepoMeta.pushRecent(
      repoRoot,
      note.relativePath,
      // 本地镜像没有 .git，显式让所有镜像共用 <docs>/local 的全局记录，
      // 否则每个镜像各写一份，首页无法跨来源按时间排序。
      recentsRoot: LocalFolderService.isLocalMirror(repoRoot)
          ? File(repoRoot).parent.path
          : null,
    );
    final isMdx = note.absolutePath.toLowerCase().endsWith('.mdx');
    var body = raw;
    final pointer = parseLfsPointer(raw);
    lfsPointer = pointer;
    if (pointer != null) {
      // Git LFS 指针：不能把指针当正文；换成明确提示，原文保留给 Raw 视图。
      frontMatter = null;
      title = null;
      tags = const [];
      body = lfsPointerNoticeMarkdown(pointer, strings: strings);
    } else if (rawIsNotebook) {
      frontMatter = null;
      title = null;
      tags = const [];
      body = IpynbConverter.toMarkdown(raw, strings: strings);
    } else {
      final fm = FrontMatter.parse(raw);
      frontMatter = fm;
      title = fm.title;
      tags = TagOverrides.load(Directory(repoRoot)).apply(fm.tags);
      body = fm.body;
      // .mdx 的顶层 import/export 与 MDX 注释不参与阅读排版，
      // 但原始源码视图（[rawSource]）仍保留完整内容。
      if (isMdx) body = stripMdxModuleSyntax(body);
      if (AppPrefs.instance?.obsidianCompat ?? false) {
        body = transformObsidianSyntax(body);
      }
    }
    if (normalizeHtml) body = normalizeHtmlImages(body);
    bodySource = body;
    toc = extractToc(body);
    imageUrls = collectImageUrls(body);
    readingMinutes = estimateReadingMinutes(body);
    return body;
  }

  /// Raw 大纲：Markdown 复用 TOC 的标题解析（跳过围栏代码块），
  /// notebook 原文是 JSON，按代码启发式解析（通常为空）。
  List<CodeSymbol> _buildRawOutline(String raw) {
    if (rawIsNotebook) {
      final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      return extractCodeOutline(text, 'json');
    }
    return extractToc(raw)
        .take(maxCodeSymbols)
        .map(
          (entry) => CodeSymbol(
            line: entry.line + 1,
            name: entry.text,
            kind: 'section',
          ),
        )
        .toList(growable: false);
  }
}
