part of 'repo_page.dart';

/// 目录树条目：目录行（可折叠）、文件行或空目录占位。
class _TreeEntry {
  const _TreeEntry._({
    required this.depth,
    this.dirRel,
    this.name,
    this.note,
    this.isEmptyPlaceholder = false,
  });

  /// 目录行：[dirRel] 为相对仓库根的路径，点击切换展开/折叠。
  factory _TreeEntry.dir(String dirRel, String name, int depth) =>
      _TreeEntry._(dirRel: dirRel, name: name, depth: depth);

  /// 文件行：直接打开 [note]。
  factory _TreeEntry.file(NoteFile note, int depth) =>
      _TreeEntry._(note: note, depth: depth);

  /// 空目录占位（展开后无可见内容时避免"点了没反应"）。
  factory _TreeEntry.placeholder(int depth) =>
      const _TreeEntry._(depth: 0, isEmptyPlaceholder: true);

  final int depth;
  final String? dirRel;
  final String? name;
  final NoteFile? note;
  final bool isEmptyPlaceholder;

  bool get isDir => dirRel != null;
}

/// 断链清单：按来源文件分组展示，可一键复制。
class _BrokenLinksSheet extends StatelessWidget {
  const _BrokenLinksSheet({required this.broken});

  final List<BrokenLink> broken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.of(context).size.height * 0.6;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    broken.isEmpty ? '没有发现断链' : '断链 ${broken.length} 处',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (broken.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      final text = broken
                          .map(
                            (b) =>
                                '${b.sourceRelativePath} -> ${b.displayTarget}',
                          )
                          .join('\n');
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制断链清单')),
                        );
                      }
                    },
                    child: const Text('复制清单'),
                  ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: broken.isEmpty
                ? Center(
                    child: Text(
                      '所有相对链接、图片与页内锚点都能在仓库里找到',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: broken.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final item = broken[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          item.isImage
                              ? Icons.broken_image_outlined
                              : Icons.link_off,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                        title: Text(
                          item.displayTarget,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.sourceRelativePath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 新建/重命名笔记的名称输入对话框：校验通过后返回规范化文件名。
class _NoteNameDialog extends StatefulWidget {
  const _NoteNameDialog({
    required this.title,
    required this.confirmLabel,
    this.initialName = '',
  });

  final String title;
  final String confirmLabel;
  final String initialName;

  @override
  State<_NoteNameDialog> createState() => _NoteNameDialogState();
}

class _NoteNameDialogState extends State<_NoteNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text;
    final name = LocalFolderService.normalizeNoteFileName(raw);
    if (name == null) {
      setState(() => _error = '请输入有效的文件名（不能包含 / \\ : * ? " < > |）');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '文件名',
          hintText: '例如：读书笔记',
          suffixText: '.md',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
