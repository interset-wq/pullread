import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../books/book_index.dart';
import '../../books/user_books.dart';
import '../../i18n/app_strings.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../dialog_lifecycle_scope.dart';
import '../home_feed.dart';
import '../reader/book_reader_page.dart';
import 'book_editor_page.dart';

/// 从仓库目录树创建电子书：像浏览仓库源码树一样勾选文章或整个目录
/// （目录 = 递归其下全部受支持文件），确认后生成用户书单并进入书籍
/// 详情页——侧边栏文件随保存自动生成，层级与顺序之后可在详情页调整。
class BookCreateFromTreePage extends StatefulWidget {
  const BookCreateFromTreePage({
    required this.repoRoot,
    required this.files,
    super.key,
  });

  final Directory repoRoot;
  final List<NoteFile> files;

  @override
  State<BookCreateFromTreePage> createState() => _BookCreateFromTreePageState();
}

class _BookCreateFromTreePageState extends State<BookCreateFromTreePage> {
  /// 受支持的文档路径（相对仓库根，`/` 分隔，自然排序）。
  /// [widget.files] 为空时进入后台扫描（与书籍详情页同款兜底）。
  late List<String> _supported = _fromFiles(widget.files);
  bool _scanning = false;

  static List<String> _fromFiles(List<NoteFile> files) => [
    for (final file in files)
      if (NoteScanner.mdExtensions.contains(file.extension))
        file.relativePath.replaceAll('\\', '/'),
  ]..sort((a, b) => compareNatural(a.toLowerCase(), b.toLowerCase()));

  final Set<String> _expandedDirs = <String>{''};
  final Set<String> _selectedFiles = <String>{};

  @override
  void initState() {
    super.initState();
    if (_supported.isEmpty) {
      _scanning = true;
      _scanInBackground();
    }
  }

  Future<void> _scanInBackground() async {
    try {
      final files = await scanNotesInBackground(widget.repoRoot.path);
      await NoteIndexCache.write(widget.repoRoot.path, files);
      BookIndex.refreshFromFiles(widget.repoRoot.path, files);
      if (!mounted) return;
      setState(() {
        _supported = _fromFiles(files);
        _scanning = false;
      });
    } on Object {
      // 扫描失败保持空列表：页面会提示没有受支持的文档
      if (mounted) setState(() => _scanning = false);
    }
  }

  bool get _canCreate => _selectedFiles.isNotEmpty;

  /// [dirRel] 目录下（递归）的全部受支持文件。
  Iterable<String> _filesUnder(String dirRel) {
    final prefix = dirRel.isEmpty ? '' : '$dirRel/';
    return _supported.where(
      (path) => dirRel.isEmpty ? true : path.startsWith(prefix),
    );
  }

  /// 目录勾选状态：全选 / 部分选 / 未选（用于三态勾选框）。
  bool _dirAllSelected(String dirRel) =>
      _filesUnder(dirRel).every(_isFileSelected);

  bool _dirPartiallySelected(String dirRel) =>
      _filesUnder(dirRel).any(_isFileSelected);

  bool _isFileSelected(String path) =>
      _selectedFiles.contains(path) ||
      _selectedFiles.any((dir) => path.startsWith('$dir/'));

