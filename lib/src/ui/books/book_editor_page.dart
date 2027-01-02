import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../books/book.dart';
import '../../books/book_index.dart';
import '../../books/book_outline.dart';
import '../../books/user_books.dart';
import '../../i18n/app_strings.dart';
import '../../notes/note_index.dart';
import '../../notes/note_scanner.dart';
import '../dialog_lifecycle_scope.dart';

/// 创建 / 编辑用户电子书：编辑器就是目录树本身。
///
/// 操作逻辑（所见即所得）：
/// - 打开即生成目录：现有大纲（sidebar / SUMMARY / docsify）优先导入，
///   没有则按自然顺序生成整仓库初稿；
/// - 每行一个章节：点标题行内改名，⋮ 菜单上移/下移/升级/降级/删除，
///   拖拽同样可排序；
/// - 右下角 +：从全部 Markdown 文件挑选，插入到选中章节之后；
/// - 改动即保存：没有保存按钮，每次操作直接写回 `.meta` 并同步
///   sidebar 文件，退出即完成。
class BookEditorPage extends StatefulWidget {
  const BookEditorPage({
    required this.sources,
    this.initialSource,
    this.book,
    this.initialRootPath = '',
    super.key,
  });

  /// 可选来源根目录（Git 仓库 + 本地镜像）。
  final List<Directory> sources;

  /// 编辑已有书单时固定的来源。
  final Directory? initialSource;

  /// 传入则为编辑模式；null 为新建。
  final UserBook? book;

  /// 新建时的书根（相对仓库根，'' = 仓库根）：导入现有大纲与保存时使用，
  /// 让从阅读页进入的编辑器对着当前书根操作而不是仓库根。
  final String initialRootPath;

  /// Markdown 文件判定（供扫描与手动添加共用）。
  static bool isMarkdown(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  /// 扫描文档目录：按 [scanDir] 过滤（null = 默认 docs/doc；'' = 整个仓库；
  /// 其他 = 一级目录前缀），保留目录层级——相对扫描根的目录层数写入 depth，
  /// 同一子目录的章节归入同一缩进层级（如 `chapter1/xxx.md` 与
  /// `chapter1/yyy.md` 属于同一部分）。
  static List<UserChapter> scanChapters(List<NoteFile> files, String? scanDir) {
    final chapters = <UserChapter>[];
    for (final file in files) {
      final path = file.relativePath.replaceAll('\\', '/');
      // 只收 Markdown：整仓库扫描时图片等资源不进章节列表
      if (!isMarkdown(path)) continue;
      final lower = path.toLowerCase();
      String inside;
      if (scanDir == null) {
        if (!(lower.startsWith('docs/') || lower.startsWith('doc/'))) continue;
        inside = lower.startsWith('docs/')
            ? path.substring(5)
            : path.substring(4);
      } else if (scanDir.isEmpty) {
        inside = path;
      } else {
        if (!lower.startsWith('$scanDir/')) continue;
        inside = path.substring(scanDir.length + 1);
      }
      final depth = inside.split('/').length - 1;
      chapters.add(
        UserChapter(path: path, title: chapterTitleForPath(path), depth: depth),
      );
    }
    chapters.sort(
      (a, b) => compareNatural(a.path.toLowerCase(), b.path.toLowerCase()),
    );
    return chapters;
  }

  /// 目录 item 标题 = 文件名（去扩展名、逐字保留）。
  static String baseTitleForPath(String path) {
    final base = path.replaceAll('\\', '/').split('/').last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  /// README 是目录入口而不是独立章节：用父目录名作标题，避免整本书
  /// 出现一排同名的「README」。其他文件仍用文件名。
  static String chapterTitleForPath(String path) {
    final base = baseTitleForPath(path);
    if (base.toLowerCase() != 'readme') return base;
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length >= 2) return parts[parts.length - 2];
    return base;
  }

  @override
  State<BookEditorPage> createState() => _BookEditorPageState();
}

class _BookEditorPageState extends State<BookEditorPage> {
  late Directory? _source = widget.initialSource ?? _firstSource();
  late final TextEditingController _titleController = TextEditingController(
    text: widget.book?.title ?? '',
  );

  /// 用户是否手动改过书名：未改过则跟随来源名自动填充
  late bool _titleTouched = widget.book != null;
  late String? _editId = widget.book?.id;
  late final List<UserChapter> _chapters = [...?widget.book?.chapters];
  List<NoteFile> _files = const [];
  bool _loadingFiles = false;

  /// 当前选中的章节下标：新添加的章节插入到它之后；未选中则追加末尾。
  int? _selectedIndex;

