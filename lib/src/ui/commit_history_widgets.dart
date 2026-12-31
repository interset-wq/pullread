import 'package:material_ui/material_ui.dart';

import '../git/commit_history.dart';
import '../i18n/app_strings.dart';

/// Relative time label for commit rows (reuses generic time strings).
String commitRelativeTime(DateTime time, AppStrings strings) {
  final diff = DateTime.now().difference(time);
  if (diff.isNegative) return commitAbsoluteDate(time);
  if (diff.inMinutes < 1) return strings('time.justNow');
  if (diff.inHours < 1) {
    return strings('time.minutesAgo', args: {'count': diff.inMinutes});
  }
  if (diff.inDays < 1) {
    return strings('time.hoursAgo', args: {'count': diff.inHours});
  }
  if (diff.inDays < 30) {
    return strings('time.daysAgo', args: {'count': diff.inDays});
  }
  return commitAbsoluteDate(time);
}

String commitAbsoluteDate(DateTime time) =>
    '${time.year}-${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';

String commitAbsoluteDateTime(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '${commitAbsoluteDate(time)} $hour:$minute';
}

/// Offline monogram avatar with a stable color derived from the email/name.
class CommitAvatar extends StatelessWidget {
  const CommitAvatar({
    required this.name,
    this.email = '',
    this.radius = 20,
    super.key,
  });

  final String name;
  final String email;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = <Color>[
      theme.colorScheme.primary,
      theme.colorScheme.secondary,
      theme.colorScheme.tertiary,
      const Color(0xFF2E7D32),
      const Color(0xFF6D4C41),
      const Color(0xFF00796B),
    ];
    final key = (email.trim().isNotEmpty ? email : name).trim().toLowerCase();
    var hash = 0;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final color = palette[hash % palette.length];
    final trimmed = name.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : String.fromCharCodes(trimmed.runes.take(1)).toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withAlpha(32),
      foregroundColor: color,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.85,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

String commitStatusLabelKey(CommitFileStatus status) => switch (status) {
  CommitFileStatus.added => 'history.statusAdded',
  CommitFileStatus.modified => 'history.statusModified',
  CommitFileStatus.deleted => 'history.statusDeleted',
  CommitFileStatus.renamed => 'history.statusRenamed',
  CommitFileStatus.copied => 'history.statusCopied',
  CommitFileStatus.typeChanged => 'history.statusTypeChanged',
  CommitFileStatus.other => 'history.statusOther',
};

String _statusLetter(CommitFileStatus status) => switch (status) {
  CommitFileStatus.added => 'A',
  CommitFileStatus.modified => 'M',
  CommitFileStatus.deleted => 'D',
  CommitFileStatus.renamed => 'R',
  CommitFileStatus.copied => 'C',
  CommitFileStatus.typeChanged => 'T',
  CommitFileStatus.other => '?',
};

Color commitStatusColor(CommitFileStatus status, ThemeData theme) =>
    switch (status) {
      CommitFileStatus.added => commitAddedColor(theme),
      CommitFileStatus.deleted => theme.colorScheme.error,
      CommitFileStatus.modified => theme.colorScheme.primary,
      CommitFileStatus.renamed ||
      CommitFileStatus.copied => theme.colorScheme.secondary,
      CommitFileStatus.typeChanged => theme.colorScheme.tertiary,
      CommitFileStatus.other => theme.colorScheme.onSurfaceVariant,
    };

Color commitAddedColor(ThemeData theme) => theme.brightness == Brightness.dark
    ? const Color(0xFF66BB6A)
    : const Color(0xFF2E7D32);

Color commitDeletedColor(ThemeData theme) => theme.colorScheme.error;

class CommitStatusBadge extends StatelessWidget {
  const CommitStatusBadge({required this.status, this.size = 26, super.key});

  final CommitFileStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = commitStatusColor(status, theme);
    return Tooltip(
      message: context.s(commitStatusLabelKey(status)),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withAlpha(28),
          borderRadius: BorderRadius.circular(size * 0.28),
          border: Border.all(color: color.withAlpha(90)),
        ),
        child: Text(
          _statusLetter(status),
          style: theme.textTheme.labelMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }
}

class CommitStats extends StatelessWidget {
  const CommitStats({
    required this.additions,
    required this.deletions,
    this.compact = false,
    super.key,
  });

  final int additions;
  final int deletions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
            ?.copyWith(fontWeight: FontWeight.w600);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (additions > 0)
          Text(
            '+$additions',
            style: style?.copyWith(color: commitAddedColor(theme)),
          ),
        if (additions > 0 && deletions > 0) const SizedBox(width: 6),
        if (deletions > 0)
          Text(
            '-$deletions',
            style: style?.copyWith(color: commitDeletedColor(theme)),
          ),
      ],
    );
  }
}
