import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

typedef _LockPackage = ({
  String name,
  String version,
  String dependency,
  String source,
});

/// Parses package entries from a pubspec.lock file.
List<_LockPackage> _lockPackages(String content) {
  final result = <_LockPackage>[];
  final blocks = RegExp(
    r'^  ([a-z0-9_]+):\n((?:    .*\n)+)',
    multiLine: true,
  ).allMatches(content);
  for (final block in blocks) {
    final body = block.group(2)!;
    final version = RegExp(r'    version: "([^"]+)"').firstMatch(body);
    final dependency = RegExp(r'    dependency: "?([^"\n]+)"?')
        .firstMatch(body);
    final source = RegExp(r'    source: ([a-z_]+)').firstMatch(body);
    if (version == null || dependency == null || source == null) continue;
    result.add((
      name: block.group(1)!,
      version: version.group(1)!,
      dependency: dependency.group(1)!,
      source: source.group(1)!,
    ));
  }
  return result;
}

/// Parses package/version rows from a markdown table section.
Map<String, String> _noticeVersions(String section) {
  final result = <String, String>{};
  final rows = RegExp(
    r'^\| \[`([^`]+)`\]\(https://pub\.dev/packages/[^)]+\) \| ([^|]+) \|',
    multiLine: true,
  ).allMatches(section);
  for (final row in rows) {
    result[row.group(1)!] = row.group(2)!.trim();
  }
  return result;
}

void main() {
  test('third-party notices match direct runtime dependencies in lock', () {
    final packages = _lockPackages(File('pubspec.lock').readAsStringSync());
    final direct = <String, String>{
      for (final package in packages)
        if (package.source == 'hosted' && package.dependency == 'direct main')
          package.name: package.version,
    };
    expect(direct, isNotEmpty);

    final notices = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
    final directSection = notices
        .split('## 1. Direct runtime dependencies')
        .last
        .split('## 2.')[0];
    expect(
      _noticeVersions(directSection),
      direct,
      reason:
          'Update THIRD_PARTY_NOTICES.md section 1 after pubspec.lock changes.',
    );

    final inventory = notices
        .split('## 3. Complete dependency inventory')
        .last
        .split('### License distribution')
        .first;
    final inventoryVersions = _noticeVersions(inventory);
    for (final entry in direct.entries) {
      expect(
        inventoryVersions[entry.key],
        entry.value,
        reason:
            'Keep ${entry.key} in sync between THIRD_PARTY_NOTICES.md sections '
            '1 and 3.',
      );
    }
    final declaredCount = RegExp(r'covers all (\d+) hosted packages')
        .firstMatch(inventory)
        ?.group(1);
    expect(declaredCount, isNotNull);
    expect(
      inventoryVersions.length,
      int.parse(declaredCount!),
      reason:
          'Keep the THIRD_PARTY_NOTICES.md inventory count and table in sync.',
    );
  });

  test('every bundled license file is registered and documented', () {
    final files = Directory('LICENSES')
        .listSync()
        .whereType<File>()
        .map((file) => p.basename(file.path))
        .toSet();
    expect(files, isNotEmpty);

    final main = File('lib/main.dart').readAsStringSync();
    final registered = RegExp(r'LICENSES/([A-Za-z0-9._-]+)')
        .allMatches(main)
        .map((match) => match.group(1)!)
        .toSet();
    expect(
      registered,
      files,
      reason: 'Register every LICENSES/ file in lib/main.dart LicenseRegistry.',
    );

    final notices = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
    for (final name in files) {
      expect(
        notices,
        contains(name),
        reason: 'Document LICENSES/$name in THIRD_PARTY_NOTICES.md.',
      );
    }
  });
}
