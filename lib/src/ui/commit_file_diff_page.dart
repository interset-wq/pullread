import 'package:material_ui/material_ui.dart';

import '../git/commit_history.dart';
import '../i18n/app_strings.dart';
import '../review/diff_parser.dart';
import 'code_font.dart';
import 'commit_history_widgets.dart';
import 'diff_lines_view.dart';

/// Full-screen diff for one changed file in a commit.
class CommitFileDiffPage extends StatelessWidget {
  const CommitFileDiffPage({
    required this.file,
    this.commitShortSha,
    super.key,
  });

  final CommitFileChange file;
  final String? commitShortSha;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final name = file.path.split('/').last;
    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            children: [
              _header(theme, strings),
              const Divider(height: 1),
              Expanded(child: _body(theme, strings)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(ThemeData theme, AppStrings strings) {
    final meta = <Widget>[
      CommitStatusBadge(status: file.status, size: 28),
      if (file.additions > 0 || file.deletions > 0)
        CommitStats(
          additions: file.additions,
          deletions: file.deletions,
          compact: true,
        ),
      if (file.binary)
        Text(
          strings('updates.binaryFile'),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      if (commitShortSha != null && commitShortSha!.isNotEmpty)
        Text(
          commitShortSha!,
          style: theme.textTheme.labelSmall?.copyWith(
            fontFamily: currentCodeFontStyle().fontFamily,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            file.path,
            style: theme.textTheme.titleSmall?.copyWith(
              fontFamily: currentCodeFontStyle().fontFamily,
            ),
          ),
          if (file.oldPath != null) ...[
            const SizedBox(height: 2),
            Text(
              strings('history.renamedFrom', args: {'path': file.oldPath}),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: meta,
          ),
        ],
      ),
    );
  }

  Widget _body(ThemeData theme, AppStrings strings) {
    if (file.binary) {
      return _centeredNotice(theme, strings('history.binaryFile'));
    }
    if (!file.hasDiff) {
      return _centeredNotice(theme, strings('history.noDiff'));
    }
    final parsed = ParsedDiff.parse(file.diff);
    return Column(
      children: [
        if (file.diffTruncated)
          Container(
            width: double.infinity,
            color: theme.colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              strings('history.diffTruncated'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        Expanded(
          child: SelectionArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: DiffLinesView(parsed: parsed),
            ),
          ),
        ),
      ],
    );
  }

  Widget _centeredNotice(ThemeData theme, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}
