import 'dart:convert';
import 'dart:io';

/// 用户创建的电子书章节：仓库根相对路径 + 手动确认的标题。
///
/// [depth] 保留扫描时的目录层级（相对扫描根的目录层数），
/// 同一子目录的章节在同一缩进层级，如 `chapter1/` 下的文件同组。
class UserChapter {
  const UserChapter({required this.path, required this.title, this.depth = 0});

  final String path;
  final String title;
  final int depth;

  Map<String, dynamic> toJson() => {'p': path, 't': title, 'd': depth};

  static UserChapter? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final p = raw['p'];
    final t = raw['t'];
    if (p is! String || p.isEmpty) return null;
    // 路径保持原样：%20 转义由 BookOutlineReader.read 对照真实文件
    // 解析（原始路径存在就用原始，解码后存在才用解码），盲目解码会把
    // 字面含 %20 的真实文件名破坏掉。仅去掉编辑器/旧数据常见的 `./`。
    var path = p.replaceAll('\\', '/');
    while (path.startsWith('./')) {
      path = path.substring(2);
    }
    if (path.isEmpty) return null;
    final d = raw['d'];
    return UserChapter(
      path: path,
      title: t is String && t.isNotEmpty ? t : path.split('/').last,
      depth: d is int && d >= 0 ? d : 0,
    );
  }
}

/// 用户创建的电子书：章节顺序由用户确定，存放在 `.meta`（不写回仓库）。
class UserBook {
  UserBook({
    required this.id,
    required this.title,
    this.rootPath = '',
    required this.chapters,
  });

  final String id;
  final String title;

  /// 书根相对来源根的目录；根目录为 `''`。
  final String rootPath;
  final List<UserChapter> chapters;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'root': rootPath,
    'chapters': [for (final c in chapters) c.toJson()],
  };

  /// 把章节列表序列化为 docsify 风格的 `_sidebar.md` 文本。
  ///
  /// 书单的唯一事实是章节列表；sidebar 文本是它的生成视图——编辑器里
  /// 添加/删除/移动章节后由保存流程重新生成，无需手动编辑文件。
  /// depth 层级用两空格缩进表示；路径相对仓库根（docsify 路由同源）。
  String toSidebarMarkdown() {
    final buffer = StringBuffer();
    for (final chapter in chapters) {
      buffer
        ..write('  ' * chapter.depth)
        ..writeln('- [${chapter.title}](${chapter.path})');
    }
    return buffer.toString();
  }

  static UserBook? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final root = raw['root'];
    final chapters = raw['chapters'];
    if (id is! String || id.isEmpty) return null;
    if (chapters is! List) return null;
    // 旧版/手改 JSON 可能有重复章节；编辑器用 path 作为 key，
    // 重复项会触发 Duplicate keys，故读取时按 path 去重（保留第一次）。
    final seen = <String>{};
    final parsed = <UserChapter>[
      for (final c in chapters)
        if (UserChapter.fromJson(c) case final chapter?
            when seen.add(chapter.path))
          chapter,
    ];
    if (parsed.isEmpty) return null;
    return UserBook(
      id: id,
      title: title is String && title.isNotEmpty ? title : id,
      rootPath: root is String ? root.replaceAll('\\', '/') : '',
      chapters: parsed,
    );
  }
}

/// 用户书单的磁盘存储：`<来源父目录>/.meta/user_books/<来源名>.json`。
///
/// 与 NoteIndexCache 同级，不污染仓库内容；本地镜像来源也共用同一份。
/// 读失败/结构不符返回空列表；写失败静默（书单可重建，不丢仓库数据）。
class UserBookStore {
  static List<UserBook> read(String sourceRoot) {
    try {
      final raw = jsonDecode(_readText(sourceRoot));
      if (raw is! Map) return const [];
      final books = raw['books'];
      if (books is! List) return const [];
      return <UserBook>[for (final book in books) ?UserBook.fromJson(book)];
    } on Object {
      return const [];
    }
  }