  Directory? _firstSource() =>
      widget.sources.isEmpty ? null : widget.sources.first;

  static String _sourceName(Directory source) =>
      source.path.split(RegExp(r'[\\/]')).last;

  @override
  void initState() {
    super.initState();
    if (widget.book == null && _source != null) {
      _titleController.text = _sourceName(_source!);
    }
    _loadFiles();
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    final source = _source;
    if (source == null) return;
    setState(() => _loadingFiles = true);
    final cached = NoteIndexCache.read(source.path);
    List<NoteFile> files;
    if (cached != null) {
      files = cached;
    } else {
      try {
        files = await scanNotesInBackground(source.path);
        await NoteIndexCache.write(source.path, files);
      } on Object {
        files = const [];
      }
    }
    BookIndex.refreshFromFiles(source.path, files);
    // 切换来源时旧请求可能晚于新请求返回；必须丢弃，否则会把上一个
    // 来源的章节路径塞进新书单（保存后全部被当缺失章节过滤）。
    if (!mounted || _source != source) return;
    setState(() {
      _files = files;
      _loadingFiles = false;
    });
    // 新建书单且未添加章节时的自动生成，优先级从高到低：
    // 1. 导入现有大纲（SUMMARY / _sidebar / docsify 路由侧边栏）；
    // 2. 整仓库自然排序生成初稿。两者都不需要用户选范围。
    if (widget.book == null && _chapters.isEmpty) {
      final outline = BookOutlineReader.read(
        source.path,
        widget.initialRootPath,
        files,
        strings: context.strings,
      );
      if (outline != null && outline.source != BookOutlineSource.user) {
        setState(() {
          _chapters.addAll([
            for (final chapter in outline.chapters)
              UserChapter(
                path: chapter.path,
                title: chapter.title,
                depth: chapter.depth,
              ),
          ]);
        });
        if (!_titleTouched) {
          setState(() => _titleController.text = outline.title);
        }
        _persist();
        return;
      }
      final draft = BookEditorPage.scanChapters(_files, '');
      if (draft.isNotEmpty) {
        // GitHub 语义：书根 README/index 作为仓库介绍排在第一
        promoteHomeChapterFirst(draft);
        if (mounted && _source == source) {
          setState(() => _chapters.addAll(draft));
          _persist();
        }
      }
    }
  }

