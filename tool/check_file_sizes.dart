import 'dart:io';

import 'package:path/path.dart' as p;

/// Hard line limit for every Dart source file in the repository.
const int kMaxDartLines = 1500;

/// Existing files that are still above [kMaxDartLines].
///
/// This is a one-way ratchet: entries may only shrink and must be removed as
/// soon as the file is at or below the limit. `reader_pane.dart` is scheduled
/// for deletion together with the native renderer.
const Map<String, int> kOversizedAllowlist = {
  'lib/src/ui/reader/reader_pane.dart': 2625,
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
      'limit is $kMaxDartLines lines.',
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