  /// 原子替换书单文件：先写 `.tmp` 再改名，进程被杀/断电时旧文件或
  /// 完整临时文件至少有一个可用；返回是否真正落盘，供 UI 提示失败。
  ///
  /// 同时把每本书的章节列表生成为 docsify 风格的 `_sidebar.md` 文本
  /// （`.meta/user_books/<来源名>.<书id>.sidebar.md`）：书单的唯一事实
  /// 是章节列表，sidebar 文件是保存流程自动维护的生成视图，用户可直接
  /// 复制进仓库作为 docsify 侧边栏。已删除书的 sidebar 文件一并清理。
  static bool save(String sourceRoot, List<UserBook> books) {
    try {
      final file = _file(sourceRoot);
      file.parent.createSync(recursive: true);
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'books': [for (final book in books) book.toJson()],
        }),
        flush: true,
      );
      if (file.existsSync()) file.deleteSync();
      temp.renameSync(file.path);
      _syncSidebarFiles(sourceRoot, books);
      return true;
    } on Object {
      return false;
    }
  }

  /// 把书单里每本书的 sidebar 生成文件写到 `.meta/user_books/` 下，
  /// 并清理已删除书的残留文件。失败静默：sidebar 是生成视图，可重建。
  static void _syncSidebarFiles(String sourceRoot, List<UserBook> books) {
    final dir = _file(sourceRoot).parent;
    for (final book in books) {
      File(_sidebarPath(sourceRoot, book.id)).writeAsStringSync(
        book.toSidebarMarkdown(),
        flush: true,
      );
    }
    for (final entity in dir.listSync()) {
      final name = entity.path.split(Platform.pathSeparator).last;
      if (!name.endsWith('.sidebar.md') || entity is! File) continue;
      final id = name.substring(
        0,
        name.length - '.sidebar.md'.length,
      );
      if (books.any((book) => book.id == id)) continue;
      try {
        entity.deleteSync();
      } on Object {
        // 清理失败不影响书单本身
      }
    }
  }

  /// 某本书的 sidebar 生成文件路径（`.meta/user_books/<书id>.sidebar.md`）。
  static File sidebarFileFor(String sourceRoot, String bookId) =>
      File(_sidebarPath(sourceRoot, bookId));

  static String _sidebarPath(String sourceRoot, String bookId) {
    final dir = _file(sourceRoot).parent.path;
    return '$dir${Platform.pathSeparator}$bookId.sidebar.md';
  }

  static String _readText(String sourceRoot) {
    final file = _file(sourceRoot);
    for (final candidate in [file, File('${file.path}.tmp')]) {
      try {
        if (candidate.existsSync()) return candidate.readAsStringSync();
      } on Object {
        // 继续尝试下一个候选
      }
    }
    throw FileSystemException('书单文件不存在');
  }

  static File _file(String sourceRoot) {
    final normalized = sourceRoot.replaceAll(RegExp(r'[\\/]+$'), '');
    final parts = normalized.split(RegExp(r'[\\/]'));
    final name = parts.isEmpty ? '' : parts.last;
    final parent = Directory(normalized).parent.path;
    return File(
      '$parent${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}user_books'
      '${Platform.pathSeparator}$name.json',
    );
  }
}

/// 书根的 `README.md` / `readme.md` / `index.md` 是仓库介绍（GitHub
/// 语义），生成书单初稿时始终排到第一；用户之后仍可在编辑器里调整。
/// 只作用于书根一级（子目录里的 README 是章节入口，不置顶）。
void promoteHomeChapterFirst(List<UserChapter> chapters) {
  final index = chapters.indexWhere((chapter) {
    final path = chapter.path.replaceAll('\\', '/');
    if (path.contains('/')) return false;
    final name = path.split('/').last.toLowerCase();
    return name == 'readme.md' || name == 'index.md';
  });
  if (index <= 0) return;
  chapters.insert(0, chapters.removeAt(index));
}
