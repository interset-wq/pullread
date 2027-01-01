import 'dart:io';

import 'package:path/path.dart' as p;

/// Exact published npm version of markdown-reader-kit vendored into the app.
const String kReaderKitVersion = '1.0.0';
const String kReaderKitPackage = 'markdown-reader-kit';

/// Files under assets/reader/vendor/ that are replaced by the synced package.
const List<String> kObsoleteVendorFiles = <String>[
  'github-dark.min.css',
  'github.min.css',
  'highlight.min.js',
  'hljs-languages.min.js',
  'katex-auto-render.min.js',
  'katex.min.css',
  'katex.min.js',
  'markdown-it-anchor.umd.js',
  'markdown-it-footnote.min.js',
  'markdown-it.min.js',
  'markdown-it-task-lists.min.js',
  'purify.min.js',
];

/// LICENSES/ files copied from the published package tarball.
const Map<String, String> kLicenseFiles = <String, String>{
  'argparse.LICENSE': 'argparse-PSF-2.0.txt',
  'dompurify.LICENSE': 'dompurify-Apache-2.0.txt',
  'dompurify.LICENSE-MPL': 'dompurify-MPL-2.0.txt',
  'entities.LICENSE': 'entities-BSD-2-Clause.txt',
  'highlight.js.LICENSE': 'highlight.js-BSD-3-Clause.txt',
  'katex.LICENSE': 'katex-MIT.txt',
  'linkify-it.LICENSE': 'linkify-it-MIT.txt',
  'markdown-it-footnote.LICENSE': 'markdown-it-footnote-MIT.txt',
  'markdown-it.LICENSE': 'markdown-it-MIT.txt',
  'mdurl.LICENSE': 'mdurl-MIT.txt',
  'mermaid.LICENSE': 'mermaid-MIT.txt',
  'mermaid.THIRD_PARTY_NOTICES': 'mermaid-THIRD_PARTY_NOTICES.txt',
  'punycode.js.LICENSE-MIT.txt': 'punycode.js-MIT.txt',
  'uc.micro.LICENSE.txt': 'uc.micro-MIT.txt',
};

const List<String> kObsoleteLicenseFiles = <String>[
  'markdown-it-anchor-Unlicense.txt',
  'markdown-it-task-lists-ISC.txt',
];

bool _isCheck = false;
String _root = '';

void main(List<String> args) {
  _isCheck = args.contains('--check');
  _root = _projectRoot();
  final temp = Directory(p.join(_root, 'temp', 'reader-vendor-sync'));
  if (temp.existsSync()) temp.deleteSync(recursive: true);
  temp.createSync(recursive: true);
  try {
    final tarball = _packPackage(temp);
    _extractTarball(tarball, temp);
    final packageDir = p.join(temp.path, 'package');
    final expected = _readExpectedFiles(packageDir);
    final issues = _isCheck
        ? _verifyExpected(expected)
        : _applyExpected(expected);
    if (issues.isNotEmpty) {
      stderr.writeln(
        'markdown-reader-kit vendor sync failed (${issues.length} issue'
        '${issues.length == 1 ? '' : 's'}):',
      );
      for (final issue in issues) {
        stderr.writeln('  - $issue');
      }
      exitCode = 1;
      return;
    }
    stdout.writeln(
      _isCheck
          ? 'OK: markdown-reader-kit $_appVersion vendor files match.'
          : 'Synced markdown-reader-kit $_appVersion into assets/reader/vendor and LICENSES.',
    );
  } finally {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  }
}

String get _appVersion => kReaderKitVersion;

String _projectRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'pubspec.yaml not found above ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

String _packPackage(Directory temp) {
  final result = Process.runSync(
    Platform.isWindows ? 'npm.cmd' : 'npm',
    <String>[
      'pack',
      '$kReaderKitPackage@$kReaderKitVersion',
      '--silent',
      '--pack-destination',
      temp.path,
    ],
    workingDirectory: temp.path,
  );
  if (result.exitCode != 0) {
    throw StateError(
      'npm pack $kReaderKitPackage@$kReaderKitVersion failed: '
      '${result.stderr}\n${result.stdout}',
    );
  }
  final output = '${result.stdout}'.trim().split('\n').last.trim();
  final tarball = p.join(temp.path, output);
  if (!File(tarball).existsSync()) {
    throw StateError('npm pack did not produce $tarball');
  }
  return tarball;
}

