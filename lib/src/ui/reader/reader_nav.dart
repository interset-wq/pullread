import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../notes/note_scanner.dart';

/// 同目录的「上一篇 / 下一篇」导航条：原生阅读页与 Web 阅读页共用。
///
/// 顺序由 [siblingsInDirectory] 给出，两套引擎因此始终翻到同一篇文章；
/// 首尾两端按钮置灰并给出说明，而不是隐藏（位置保持稳定）。
class ReaderPrevNextNav extends StatelessWidget {
  const ReaderPrevNextNav({
    required this.siblings,
    required this.index,
    required this.onOpen,
    this.labels,
    super.key,
  });

  final List<NoteFile> siblings;

  /// 电子书章节标题；普通笔记为空，退回文件名。
  final List<String>? labels;

  final int index;
  final ValueChanged<NoteFile> onOpen;

  String _label(int i) {
    final custom = labels;
    if (custom != null && i >= 0 && i < custom.length) return custom[i];
    return siblings[i].fileName;
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final prev = index > 0 ? siblings[index - 1] : null;
    final next = index < siblings.length - 1 ? siblings[index + 1] : null;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: prev == null ? null : () => onOpen(prev),
            icon: const Icon(Icons.chevron_left),
            label: Text(
              prev == null ? strings('reader.firstNote') : _label(index - 1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: next == null ? null : () => onOpen(next),
            icon: const Icon(Icons.chevron_right),
            label: Text(
              next == null ? strings('reader.lastNote') : _label(index + 1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
