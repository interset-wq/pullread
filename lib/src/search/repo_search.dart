import 'dart:io';
import 'dart:isolate';

import '../annotations/annotation_store.dart';
import '../i18n/app_strings.dart';
import '../notes/ipynb.dart';
import '../notes/markdown_source.dart';
import '../notes/note_scanner.dart';
import '../utils/text_encoding.dart';
import 'text_search.dart';

/// 一页正文检索结果：当前页命中 + 命中文件总数，供 UI 分页加载更多。
class RepoSearchPage {
  const RepoSearchPage({
    required this.results,
    required this.totalHitFiles,
    required this.offset,
  });

  /// 本页的命中文件（按排序规则稳定排序）。
  final List<FileSearchResult> results;

  /// 截断前的命中文件总数。
  final int totalHitFiles;

  /// 本页在全部命中里的起始下标。
  final int offset;

  bool get hasMore => offset + results.length < totalHitFiles;
}

/// 仓库正文检索：在后台 isolate 里读候选文件、匹配、抽取摘要，
/// 主 isolate 只负责展示（大仓库不卡 UI）。
///
/// 刻意不建倒排索引：中文 2-gram 倒排的条目数与正文字符数同量级，
/// 在手机上序列化成 JSON 往往比正文本身还大；而笔记仓库的正文通常只有
/// 几 MB，读盘（页缓存）＋线性 `indexOf` 已经足够快，且没有索引过期问题。
///
/// 结果按页返回（默认每页 [maxHitFiles] 个命中文件），UI 用
/// [RepoSearchPage.totalHitFiles] 显示总数并在需要时请求下一页。
class RepoSearchService {
  /// 单个文件参与检索的大小上限：超大文件（日志/导出）跳过，避免拖慢。
  static const maxFileBytes = 2 * 1024 * 1024;

  /// 每页/默认最多返回多少个命中文件（按命中次数排序）。
  static const maxHitFiles = 60;

  /// 检索 [repoRoot] 下 md / ipynb 的正文，返回第一页结果。
  ///
  /// [files] 传入已扫描好的列表可复用仓库页缓存；为 null 时在 isolate
  /// 内自行扫描（遵守同一套 ignore 规则）。
  /// [titleOnly] 为 true 时只按文件名/路径匹配，不读文件内容（快得多，
  /// 命中不含摘要，仅作为文件清单过滤）。
  static Future<List<FileSearchResult>> search({
    required String repoRoot,
    required String query,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
    bool titleOnly = false,
    AppStrings strings = AppStrings.en,
  }) async {
    final page = await searchPage(
      repoRoot: repoRoot,
      query: query,
      files: files,
      useDefaults: useDefaults,
      customRules: customRules,
      titleOnly: titleOnly,
      strings: strings,
    );
    return page.results;
  }

  /// 分页检索：返回从 [offset] 开始的 [limit] 个命中文件及总数。
  static Future<RepoSearchPage> searchPage({
    required String repoRoot,
    required String query,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
    bool titleOnly = false,
    int offset = 0,
    int limit = maxHitFiles,
    AppStrings strings = AppStrings.en,
  }) {
    final languageCode = strings.locale.languageCode;
    final q = query.trim();
    final start = offset < 0 ? 0 : offset;
    if (q.isEmpty) {
      return Future.value(
        RepoSearchPage(results: const [], totalHitFiles: 0, offset: start),
      );
    }
    return Isolate.run(
      () => searchPageSync(
        repoRoot: repoRoot,
        query: q,
        files: files,
        useDefaults: useDefaults,
        customRules: customRules,
        titleOnly: titleOnly,
        offset: start,
        limit: limit,
        strings: AppStrings.forLanguageCode(languageCode),
      ),
    );
  }

  /// 同步实现（isolate 入口也直接调它，便于单测）。
  static List<FileSearchResult> searchSync({
    required String repoRoot,
    required String query,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
    bool titleOnly = false,
    int offset = 0,
    int limit = maxHitFiles,
    AppStrings strings = AppStrings.en,
  }) {
    return searchPageSync(
      repoRoot: repoRoot,
      query: query,
      files: files,
      useDefaults: useDefaults,
      customRules: customRules,
      titleOnly: titleOnly,
      offset: offset,
      limit: limit,
      strings: strings,
    ).results;
  }