void _extractTarball(String tarball, Directory temp) {
  final result = Process.runSync('tar', <String>[
    '-xzf',
    tarball,
    '-C',
    temp.path,
  ]);
  if (result.exitCode != 0) {
    throw StateError('tar extraction failed: ${result.stderr}');
  }
}

Map<String, List<int>> _readExpectedFiles(String packageDir) {
  final files = <String, List<int>>{};
  final dist = p.join(packageDir, 'dist');

  void add(String relativeSource, String relativeTarget) {
    final source = File(p.join(dist, relativeSource));
    if (!source.existsSync()) {
      throw StateError(
        'Missing file in published package: dist/$relativeSource',
      );
    }
    files[relativeTarget] = source.readAsBytesSync();
  }

  add('markdown-reader.js', 'assets/reader/vendor/markdown-reader.js');
  add('markdown-reader.css', 'assets/reader/vendor/markdown-reader.css');
  add('assets/mermaid.min.js', 'assets/reader/vendor/mermaid.min.js');

  final fontsDir = Directory(p.join(dist, 'fonts'));
  if (!fontsDir.existsSync()) {
    throw StateError('Missing dist/fonts in published package');
  }
  final fonts =
      fontsDir
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.woff2'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (fonts.isEmpty) {
    throw StateError('Published package contains no woff2 fonts');
  }
  for (final font in fonts) {
    final name = p.basename(font.path);
    files['assets/reader/vendor/fonts/$name'] = font.readAsBytesSync();
  }

  for (final entry in kLicenseFiles.entries) {
    final source = File(p.join(dist, 'licenses', entry.key));
    if (!source.existsSync()) {
      throw StateError(
        'Missing license file in package: dist/licenses/${entry.key}',
      );
    }
    files['LICENSES/${entry.value}'] = source.readAsBytesSync();
  }
  final license = File(p.join(packageDir, 'LICENSE'));
  if (!license.existsSync()) {
    throw StateError('Missing package LICENSE');
  }
  files['LICENSES/markdown-reader-kit-MIT.txt'] = license.readAsBytesSync();
  return files;
}

List<String> _verifyExpected(Map<String, List<int>> expected) {
  final issues = <String>[];
  final expectedVendor = expected.keys
      .where((path) => path.startsWith('assets/reader/vendor/'))
      .toSet();
  for (final entry in expected.entries) {
    final file = File(p.join(_root, entry.key));
    if (!file.existsSync()) {
      issues.add(
        '${entry.key} is missing (expected version $kReaderKitVersion)',
      );
      continue;
    }
    if (!_sameBytes(file.readAsBytesSync(), entry.value)) {
      issues.add(
        '${entry.key} differs from published $kReaderKitPackage@$kReaderKitVersion',
      );
    }
  }
  final vendorDir = Directory(p.join(_root, 'assets/reader/vendor'));
  if (vendorDir.existsSync()) {
    for (final entity in vendorDir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = p
          .relative(entity.path, from: _root)
          .replaceAll(Platform.pathSeparator, '/');
      if (!expectedVendor.contains(relative)) {
        issues.add('$relative is not part of the managed vendor set');
      }
    }
  }
  for (final obsolete in kObsoleteLicenseFiles) {
    if (File(p.join(_root, 'LICENSES', obsolete)).existsSync()) {
      issues.add('LICENSES/$obsolete is obsolete; remove it');
    }
  }
  return issues;
}

List<String> _applyExpected(Map<String, List<int>> expected) {
  for (final entry in expected.entries) {
    final file = File(p.join(_root, entry.key));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(entry.value, flush: true);
  }
  final expectedVendor = expected.keys
      .where((path) => path.startsWith('assets/reader/vendor/'))
      .toSet();
  final vendorDir = Directory(p.join(_root, 'assets/reader/vendor'));
  if (vendorDir.existsSync()) {
    for (final entity in vendorDir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = p
          .relative(entity.path, from: _root)
          .replaceAll(Platform.pathSeparator, '/');
      if (!expectedVendor.contains(relative)) {
        entity.deleteSync();
      }
    }
  }
  for (final obsolete in kObsoleteLicenseFiles) {
    final file = File(p.join(_root, 'LICENSES', obsolete));
    if (file.existsSync()) file.deleteSync();
  }
  final emptyFonts = Directory(p.join(_root, 'assets/reader/vendor/fonts'));
  if (emptyFonts.existsSync() && emptyFonts.listSync().isEmpty) {
    emptyFonts.deleteSync();
  }
  return const <String>[];
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
