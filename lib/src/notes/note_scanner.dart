import 'dart:io';

export '../utils/natural_sort.dart';

/// 扫描本地仓库中的笔记（Markdown/Notebook）、代码、图片与其他文本文件。
class NoteScanner {
  /// 自定义隐藏规则：按文件/目录名
  /// 精确匹配，跨仓库生效；由调用方从设置传入。
  NoteScanner({this.useDefaults = true, this.customRules = const []});

  /// 是否启用默认隐藏规则（点开头的文件/目录名）。
  /// `.git` 恒被跳过——关掉默认规则也不进 git 内部目录。
  final bool useDefaults;
  final List<String> customRules;
  static const mdExtensions = {'.md', '.markdown', '.mdx', '.ipynb'};

  /// 支持语法高亮查看的代码/文本扩展名。
  static const codeExtensions = {
    '.dart',
    '.py',
    '.js',
    '.mjs',
    '.ts',
    '.tsx',
    '.jsx',
    '.java',
    '.kt',
    '.kts',
    '.go',
    '.rs',
    '.c',
    '.h',
    '.cpp',
    '.cc',
    '.hpp',
    '.cs',
    '.rb',
    '.php',
    '.swift',
    '.m',
    '.sh',
    '.bash',
    '.zsh',
    '.json',
    '.yaml',
    '.yml',
    '.toml',
    '.xml',
    '.html',
    '.htm',
    '.css',
    '.scss',
    '.sql',
    '.r',
    '.lua',
    '.pl',
    '.txt',
    '.gradle',
    '.properties',
    '.cfg',
    '.ini',
    '.cmake',
    '.csv',
    '.tsv',
    '.log',
    '.env',
    '.diff',
    '.patch',
  };

  /// 独立 HTML/SVG 实时预览（源码/预览切换）扩展名。
  static const standalonePreviewExtensions = {'.html', '.htm', '.svg'};

  /// 可直接预览的图片扩展名。
  static const imageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.svg',
  };

  /// 二进制/文档/媒体资产：文件树中保留展示，打开时走平台预览或
  /// 十六进制回退，不做文本解码。
  static const binaryExtensions = {
    // PDF, Office and ebooks
    '.pdf',
    '.doc',
    '.docx',
    '.odt',
    '.rtf',
    '.xls',
    '.xlsx',
    '.ods',
    '.ppt',
    '.pptx',
    '.odp',
    '.epub',
    '.mobi',
    '.azw3',
    // Archives and packages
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
    // Executables and compiled artifacts
    '.exe',
    '.dll',
    '.so',
    '.dylib',
    '.bin',
    '.o',
    '.obj',
    '.a',
    '.lib',
    '.pdb',
    '.class',
    '.dex',
    '.wasm',
    '.pyc',
    '.pyo',
    '.swf',
    // Fonts and design files
    '.ttf',
    '.otf',
    '.woff',
    '.woff2',
    '.eot',
    '.ico',
    '.icns',
    '.psd',
    '.ai',
    '.sketch',
    '.fig',
    '.xd',
    '.eps',
    '.ps',
    // Databases and alternate image formats
    '.sqlite',
    '.sqlite3',
    '.db',
    '.tif',
    '.tiff',
    '.heic',
    '.heif',
    '.raw',
    // Audio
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
    // Video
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

  /// 未知类型的文本兜底大小上限：小文件按纯文本展示。
  static const unknownTextMaxBytes = 1 << 20; // 1 MB

  /// 名称是否被隐藏：自定义规则（精确名匹配，文件与目录都生效）优先；
  /// 默认规则 = 点开头的文件/目录名（.git 恒忽略）。
  bool isIgnored(String name) {
    if (name == '.git') return true;
    if (customRules.contains(name)) return true;
    if (!useDefaults) return false;
    return name.startsWith('.');
  }

  /// 递归列出仓库下所有可查看文件（相对仓库根的路径），
  /// 按最后修改时间倒序。
  List<NoteFile> scan(String repoRoot) {
    final root = Directory(repoRoot);
    if (!root.existsSync()) return [];
    final notes = <NoteFile>[];
    _walk(root, root, notes);
    notes.sort((a, b) => b.modified.compareTo(a.modified));
    return notes;
  }

  void _walk(Directory dir, Directory root, List<NoteFile> out) {
    for (final entity in dir.listSync(followLinks: false)) {
      final name = entity.path.split(Platform.pathSeparator).last;
      if (isIgnored(name)) continue;
      if (entity is Directory) {
        _walk(entity, root, out);
      } else if (entity is File) {
        // 所有常规文件都收录：PDF、Office、音视频、归档和其他二进制
        // 不再在文件树里消失；打开时按扩展名/大小选择平台预览或十六进制。
        final stat = entity.statSync();
        out.add(
          NoteFile(
            relativePath: entity.path
                .substring(root.path.length + 1)
                .replaceAll('\\', '/'),
            absolutePath: entity.path,
            modified: stat.modified,
            sizeBytes: stat.size,
          ),
        );
      }
    }
  }
}

/// 一篇本地笔记文件。
class NoteFile {
  const NoteFile({
    required this.relativePath,
    required this.absolutePath,
    required this.modified,
    required this.sizeBytes,
  });

  final String relativePath;
  final String absolutePath;
  final DateTime modified;
  final int sizeBytes;

