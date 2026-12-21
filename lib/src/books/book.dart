import 'docsify_config.dart';

/// 电子书章节：路径相对仓库根，统一使用 `/`。
class BookChapter {
  const BookChapter({required this.title, required this.path, this.depth = 0});

  final String title;
  final String path;
  final int depth;

  @override
  bool operator ==(Object other) =>
      other is BookChapter &&
      other.title == title &&
      other.path == path &&
      other.depth == depth;

  @override
  int get hashCode => Object.hash(title, path, depth);

  @override
  String toString() => 'BookChapter($path, depth: $depth)';
}

/// 章节来源：用户创建 > 显式清单 > SUMMARY.md > _sidebar.md > 自动推断。
enum BookOutlineSource { user, manifest, summary, sidebar, inferred }

/// 书籍格式/来源识别结果。
enum BookFormat {
  docsify,
  gitbook,
  mdbook,
  mkdocs,
  docusaurus,
  vuepress,
  vitepress,
  manifest,
  markdown,
  inferred;

  String get label => switch (this) {
    BookFormat.docsify => 'Docsify',
    BookFormat.gitbook => 'GitBook',
    BookFormat.mdbook => 'mdBook',
    BookFormat.mkdocs => 'MkDocs',
    BookFormat.docusaurus => 'Docusaurus',
    BookFormat.vuepress => 'VuePress',
    BookFormat.vitepress => 'VitePress',
    BookFormat.manifest => '书单',
    BookFormat.markdown => 'Markdown',
    BookFormat.inferred => '书籍',
  };
}

/// 按章节 depth 层级计算编号（如 1、1.1、1.1.1），支持任意嵌套。
///
/// 深度回退时深层计数器复位：1.2 之后回到 1.2.1 而不是 1.2.2。
List<String> computeChapterNumbers(List<int> depths) {
  if (depths.isEmpty) return const [];
  // 扫描结果常以书根下的第一层目录为 depth 1（docs/ch1/README.md），
  // 若直接按 depth 编号，整本书会从 1.1 开始。以最浅章节为基准 0，
  // 让第一层始终显示 1、2、3。
  final normalized = [for (final depth in depths) depth < 0 ? 0 : depth];
  var base = normalized.first;
  for (final depth in normalized) {
    if (depth < base) base = depth;
  }
  final counters = <int>[];
  final out = <String>[];
  for (final raw in normalized) {
    final d = raw - base;
    while (counters.length <= d) {
      counters.add(0);
    }
    counters[d] += 1;
    counters.removeRange(d + 1, counters.length);
    out.add(counters.take(d + 1).join('.'));
  }
  return out;
}

/// 一本书的章节大纲。
class BookOutline {
  const BookOutline({
    required this.rootPath,
    required this.title,
    required this.chapters,
    required this.source,
    this.author = '',
    this.description = '',
    this.coverPath,
    this.format,
    this.docsify,
    this.homepagePath,
  });

  /// 书根相对仓库根的目录；根目录为 `''`。
  final String rootPath;
  final String title;
  final List<BookChapter> chapters;
  final BookOutlineSource source;

  /// 从配置/README/清单中提取的元数据；缺失时为空字符串/null。
  final String author;
  final String description;

  /// 仓库相对的真实封面图片路径；没有检测到封面时为 null。
  final String? coverPath;

  /// 识别到的书籍格式（用户书单/自动推断可能为 null）。
  final BookFormat? format;

  /// docsify 站点配置（来自书根 `index.html` 的 `$docsify`）。
  final DocsifyConfig? docsify;

  /// docsify `homepage` 指定的首页文件（仓库相对路径）；其余情况为 null。
  final String? homepagePath;

  bool get isEmpty => chapters.isEmpty;

  int indexOfPath(String path) =>
      chapters.indexWhere((chapter) => chapter.path == path);
}

/// 可切换的书根候选。
class BookRoot {
  const BookRoot({
    required this.path,
    required this.title,
    required this.source,
    required this.chapterCount,
  });

  final String path;
  final String title;
  final BookOutlineSource source;
  final int chapterCount;
}