  void _toggleDir(String dirRel, bool checked) {
    final files = _filesUnder(dirRel).toList();
    if (checked) {
      _selectedFiles.addAll(files);
    } else {
      _selectedFiles.removeAll(files);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HomeTokens.of(context);
    final strings = context.strings;
    final count = _selectedCount();
    return Scaffold(
      backgroundColor: tokens.paper,
      appBar: AppBar(
        backgroundColor: tokens.paper,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 3,
        elevation: 0,
        iconTheme: IconThemeData(color: tokens.icon),
        title: Text(
          strings('books.createTitle'),
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: tokens.title,
          ),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    strings('books.createHint'),
                    style: TextStyle(fontSize: 12.5, color: tokens.meta),
                  ),
                ),
                const SizedBox(width: 12),
                // 已选计数徽章：随勾选实时更新
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: count > 0 ? tokens.greenTint : tokens.segment,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    strings('books.selectedCount', args: {'count': count}),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: count > 0 ? tokens.green : tokens.meta,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              decoration: BoxDecoration(
                color: tokens.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: _buildTree(tokens),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: SizedBox(
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _canCreate ? _create : null,
                icon: const Icon(Icons.auto_stories_outlined),
                label: Text(
                  _canCreate
                      ? strings(
                          'books.createButton',
                          args: {'selected': _selectedCountText(strings)},
                        )
                      : strings('books.selectFirst'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _selectedCountText(AppStrings strings) =>
      strings('books.selectedCount', args: {'count': _selectedCount()});

  int _selectedCount() {
    final paths = <String>{};
    for (final path in _supported) {
      if (_isFileSelected(path)) paths.add(path);
    }
    return paths.length;
  }

  Widget _buildTree(HomeTokens tokens) {
    if (_supported.isEmpty) {
      return Center(
        child: Text(
          context.s(_scanning ? 'books.scanning' : 'books.noSupportedDocs'),
        ),
      );
    }
    final rows = <({String? dir, String? name, String? path, int depth})>[];
    void walk(String dirRel, int depth) {
      final prefix = dirRel.isEmpty ? '' : '$dirRel/';
      final dirs = <String>{};
      final files = <String>[];
      for (final path in _supported) {
        if (!path.startsWith(prefix)) continue;
        final rest = path.substring(prefix.length);
        final slash = rest.indexOf('/');
        if (slash < 0) {
          files.add(path);
        } else {
          dirs.add(rest.substring(0, slash));
        }
      }
      for (final name in dirs.toList()..sort(compareNatural)) {
        final rel = '$prefix$name';
        rows.add((dir: rel, name: name, path: null, depth: depth));
        if (_expandedDirs.contains(rel)) walk(rel, depth + 1);
      }
      for (final path in files) {
        rows.add((dir: null, name: null, path: path, depth: depth));
      }
    }

    walk('', 0);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        final indent = row.depth * 18.0;
        Widget child;
        if (row.dir != null) {
          final open = _expandedDirs.contains(row.dir);
          final all = _dirAllSelected(row.dir!);
          final partial = !all && _dirPartiallySelected(row.dir!);
          final docCount = _filesUnder(row.dir!).length;
          child = ListTile(
            dense: true,
            contentPadding: EdgeInsets.only(left: 10 + indent, right: 10),
            leading: Checkbox(
              tristate: true,
              value: all ? true : (partial ? null : false),
              // 勾选只改选中状态，不改变目录的展开/折叠
              onChanged: (checked) =>
                  setState(() => _toggleDir(row.dir!, checked == true)),
            ),
            iconColor: tokens.green,
            title: Text(
              row.name!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.secondary,
              ),
            ),
            subtitle: Text(
              context.s('books.docCount', args: {'count': docCount}),
              style: TextStyle(fontSize: 11.5, color: tokens.meta),
            ),
            trailing: AnimatedRotation(
              turns: open ? 0 : -0.25,
              duration: const Duration(milliseconds: 150),
              child: Icon(Icons.expand_more, size: 20, color: tokens.chevron),
            ),
            onTap: () => setState(() {
              open
                  ? _expandedDirs.remove(row.dir)
                  : _expandedDirs.add(row.dir!);
            }),
          );
        } else {
          final path = row.path!;
          final selected = _isFileSelected(path);
          child = Container(
            color: selected ? tokens.greenTint : null,
            child: CheckboxListTile(
              dense: true,
              // 复选框统一在左，与目录行的勾选框位置一致
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.only(left: 10 + indent, right: 12),
              value: selected,
              onChanged: (checked) => setState(() {
                checked == true
                    ? _selectedFiles.add(path)
                    : _selectedFiles.remove(path);
              }),
              secondary: Icon(
                Icons.description_outlined,
                size: 19,
                color: selected ? tokens.green : tokens.chevron,
              ),
              title: Text(
                BookEditorPage.chapterTitleForPath(path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? tokens.green : tokens.secondary,
                ),
              ),
              subtitle: Text(
                path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: tokens.meta),
              ),
            ),
          );
        }
        return Column(
          children: [
            if (i > 0) Divider(height: 1, thickness: 1, color: tokens.divider),
            child,
          ],
        );
      },
    );
  }

  Future<void> _create() async {
    final paths = <String>[
      for (final path in _supported)
        if (_isFileSelected(path)) path,
    ];
    if (paths.isEmpty) return;
    final defaultName = widget.repoRoot.path.split(RegExp(r'[\\/]')).last;
    final controller = TextEditingController(text: defaultName);
    final name = await showDialogWithControllers<String>(
      context: context,
      controllers: [controller],
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('books.bookTitle')),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (_) => Navigator.pop(dialogContext, controller.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.s('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(dialogContext.s('books.create')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final chapters = [
      for (final path in paths)
        UserChapter(
          path: path,
          title: BookEditorPage.chapterTitleForPath(path),
          depth: path.split('/').length - 1,
        ),
    ];
    // GitHub 语义：书根 README/index 作为仓库介绍排在第一
    promoteHomeChapterFirst(chapters);
    final book = UserBook(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: name.trim(),
      rootPath: '',
      chapters: chapters,
    );
    if (!UserBookStore.save(widget.repoRoot.path, [book])) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.s('books.createFailed'))),
        );
      }
      return;
    }
    if (!mounted) return;
    // 进入书籍详情页：层级/顺序在详情页目录里继续调整
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => BookReaderPage(
          repoRoot: widget.repoRoot.path,
          rootPath: '',
          files: widget.files,
        ),
      ),
    );
  }
}