  /// 文件名（不含扩展名），作为无 front-matter 时的标题。
  String get fileName {
    final base = relativePath.split('/').last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  String get extension {
    final base = relativePath.split('/').last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(dot).toLowerCase() : '';
  }

  bool get isMarkdown => NoteScanner.mdExtensions.contains(extension);

  bool get isImage => NoteScanner.imageExtensions.contains(extension);

  bool get isStandalonePreview =>
      NoteScanner.standalonePreviewExtensions.contains(extension);

  /// 已知二进制/文档/媒体格式。
  bool get isBinary => NoteScanner.binaryExtensions.contains(extension);

  bool get _isTextOrPreview =>
      NoteScanner.mdExtensions.contains(extension) ||
      NoteScanner.codeExtensions.contains(extension) ||
      isStandalonePreview;

  /// 二进制资产，或超过文本兜底上限的未知格式：打开为平台预览/十六进制页。
  bool get isBinaryArtifact =>
      isBinary ||
      (!isImage &&
          !_isTextOrPreview &&
          sizeBytes > NoteScanner.unknownTextMaxBytes);
}

/// 从 Markdown 文本头部解析 front-matter（`---` 包裹的 YAML 子集）。
///
/// 标量字段（`title` / `date` / `author` / `description` / `cover` 等）存进
/// [fields]；`tags` / `tag` 支持行内 `[a, b]`、逗号列表与 YAML 块状列表：
///
/// ```yaml
/// tags:
///   - flutter
///   - 笔记
/// ```
class FrontMatter {
  const FrontMatter({
    this.tags = const [],
    this.fields = const {},
    required this.body,
  });

  /// 显式标签（`tags` / `tag` 字段）。
  final List<String> tags;

  /// 所有顶层标量字段，键为小写；值已去掉首尾空白与成对引号。
  final Map<String, String> fields;

  /// front-matter 之后的正文（行尾统一为 `\n`）。
  final String body;

  String? _field(String key) {
    final value = fields[key];
    return value == null || value.isEmpty ? null : value;
  }

  String? get title => _field('title');
  String? get date => _field('date');
  String? get author => _field('author');
  String? get description => _field('description');
  String? get cover => _field('cover');

  /// 阅读页展示用元数据；没有值的字段不出现。
  Map<String, Object?> toMetadataJson() {
    final out = <String, Object?>{};
    if (tags.isNotEmpty) out['tags'] = List<String>.unmodifiable(tags);
    for (final key in const ['date', 'author', 'description', 'cover']) {
      final value = _field(key);
      if (value != null) out[key] = value;
    }
    return out;
  }

  static FrontMatter parse(String source) {
    var text = source;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    // 统一换行后按行解析：CRLF 文件也能正确找到闭合分隔线，且文件以
    // 闭合 `---` 结尾（没有末尾换行）时正文应为空串而不是整段源码。
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = text.split('\n');
    if (lines.isEmpty || lines.first.trim() != '---') {
      return FrontMatter(body: text);
    }
    var close = -1;
    for (var i = 1; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed == '---' || trimmed == '...') {
        close = i;
        break;
      }
    }
    if (close == -1) return FrontMatter(body: text);

    final fields = <String, String>{};
    final tags = <String>[];
    String? listKey;
    for (var i = 1; i < close; i++) {
      final rawLine = lines[i];
      final stripped = rawLine.trim();
      if (stripped.isEmpty || stripped.startsWith('#')) continue;
      // 块状列表项：`  - value` 归属于上一个值为空的键。
      final listMatch = RegExp(r'^\s*-\s*(.*)$').firstMatch(rawLine);
      if (listMatch != null && listKey != null) {
        final item = _unquote(listMatch.group(1) ?? '');
        if (item.isNotEmpty && (listKey == 'tags' || listKey == 'tag')) {
          tags.add(item);
        }
        continue;
      }
      // 缩进续行：块标量（`description: >`）或折行的长描述拼接到上一字段。
      if (rawLine.startsWith(' ') || rawLine.startsWith('\t')) {
        if (listKey == null || listKey == 'tags' || listKey == 'tag') {
          continue;
        }
        final prev = fields[listKey];
        fields[listKey] = prev == null || prev.isEmpty
            ? stripped
            : '$prev $stripped';
        continue;
      }
      final idx = rawLine.indexOf(':');
      if (idx <= 0) continue;
      final key = rawLine.substring(0, idx).trim().toLowerCase();
      var rawValue = rawLine.substring(idx + 1).trim();
      listKey = null;
      // YAML 块标量标记：后续缩进行作为该字段的内容。
      if (rawValue == '>' ||
          rawValue == '|' ||
          rawValue == '>-' ||
          rawValue == '|-') {
        listKey = key;
        rawValue = '';
      }
      if (rawValue.isEmpty) {
        listKey = key;
        continue;
      }
      if (key == 'tags' || key == 'tag') {
        tags.addAll(_parseInlineTags(rawValue));
      } else {
        final value = _unquote(rawValue);
        if (value.isNotEmpty) fields[key] = value;
      }
    }
    return FrontMatter(
      tags: List<String>.unmodifiable(tags),
      fields: Map<String, String>.unmodifiable(fields),
      body: lines.sublist(close + 1).join('\n'),
    );
  }

  static List<String> _parseInlineTags(String raw) {
    var value = raw.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    final out = <String>[];
    final buffer = StringBuffer();
    String? quote;
    void flush() {
      final item = _unquote(buffer.toString());
      if (item.isNotEmpty) out.add(item);
      buffer.clear();
    }

    for (var i = 0; i < value.length; i++) {
      final ch = value[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          buffer.write(ch);
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == ',' || ch == '，') {
        flush();
      } else {
        buffer.write(ch);
      }
    }
    flush();
    return out;
  }

  static String _unquote(String raw) {
    var value = raw.trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        value = value.substring(1, value.length - 1).trim();
      }
    }
    return value;
  }
}
