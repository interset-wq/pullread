import 'dart:io';

import 'package:path/path.dart' as p;

/// Hard line limit for every Dart source file in the repository.
const int kMaxDartLines = 1500;

/// Existing files that are still above [kMaxDartLines].
///
/// This is a one-way ratchet: entries may only shrink and must be removed as
/// soon as the file is at or below the limit.
const Map<String, int> kOversizedAllowlist = <String, int>{};

/// Tracked files below the hard limit that must not grow until split further.
///
/// Keep these ceilings in sync with the `PLAN.md` file-size ratchet table:
/// growth fails CI and a reduction must lower the ceiling in the same change.
const Map<String, int> kRatchetCeilings = <String, int>{
  'lib/src/ui/reader/web_reader_page.dart': 850,
  'lib/src/ui/reader/local_reader_server.dart': 765,
  'lib/src/ui/markdown_editor.dart': 668,
  'lib/src/local/local_folder_service.dart': 839,
  'lib/src/ui/repo_page.dart': 743,
  'lib/src/ui/home_feed.dart': 286,
};

const List<String> kDartSourceRoots = [
  'lib',
  'test',
  'integration_test',
  'test_driver',
  'tool',
];

/// Counts logical lines the same way editors do: a trailing newline does not
/// create an extra empty line.
int countDartLines(String content) {
  if (content.isEmpty) return 0;
  final withoutTrailingNewline = content.endsWith('\n')
      ? content.substring(0, content.length - 1)
      : content;
  return '\n'.allMatches(withoutTrailingNewline).length + 1;
}

/// Returns human-readable policy violations for [lineCounts].
List<String> checkDartFileSizes(
  Map<String, int> lineCounts, {
  Map<String, int> allowlist = kOversizedAllowlist,
  Map<String, int> ratchet = kRatchetCeilings,
}) {
  final issues = <String>[];
  final paths = lineCounts.keys.toList()..sort();
  for (final path in paths) {
    final count = lineCounts[path]!;
    final ceiling = allowlist[path];
    if (count > kMaxDartLines) {
      if (ceiling == null) {
        issues.add(
          '$path has $count lines (limit $kMaxDartLines); split the file.',
        );
      } else if (count > ceiling) {
        issues.add(
          '$path grew to $count lines (allowed $ceiling); '
          'oversized files may only shrink.',
        );
      } else if (count < ceiling) {
        issues.add(
          '$path shrank to $count lines (allowlist still $ceiling); '
          'lower its ratchet ceiling.',
        );
      }
    } else if (ceiling != null) {
      issues.add(
        '$path is now $count lines (<= $kMaxDartLines); '
        'remove its allowlist entry.',
      );
    }
  }
  for (final path in allowlist.keys) {
    if (!lineCounts.containsKey(path)) {
      issues.add('$path is in the allowlist but was not found; remove it.');
    }
  }
  final ratchetPaths = ratchet.keys.toList()..sort();
  for (final path in ratchetPaths) {
    final ceiling = ratchet[path]!;
    final count = lineCounts[path];
    if (count == null) {
      issues.add('$path is in the ratchet but was not found; remove it.');
    } else if (count > ceiling) {
      issues.add(
        '$path grew to $count lines (ratchet $ceiling); '
        'split the file instead of growing it.',
      );
    } else if (count < ceiling) {
      issues.add(
        '$path shrank to $count lines (ratchet still $ceiling); '
        'lower its ratchet ceiling.',
      );
    }
  }
  return issues;
}

void main() {
  final root = Directory.current.path;
  final lineCounts = <String, int>{};
  for (final sourceRoot in kDartSourceRoots) {
    final dir = Directory(p.join(root, sourceRoot));
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || p.extension(entity.path) != '.dart') continue;
      final relative = p
          .relative(entity.path, from: root)
          .replaceAll(Platform.pathSeparator, '/');
      lineCounts[relative] = countDartLines(entity.readAsStringSync());
    }
  }

  final issues = checkDartFileSizes(lineCounts);
  if (issues.isEmpty) {
    stdout.writeln(
      'OK: ${lineCounts.length} Dart files checked; '
      'limit is $kMaxDartLines lines; '
      'ratchet tracks ${kRatchetCeilings.length} files.',
    );
    return;
  }
  stderr.writeln(
    'Dart file size guard failed (${issues.length} issue'
    '${issues.length == 1 ? '' : 's'}):',
  );
  for (final issue in issues) {
    stderr.writeln('  - $issue');
  }
  exitCode = 1;
}
