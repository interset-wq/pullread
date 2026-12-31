import 'package:material_ui/material_ui.dart';

import '../../i18n/app_strings.dart';
import '../../notes/note_scanner.dart';

export '../../reader/chapter_paging.dart';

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
    return _ReaderPrevNextRow(
      previousLabel: prev == null ? null : _label(index - 1),
      nextLabel: next == null ? null : _label(index + 1),
      emptyPreviousLabel: strings('reader.firstNote'),
      emptyNextLabel: strings('reader.lastNote'),
      onPrevious: prev == null ? null : () => onOpen(prev),
      onNext: next == null ? null : () => onOpen(next),
    );
  }
}

/// 文内「上一章 / 下一章」导航条：把当前文章的 `##` 标题当作章节。
class ReaderChapterNav extends StatelessWidget {
  const ReaderChapterNav({
    required this.titles,
    required this.previousIndex,
    required this.nextIndex,
    required this.onSelect,
    super.key,
  });

  final List<String> titles;
  final int? previousIndex;
  final int? nextIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final previous = previousIndex;
    final next = nextIndex;
    return _ReaderPrevNextRow(
      previousLabel: previous == null ? null : titles[previous],
      nextLabel: next == null ? null : titles[next],
      emptyPreviousLabel: strings('reader.firstChapter'),
      emptyNextLabel: strings('reader.lastChapter'),
      onPrevious: previous == null ? null : () => onSelect(previous),
      onNext: next == null ? null : () => onSelect(next),
    );
  }
}

class _ReaderPrevNextRow extends StatelessWidget {
  const _ReaderPrevNextRow({
    required this.previousLabel,
    required this.nextLabel,
    required this.emptyPreviousLabel,
    required this.emptyNextLabel,
    required this.onPrevious,
    required this.onNext,
  });

  final String? previousLabel;
  final String? nextLabel;
  final String emptyPreviousLabel;
  final String emptyNextLabel;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left),
            label: Text(
              previousLabel ?? emptyPreviousLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
            label: Text(
              nextLabel ?? emptyNextLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