  /// 同步分页实现：先对全部命中稳定排序，再按 [offset] / [limit] 切片。
  /// 排序带路径兜底，跨页结果不会重复或遗漏。
  static RepoSearchPage searchPageSync({
    required String repoRoot,
    required String query,
    List<NoteFile>? files,
    bool useDefaults = true,
    List<String> customRules = const [],
    bool titleOnly = false,
    int offset = 0,
    int limit = maxHitFiles,
    AppStrings strings = AppStrings.en,
  }) {
    final q = query.trim();
    final start = offset < 0 ? 0 : offset;
    if (q.isEmpty) {
      return RepoSearchPage(results: const [], totalHitFiles: 0, offset: start);
    }
    final candidates =
        files ??
        NoteScanner(
          useDefaults: useDefaults,
          customRules: customRules,
        ).scan(repoRoot);
    final results = <FileSearchResult>[];
    final terms = splitSearchTerms(q);
    if (titleOnly) {
      for (final note in candidates) {
        final path = note.relativePath.toLowerCase();
        if (terms.every(path.contains)) {
          results.add(
            FileSearchResult(
              relativePath: note.relativePath,
              matches: 1,
              snippets: const [],
            ),
          );
        }
      }
      results.sort((a, b) => a.relativePath.compareTo(b.relativePath));
    } else {
      for (final note in candidates) {
        if (!_isSearchable(note)) continue;
        final String content;
        try {
          final stat = File(note.absolutePath).statSync();
          if (stat.size > maxFileBytes) continue;
          final raw = decodeTextBytes(
            File(note.absolutePath).readAsBytesSync(),
          );
          content = note.extension == '.ipynb'
              // 检索只要文字：跳过内嵌图片的解码与内存占用
              ? IpynbConverter.toMarkdown(
                  raw,
                  includeImages: false,
                  strings: strings,
                )
              // 与阅读页保持同一段正文：剥掉 front matter（否则搜 tags/date
              // 能命中，但打开文章后文内查找为 0 处），`.mdx` 还要剥掉
              // import/export，最后做 HTML 图片归一化。
              : _markdownBody(raw, isMdx: note.extension == '.mdx');
        } on Object {
          // 读不了的文件跳过（权限/编码/正在写入）
          continue;
        }
        final hit = searchInText(
          relativePath: note.relativePath,
          content: content,
          query: q,
        );
        if (hit != null) results.add(hit);
      }
      _mergeAnnotationHits(repoRoot: repoRoot, query: q, results: results);
      results.sort((a, b) {
        // 标题/路径里命中全部关键词的排前面：搜「flutter 状态」时，
        // flutter-state.md 比正文里凑巧出现两词的长文更可能是目标。
        final rankA = _titleRank(a.relativePath, terms);
        final rankB = _titleRank(b.relativePath, terms);
        if (rankA != rankB) return rankA.compareTo(rankB);
        final byCount = b.matches.compareTo(a.matches);
        return byCount != 0
            ? byCount
            : a.relativePath.compareTo(b.relativePath);
      });
    }
    final total = results.length;
    if (start >= total || limit <= 0) {
      return RepoSearchPage(
        results: const [],
        totalHitFiles: total,
        offset: start,
      );
    }
    final end = start + limit > total ? total : start + limit;
    return RepoSearchPage(
      results: results.sublist(start, end),
      totalHitFiles: total,
      offset: start,
    );
  }

  /// 把批注（引文 + 笔记 + 章节标题）的命中并入文件检索结果：
  /// 同一文件累加命中数并追加带标记的摘要；正文没命中但批注命中的文件
  /// 也会出现在结果里。
  static void _mergeAnnotationHits({
    required String repoRoot,
    required String query,
    required List<FileSearchResult> results,
  }) {
    final annotations = AnnotationStore.read(repoRoot);
    if (annotations.isEmpty) return;
    final byPath = <String, FileSearchResult>{
      for (final result in results) result.relativePath: result,
    };
    final addedSnippets = <String, List<SearchSnippet>>{};
    final addedMatches = <String, int>{};
    for (final annotation in annotations) {
      final path = annotation.relativePath;
      if (path.isEmpty) continue;
      final content = [
        annotation.quote,
        if (annotation.note.trim().isNotEmpty) annotation.note,
        if (annotation.heading != null && annotation.heading!.isNotEmpty)
          annotation.heading!,
      ].join('\n');
      final hit = searchInText(
        relativePath: path,
        content: content,
        query: query,
        maxSnippets: 2,
      );
      if (hit == null) continue;
      addedMatches[path] = (addedMatches[path] ?? 0) + hit.matches;
      final list = addedSnippets.putIfAbsent(path, () => []);
      for (final snippet in hit.snippets) {
        if (list.length >= 2) break;
        list.add(
          SearchSnippet(
            line: snippet.line,
            text: snippet.text,
            highlights: snippet.highlights,
            fromAnnotation: true,
          ),
        );
      }
    }
    if (addedMatches.isEmpty) return;
    for (final path in addedMatches.keys) {
      final existing = byPath[path];
      final snippets = addedSnippets[path] ?? const <SearchSnippet>[];
      byPath[path] = existing == null
          ? FileSearchResult(
              relativePath: path,
              matches: addedMatches[path]!,
              snippets: snippets,
            )
          : FileSearchResult(
              relativePath: existing.relativePath,
              matches: existing.matches + addedMatches[path]!,
              snippets: [...existing.snippets, ...snippets],
            );
    }
    results
      ..clear()
      ..addAll(byPath.values);
  }

  /// 与阅读页一致的正文预处理：front matter → `.mdx` 模块语法 → HTML 图片。
  static String _markdownBody(String raw, {required bool isMdx}) {
    final body = FrontMatter.parse(raw).body;
    return normalizeHtmlImages(isMdx ? stripMdxModuleSyntax(body) : body);
  }

  static bool _isSearchable(NoteFile note) =>
      note.extension == '.md' ||
      note.extension == '.markdown' ||
      note.extension == '.mdx' ||
      note.extension == '.ipynb';

  /// 0 = 路径里包含全部关键词（排序优先级最高）。
  static int _titleRank(String relativePath, List<String> terms) {
    final path = relativePath.toLowerCase();
    return terms.every(path.contains) ? 0 : 1;
  }
}