  /// 改动即保存：每次章节/书名操作后自动写回 `.meta` 并同步 sidebar
  /// 文件；失败仅提示，不阻塞继续编辑。
  Future<void> _persist() async {
    final source = _source;
    if (source == null) return;
    if (_titleController.text.trim().isEmpty) return;
    final books = [...UserBookStore.read(source.path)];
    final seen = <String>{};
    final chapters = [
      for (final chapter in _chapters)
        if (seen.add(chapter.path)) chapter,
    ];
    final book = UserBook(
      id: _editId ??= DateTime.now().microsecondsSinceEpoch.toString(),
      title: _titleController.text.trim(),
      // 编辑时保留原书根；新建沿用进入时的书根，避免保存后书单被移走。
      rootPath: widget.book?.rootPath ?? widget.initialRootPath,
      description: widget.book?.description ?? '',
      origin: widget.book?.origin ?? '',
      chapters: chapters,
    );
    books.removeWhere((b) => b.id == book.id);
    books.add(book);
    if (!UserBookStore.save(source.path, books)) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.s('books.saveFailed'))));
      }
    }
  }

  void _moveChapter(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _chapters.length) return;
    setState(() {
      final chapter = _chapters.removeAt(index);
      _chapters.insert(target, chapter);
      _selectedIndex = target;
    });
    _persist();
  }

  /// 升级/降级 = 调整缩进层级（sidebar 里的层级），最小 0。
  void _changeDepth(int index, int delta) {
    setState(() {
      final chapter = _chapters[index];
      _chapters[index] = chapter.copyWith(
        depth: (chapter.depth + delta).clamp(0, 8),
      );
      _selectedIndex = index;
    });
    _persist();
  }

  void _removeChapter(int index) {
    setState(() => _chapters.removeAt(index));
    _persist();
  }

  Future<void> _renameChapter(int index) async {
    final chapter = _chapters[index];
    final controller = TextEditingController(text: chapter.title);
    final value = await showDialogWithControllers<String>(
      context: context,
      controllers: [controller],
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('books.renameChapter')),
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
            child: Text(dialogContext.s('books.confirm')),
          ),
        ],
      ),
    );
    final title = value?.trim() ?? '';
    if (title.isEmpty || title == chapter.title) return;
    if (!mounted || index >= _chapters.length) return;
    setState(() {
      _chapters[index] = chapter.copyWith(title: title);
    });
    _persist();
  }

  /// 添加章节：目录树浏览（与仓库页的目录树一致），只列受支持的格式；
  /// 勾选后插入到选中章节之后，未选中则追加末尾。
  Future<void> _addChapters() async {
    if (_files.isEmpty) return;
    final inBook = _chapters.map((c) => c.path).toSet();
    final candidates = [
      for (final file in _files)
        if (BookEditorPage.isMarkdown(file.relativePath))
          file.relativePath.replaceAll('\\', '/'),
    ];
    if (candidates.isEmpty) return;
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) {
        final selected = <String>[];
        final expanded = <String>{''};

        // 树条目：目录行（dir 非空）或文件行（path 非空）
        final rows = <({String? dir, String? name, String? path, int depth})>[];
        void walk(String dirRel, int depth) {
          final prefix = dirRel.isEmpty ? '' : '$dirRel/';
          final dirs = <String>{};
          final files = <String>[];
          for (final path in candidates) {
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
            if (expanded.contains(rel)) walk(rel, depth + 1);
          }
          for (final path in files) {
            rows.add((dir: null, name: null, path: path, depth: depth));
          }
        }

        return StatefulBuilder(
          builder: (context, setDialogState) {
            rows.clear();
            walk('', 0);
            return AlertDialog(
              title: Text(context.s('books.addChapters')),
              content: SizedBox(
                width: 480,
                height: 460,
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    final indent = row.depth * 20.0;
                    if (row.dir != null) {
                      final open = expanded.contains(row.dir);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.only(left: indent),
                        leading: Icon(
                          open ? Icons.folder_open : Icons.folder,
                          size: 20,
                          color: Theme.of(dialogContext).colorScheme.primary,
                        ),
                        title: Text(row.name!),
                        onTap: () => setDialogState(() {
                          open
                              ? expanded.remove(row.dir)
                              : expanded.add(row.dir!);
                        }),
                      );
                    }
                    final path = row.path!;
                    final added = inBook.contains(path);
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.only(left: indent),
                      value: selected.contains(path) || added,
                      // 已在书里的文件不能再选（避免重复章节）
                      onChanged: added
                          ? null
                          : (checked) => setDialogState(() {
                              checked == true
                                  ? selected.add(path)
                                  : selected.remove(path);
                            }),
                      title: Text(
                        BookEditorPage.baseTitleForPath(path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: added
                          ? Text(context.s('books.alreadyAdded'))
                          : null,
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(dialogContext.s('common.cancel')),
                ),
                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, selected),
                  child: Text(
                    dialogContext.s(
                      'books.addCount',
                      args: {'count': selected.length},
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    if (picked == null || picked.isEmpty) return;
    setState(() {
      var at = _selectedIndex == null
          ? _chapters.length
          : (_selectedIndex! + 1).clamp(0, _chapters.length);
      for (final path in picked) {
        _chapters.insert(
          at++,
          UserChapter(
            path: path,
            title: BookEditorPage.chapterTitleForPath(path),
          ),
        );
      }
      _selectedIndex = at - 1;
    });
    _persist();
  }

  /// 删除整本电子书：确认后从 `.meta` 移除并返回列表页。
  Future<void> _deleteBook() async {
    final source = _source;
    final id = _editId;
    if (source == null || id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.s('books.deleteEbook')),
        content: Text(dialogContext.s('books.deleteEbookBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.s('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.s('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final books = [...UserBookStore.read(source.path)];
    books.removeWhere((book) => book.id == id);
    if (!UserBookStore.save(source.path, books)) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.s('books.deleteFailed'))));
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  /// 查看当前章节列表生成的 docsify `_sidebar.md` 内容：编辑目录的每个
  /// 操作（添加/删除/移动）保存后都会同步到 `.meta` 里的 sidebar 文件，
  /// 此处展示的就是那份文件的内容，可一键复制进仓库直接当 docsify 侧边栏。
  void _showSidebarDialog() {
    if (_source == null) return;
    final preview = UserBook(
      id: _editId ?? 'preview',
      title: _titleController.text.trim(),
      rootPath: widget.book?.rootPath ?? '',
      description: widget.book?.description ?? '',
      chapters: [..._chapters],
    ).toSidebarMarkdown();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('_sidebar.md'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: SelectableText(
              preview.isEmpty
                  ? dialogContext.s('books.noChaptersPreview')
                  : preview,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: preview.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: preview));
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(
                          content: Text(dialogContext.s('books.sidebarCopied')),
                        ),
                      );
                    }
                  },
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: Text(dialogContext.s('common.copy')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.s('common.close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.book != null;
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            context.s(editing ? 'books.editEbook' : 'books.createTitle'),
          ),
          actions: [
            if (editing)
              IconButton(
                tooltip: context.s('books.deleteEbook'),
                icon: const Icon(Icons.delete_outline),
                onPressed: _deleteBook,
              ),
            IconButton(
              tooltip: context.s('books.viewTocFile'),
              icon: const Icon(Icons.description_outlined),
              onPressed: _chapters.isEmpty ? null : _showSidebarDialog,
            ),
          ],
        ),
        body: widget.sources.isEmpty
            ? Center(child: Text(context.s('books.noSources')))
            : _buildBody(),
        floatingActionButton: FloatingActionButton(
          heroTag: 'book-editor-add',
          tooltip: context.s('books.addChapters'),
          onPressed: _files.isEmpty ? null : _addChapters,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }

  Widget _buildBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _titleController,
            decoration: InputDecoration(
              labelText: context.s('books.bookTitle'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              _titleTouched = true;
              _persist();
            },
          ),
        ),
        if (widget.book == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: DropdownButtonFormField<Directory>(
              initialValue: _source,
              decoration: InputDecoration(
                labelText: context.s('books.labelSource'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final source in widget.sources)
                  DropdownMenuItem(
                    value: source,
                    child: Text(
                      source.path.split(RegExp(r'[\\/]')).last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                setState(() {
                  _source = value;
                  _files = const [];
                  // 新建时切换来源必须清空已有章节：章节路径相对来源根，
                  // 混入其他来源的路径会在读取时被当缺失章节全部过滤
                  if (widget.book == null) _chapters.clear();
                  _selectedIndex = null;
                });
                // 未手动改过书名时跟随来源名，减少一次输入
                if (value != null && !_titleTouched) {
                  _titleController.text = _sourceName(value);
                }
                _loadFiles();
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            _loadingFiles
                ? context.s('books.loadingFiles')
                : _files.isEmpty
                ? context.s('books.noMarkdownFiles')
                : context.s(
                    'books.chaptersHint',
                    args: {'count': _chapters.length},
                  ),
            style: TextStyle(
              fontSize: 12.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: _chapters.isEmpty
              ? Center(child: Text(context.s('books.emptyChaptersHint')))
              : ReorderableListView.builder(
                  // 只通过默认拖拽柄拖动，列表本身保留滚动（整行拖拽会吃掉滑动）
                  buildDefaultDragHandles: true,
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: _chapters.length,
                  onReorderItem: (oldIndex, newIndex) {
                    setState(() {
                      if (newIndex > oldIndex) newIndex -= 1;
                      final chapter = _chapters.removeAt(oldIndex);
                      _chapters.insert(newIndex, chapter);
                      _selectedIndex = newIndex;
                    });
                    _persist();
                  },
                  itemBuilder: (context, i) {
                    final chapter = _chapters[i];
                    final selected = _selectedIndex == i;
                    return Container(
                      // key 只挂路径：混入下标会让拖拽排序时 key 随位置变化，
                      // Element 复用错乱导致拖动跳行
                      key: ValueKey('chapter-${chapter.path}-$i'),
                      color: selected
                          ? Theme.of(context).colorScheme.primaryContainer
                                .withAlpha(60)
                          : null,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.only(
                          left: 8 + chapter.depth * 20.0,
                        ),
                        title: Text(
                          chapter.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          chapter.isGenerated
                              ? context.s('books.aiGenerated')
                              : chapter.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => setState(() => _selectedIndex = i),
                        trailing: PopupMenuButton<String>(
                          tooltip: context.s('books.chapterActions'),
                          icon: const Icon(Icons.more_vert, size: 20),
                          onSelected: (value) {
                            switch (value) {
                              case 'up':
                                _moveChapter(i, -1);
                              case 'down':
                                _moveChapter(i, 1);
                              case 'promote':
                                _changeDepth(i, -1);
                              case 'demote':
                                _changeDepth(i, 1);
                              case 'rename':
                                unawaited(_renameChapter(i));
                              case 'remove':
                                _removeChapter(i);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'up',
                              child: Text(context.s('books.moveUp')),
                            ),
                            PopupMenuItem(
                              value: 'down',
                              child: Text(context.s('books.moveDown')),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'promote',
                              child: Text(context.s('books.promoteIndent')),
                            ),
                            PopupMenuItem(
                              value: 'demote',
                              child: Text(context.s('books.demoteIndent')),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(context.s('books.rename')),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(context.s('common.delete')),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
