import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n/app_strings.dart';
import '../theme/app_prefs.dart';

/// `.meta` 备份/恢复失败（面向用户的中文提示）。
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BackupExportResult {
  const BackupExportResult({
    required this.path,
    required this.fileName,
    required this.metaFileCount,
    required this.sizeBytes,
    required this.createdAt,
  });

  final String path;
  final String fileName;
  final int metaFileCount;
  final int sizeBytes;
  final DateTime createdAt;
}

class BackupImportResult {
  const BackupImportResult({
    required this.metaFileCount,
    required this.settingsCount,
    required this.sourceCreatedAt,
    required this.safetyBackupPath,
  });

  final int metaFileCount;
  final int settingsCount;
  final DateTime? sourceCreatedAt;
  final String safetyBackupPath;
}

/// `.meta` 与设置备份：
///
/// 导出为 ZIP，包含 `manifest.json`、白名单 `settings.json`，以及
/// `meta/repos/...`、`meta/local/...` 下全部元数据（阅读进度、书签、批注、
/// 收藏、索引、排版、用户书单等）。导入采用合并覆盖：备份中存在的文件覆盖
/// 本地同名文件，本地额外记录保留；应用设置前会先自动生成当前整包安全快照。
///
/// 安全约束：只接受普通文件，拒绝符号链接、绝对路径与 `..`；限制条目数、
/// 单文件/总解压体积；设置只接受白名单键与合法类型（不导出本地文件夹授权）。
class MetaBackup {
  const MetaBackup._();

  static const format = 'pullread-backup';
  static const version = 1;

  static const maxArchiveBytes = 64 * 1024 * 1024;
  static const maxEntries = 10000;
  static const maxSettingStringLength = 500;
  static const maxSettingListLength = 500;
  static const maxSettingListItemLength = 1000;
  static const safetyKeep = 3;
  static const autoKeep = 5;
  static const exportKeep = 2;
  static const autoInterval = Duration(days: 7);

  static const _exportSubdir = 'backups/export';
  static const _localSubdir = 'backups/local';
  static const _safetySubdir = 'backups/safety';

  static const _stringKeys = {
    'themeMode',
    'appLanguage',
    'gitPlatform',
    'defaultOwner',
    'codeFont',
    'appIcon',
    'paperLight',
    'paperDark',
    'bodyFont',
    'readerTextAlign',
    'syncFrequency',
  };
  static const _boolKeys = {
    'keepScreenOn',
    'codeFoldEnabled',
    'swipePaging',
    'wideTable',
    'readerChapterPaging',
    'ignoreDefaults',
    'detailsExpanded',
    'silentPull',
    'treeMode',
    'dirTags',
    'tocNumbering',
    'obsidianCompat',
    'tapFeedback',
    'hapticFeedback',
    'autoBackupEnabled',
    'showRepoBooks',
    'showBooksTab',
    'autoHideChrome',
  };
  static const _intKeys = {'fontIndex', 'codeFoldThreshold'};
  static const _doubleKeys = {
    'lineHeight',
    'pageMargin',
    'paragraphSpacing',
    'paragraphIndent',
    'textScaleMultiplier',
    'readAloudRate',
  };
  static const _listKeys = {'ignoreRules', 'searchHistory', 'savedSearches'};

  /// 当前 SharedPreferences 中允许进入备份的设置。
  static Future<Map<String, Object?>> readBackupSettings() async {
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      final out = <String, Object?>{};
      for (final key in AppPrefs.kBackupPreferenceKeys) {
        if (!sp.containsKey(key)) continue;
        final value = _safeSettingValue(key, sp.get(key));
        if (value != null) out[key] = value;
      }
      return out;
    } on Object {
      return const {};
    }
  }

  /// 手动导出到 `<docs>/backups/export/`，按时间旋转保留最近 [exportKeep] 份。
  static Future<BackupExportResult> exportToFile({
    required String docsRoot,
    DateTime? now,
    AppStrings strings = AppStrings.en,
  }) async {
    final settings = await readBackupSettings();
    final ms = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final languageCode = strings.locale.languageCode;
    try {
      return await Isolate.run(
        () => _exportToFileSync(
          docsRoot,
          settings,
          ms,
          _exportSubdir,
          'pullread-backup',
          exportKeep,
          AppStrings.forLanguageCode(languageCode),
        ),
      );
    } on BackupException {
      rethrow;
    } on Object catch (e) {
      throw BackupException(
        strings('backup.error.exportFailed', args: {'error': e}),
      );
    }
  }

  /// 导入 ZIP 字节并恢复元数据；返回前已把设置写入 SharedPreferences 并
  /// 让 [prefs] 原位刷新。失败时不应用任何设置。
  static Future<BackupImportResult> importBytes({
    required String docsRoot,
    required Uint8List bytes,
    required AppPrefs prefs,
    DateTime? now,
    AppStrings strings = AppStrings.en,
  }) async {
    if (bytes.isEmpty) {
      throw BackupException(strings('backup.error.empty'));
    }
    if (bytes.length > maxArchiveBytes) {
      throw BackupException(strings('backup.error.tooLarge'));
    }
    final ms = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final currentSettings = await readBackupSettings();
    final languageCode = strings.locale.languageCode;
    final Map<String, Object?> outcome;
    try {
      outcome = await Isolate.run(
        () => _importSync(docsRoot, bytes, currentSettings, ms, languageCode),
      );
    } on Object catch (e) {
      throw BackupException(
        strings('backup.error.importFailed', args: {'error': e}),
      );
    }
    if (outcome['ok'] != true) {
      throw BackupException(
        (outcome['error'] as String?) ?? strings('backup.error.unusable'),
      );
    }
    final importedSettings =
        (outcome['settings'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    var applied = 0;
    try {
      applied = await _applyBackupSettings(importedSettings);
      await prefs.reloadFromPreferences();
    } on Object catch (e) {
      throw BackupException(
        strings('backup.error.applySettingsFailed', args: {'error': e}),
      );
    }
    final createdRaw = outcome['createdAt'] as String?;
    return BackupImportResult(
      metaFileCount: (outcome['metaFiles'] as int?) ?? 0,
      settingsCount: applied,
      sourceCreatedAt: createdRaw == null
          ? null
          : DateTime.tryParse(createdRaw),
      safetyBackupPath: (outcome['safetyPath'] as String?) ?? '',
    );
  }

  /// 每周自动本地备份（开关由 [AppPrefs.autoBackupEnabled] 控制）。
  /// 未到期或开关关闭返回 null。
  static Future<BackupExportResult?> maybeRunAutoBackup({
    required String docsRoot,
    required AppPrefs prefs,
    DateTime? now,
  }) async {
    if (!prefs.autoBackupEnabled) return null;
    final at = (now ?? DateTime.now()).toUtc();
    final last = lastAutoBackupAt(docsRoot);
    if (last != null && at.difference(last) < autoInterval) return null;
    final settings = await readBackupSettings();
    final ms = at.millisecondsSinceEpoch;
    try {
      return await Isolate.run(
        () => _exportToFileSync(
          docsRoot,
          settings,
          ms,
          _localSubdir,
          'auto',
          autoKeep,
        ),
      );
    } on Object {
      return null;
    }
  }

  /// 最近一次每周自动备份的时间（从 `auto-*.zip` 文件名解析，无则 null）。
  static DateTime? lastAutoBackupAt(String docsRoot) =>
      _latestStampIn(docsRoot, _localSubdir, 'auto');

  /// 最近一次可携带备份的时间：手动导出或每周自动备份，取较新者。
  ///
  /// 用于设置页展示备份新鲜度；导入前的安全快照不算用户备份。
  static DateTime? latestBackupAt(String docsRoot) {
    final exported = _latestStampIn(docsRoot, _exportSubdir, 'pullread-backup');
    final auto = lastAutoBackupAt(docsRoot);
    if (exported == null) return auto;
    if (auto == null) return exported;
    return exported.isAfter(auto) ? exported : auto;
  }

  static DateTime? _latestStampIn(
    String docsRoot,
    String subdir,
    String prefix,
  ) {
    final dir = Directory(p.joinAll([docsRoot, ...subdir.split('/')]));
    if (!dir.existsSync()) return null;
    final marker = '$prefix-';
    DateTime? newest;
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.startsWith(marker) || !name.endsWith('.zip')) continue;
        final stamp = _parseStamp(
          name.substring(marker.length, name.length - 4),
        );
        if (stamp == null) continue;
        if (newest == null || stamp.isAfter(newest)) newest = stamp;
      }
    } on Object {
      return null;
    }
    return newest;
  }
}

BackupExportResult _exportToFileSync(
  String docsRoot,
  Map<String, Object?> settings,
  int ms,
  String subdir,
  String prefix,
  int keep, [
  AppStrings strings = AppStrings.en,
]) {
  final built = _buildBackupArchive(docsRoot, settings, ms, strings);
  final archiveBytes = built.bytes;
  final dir = Directory(p.joinAll([docsRoot, ...subdir.split('/')]))
    ..createSync(recursive: true);
  final stamp = _stamp(ms);
  var name = '$prefix-$stamp.zip';
  var file = File(p.join(dir.path, name));
  var suffix = 1;
  while (file.existsSync()) {
    name = '$prefix-$stamp-$suffix.zip';
    file = File(p.join(dir.path, name));
    suffix++;
  }
  _writeAtomic(file, archiveBytes);
  _rotate(dir, prefix, keep);
  return BackupExportResult(
    path: file.path,
    fileName: name,
    metaFileCount: built.metaFiles,
    sizeBytes: archiveBytes.length,
    createdAt: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
  );
}

({Uint8List bytes, int metaFiles}) _buildBackupArchive(
  String docsRoot,
  Map<String, Object?> settings,
  int ms,
  AppStrings strings,
) {
  final archive = Archive();
  final files = <String>[];
  var total = 0;

  for (final entry in const [
    ('repos', 'meta/repos'),
    ('local', 'meta/local'),
  ]) {
    final metaDir = Directory(p.joinAll([docsRoot, entry.$1, '.meta']));
    if (!metaDir.existsSync()) continue;
    List<FileSystemEntity> entities;
    try {
      entities = metaDir.listSync(recursive: true, followLinks: false);
    } on Object catch (e) {
      throw BackupException(
        strings('backup.error.readMetaFailed', args: {'error': e}),
      );
    }
    final filesInRoot = <File>[];
    for (final entity in entities) {
      // 只备份普通文件：符号链接/目录等一律跳过。
      if (entity is! File) continue;
      filesInRoot.add(entity);
    }
    filesInRoot.sort((a, b) => a.path.compareTo(b.path));
    for (final file in filesInRoot) {
      final rel = p
          .relative(file.path, from: metaDir.path)
          .replaceAll('\\', '/');
      if (!_isSafeRelative(rel)) continue;
      final bytes = file.readAsBytesSync();
      total += bytes.length;
      if (total > MetaBackup.maxArchiveBytes) {
        throw BackupException(strings('backup.error.metaTooLarge'));
      }
      final name = '${entry.$2}/$rel';
      files.add(name);
      archive.add(ArchiveFile.bytes(name, bytes));
    }
  }

  final settingsOut = <String, Object?>{};
  for (final entry in settings.entries) {
    if (!AppPrefs.kBackupPreferenceKeys.contains(entry.key)) continue;
    final safe = _safeSettingValue(entry.key, entry.value);
    if (safe != null) settingsOut[entry.key] = safe;
  }
  final manifest = {
    'format': MetaBackup.format,
    'version': MetaBackup.version,
    'createdAt': DateTime.fromMillisecondsSinceEpoch(
      ms,
      isUtc: true,
    ).toIso8601String(),
    'metaFiles': files.length,
  };
  archive.add(
    ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))),
  );
  archive.add(
    ArchiveFile.bytes('settings.json', utf8.encode(jsonEncode(settingsOut))),
  );
  final encoded = ZipEncoder().encodeBytes(archive);
  return (bytes: Uint8List.fromList(encoded), metaFiles: files.length);
}

/// 隔离区执行：解码、校验、生成安全快照并合并写入元数据；不触碰平台通道。
Map<String, Object?> _importSync(
  String docsRoot,
  Uint8List bytes,
  Map<String, Object?> currentSettings,
  int ms, [
  String? languageCode,
]) {
  final strings = AppStrings.forLanguageCode(languageCode);
  try {
    final parsed = _parseBackup(bytes, strings);
    final safety = _buildBackupArchive(docsRoot, currentSettings, ms, strings);
    final safetyPath = _writeSafetySnapshot(docsRoot, safety.bytes, ms);
    _applyMetaEntries(docsRoot, parsed.metaEntries, strings);
    return {
      'ok': true,
      'metaFiles': parsed.metaEntries.length,
      'settings': parsed.settings,
      'createdAt': parsed.createdAt?.toIso8601String(),
      'safetyPath': safetyPath,
    };
  } on BackupException catch (e) {
    return {'ok': false, 'error': e.message};
  } on Object catch (e) {
    return {
      'ok': false,
      'error': strings('backup.error.importFailed', args: {'error': e}),
    };
  }
}

class _ParsedBackup {
  const _ParsedBackup({
    required this.metaEntries,
    required this.settings,
    required this.createdAt,
  });

  final List<({String scope, String rel, Uint8List bytes})> metaEntries;
  final Map<String, Object?> settings;
  final DateTime? createdAt;
}

_ParsedBackup _parseBackup(Uint8List bytes, AppStrings strings) {
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } on Object {
    throw BackupException(strings('backup.error.invalidZip'));
  }
  if (archive.isEmpty) {
    throw BackupException(strings('backup.error.invalidZip'));
  }
  if (archive.length > MetaBackup.maxEntries) {
    throw BackupException(strings('backup.error.tooManyEntries'));
  }
  final seen = <String>{};
  final entries = <({String scope, String rel, Uint8List bytes})>[];
  Uint8List? manifestBytes;
  Uint8List? settingsBytes;
  var declaredTotal = 0;

  for (final file in archive) {
    if (file.isSymbolicLink) {
      throw BackupException(strings('backup.error.symlinkEntry'));
    }
    final rawName = file.name;
    final normalized = _normalizeArchiveName(rawName);
    if (normalized == null) {
      throw BackupException(strings('backup.error.invalidPath'));
    }
    if (!seen.add(normalized)) {
      throw BackupException(strings('backup.error.duplicateEntry'));
    }
    if (file.isDirectory || rawName.endsWith('/')) continue;
    if (!file.isFile) {
      throw BackupException(strings('backup.error.unsupportedType'));
    }
    final size = file.size;
    if (size < 0 || size > MetaBackup.maxArchiveBytes) {
      throw BackupException(strings('backup.error.entryTooLarge'));
    }
    declaredTotal += size;
    if (declaredTotal > MetaBackup.maxArchiveBytes) {
      throw BackupException(strings('backup.error.unpackedTooLarge'));
    }

    String scope = '';
    String rel = '';
    if (normalized == 'manifest.json') {
      // 下面单独读取
    } else if (normalized == 'settings.json') {
      // 下面单独读取
    } else if (normalized.startsWith('meta/repos/')) {
      scope = 'repos';
      rel = normalized.substring('meta/repos/'.length);
    } else if (normalized.startsWith('meta/local/')) {
      scope = 'local';
      rel = normalized.substring('meta/local/'.length);
    } else {
      // 未知条目忽略（向前兼容），但已做路径/体积校验。
      continue;
    }
    if (scope.isNotEmpty && !_isSafeRelative(rel)) {
      throw BackupException(strings('backup.error.invalidMetaPath'));
    }
    final Uint8List data;
    try {
      data = Uint8List.fromList(file.readBytes() ?? const []);
    } on Object {
      throw BackupException(strings('backup.error.extractFailed'));
    }
    if (data.length > MetaBackup.maxArchiveBytes) {
      throw BackupException(strings('backup.error.unpackedTooLarge'));
    }
    if (normalized == 'manifest.json') {
      manifestBytes = data;
    } else if (normalized == 'settings.json') {
      settingsBytes = data;
    } else {
      entries.add((scope: scope, rel: rel, bytes: data));
    }
  }

  if (manifestBytes == null || settingsBytes == null) {
    throw BackupException(strings('backup.error.missingManifest'));
  }
  final manifestRaw = _decodeJson(manifestBytes, 'manifest.json', strings);
  if (manifestRaw is! Map || manifestRaw['format'] != MetaBackup.format) {
    throw BackupException(strings('backup.error.notBackup'));
  }
  final version = manifestRaw['version'];
  if (version is! int || version < 1) {
    throw BackupException(strings('backup.error.invalidVersion'));
  }
  if (version > MetaBackup.version) {
    throw BackupException(strings('backup.error.newerVersion'));
  }
  final expectedFiles = manifestRaw['metaFiles'];
  if (expectedFiles is int && expectedFiles != entries.length) {
    throw BackupException(strings('backup.error.countMismatch'));
  }
  final createdAtRaw = manifestRaw['createdAt'];
  final createdAt = createdAtRaw is String
      ? DateTime.tryParse(createdAtRaw)
      : null;

  final settingsRaw = _decodeJson(settingsBytes, 'settings.json', strings);
  if (settingsRaw is! Map) {
    throw BackupException(strings('backup.error.invalidSettings'));
  }
  final settings = <String, Object?>{};
  for (final entry in settingsRaw.entries) {
    final key = entry.key;
    if (key is! String || !AppPrefs.kBackupPreferenceKeys.contains(key)) {
      continue;
    }
    final safe = _safeSettingValue(key, entry.value);
    if (safe != null) settings[key] = safe;
  }
  return _ParsedBackup(
    metaEntries: entries,
    settings: settings,
    createdAt: createdAt,
  );
}

Object? _decodeJson(Uint8List bytes, String name, AppStrings strings) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on Object {
    throw BackupException(
      strings('backup.error.invalidJson', args: {'name': name}),
    );
  }
}

void _applyMetaEntries(
  String docsRoot,
  List<({String scope, String rel, Uint8List bytes})> entries,
  AppStrings strings,
) {
  // 先对所有目标路径做完整预检：任何符号链接或文件/目录冲突都在写入
  // 第一个文件前中止，避免备份恢复到一半破坏现有元数据。
  final targets = <String>{};
  final dirPrefixes = <String>{};
  for (final entry in entries) {
    final rootParts = <String>[docsRoot, entry.scope, '.meta'];
    for (var i = 1; i < rootParts.length; i++) {
      _checkTargetComponent(
        p.joinAll(rootParts.sublist(0, i + 1)),
        entry.rel,
        strings,
      );
    }
    final parts = entry.rel.split('/');
    var current = rootParts;
    for (var i = 0; i < parts.length; i++) {
      current = [...current, parts[i]];
      final path = p.joinAll(current);
      final isLast = i == parts.length - 1;
      if (isLast) {
        _checkTargetComponent(path, entry.rel, strings);
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type == FileSystemEntityType.directory ||
            type == FileSystemEntityType.link) {
          throw BackupException(
            strings('backup.error.targetConflict', args: {'path': entry.rel}),
          );
        }
        if (!targets.add(path.toLowerCase())) {
          throw BackupException(
            strings('backup.error.duplicateTarget', args: {'path': entry.rel}),
          );
        }
        if (dirPrefixes.contains(path.toLowerCase())) {
          throw BackupException(
            strings('backup.error.targetConflict', args: {'path': entry.rel}),
          );
        }
      } else {
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.directory) {
          if (type == FileSystemEntityType.link) {
            throw BackupException(
              strings('backup.error.targetSymlink', args: {'path': entry.rel}),
            );
          }
          throw BackupException(
            strings('backup.error.targetConflict', args: {'path': entry.rel}),
          );
        }
        final key = path.toLowerCase();
        dirPrefixes.add(key);
        if (targets.contains(key)) {
          throw BackupException(
            strings('backup.error.targetConflict', args: {'path': entry.rel}),
          );
        }
      }
    }
  }

  for (final entry in entries) {
    final rootParts = <String>[docsRoot, entry.scope, '.meta'];
    final parts = entry.rel.split('/');
    final targetPath = p.joinAll([...rootParts, ...parts]);
    final parent = Directory(p.dirname(targetPath))
      ..createSync(recursive: true);
    if (FileSystemEntity.isLinkSync(parent.path)) {
      throw BackupException(
        strings('backup.error.targetDirSymlink', args: {'path': entry.rel}),
      );
    }
    _writeAtomic(File(targetPath), entry.bytes);
  }
}

void _checkTargetComponent(String path, String rel, AppStrings strings) {
  if (FileSystemEntity.isLinkSync(path)) {
    throw BackupException(
      strings('backup.error.targetSymlink', args: {'path': rel}),
    );
  }
}

void _writeAtomic(File target, List<int> bytes) {
  final temp = File(
    '${target.path}.tmp-${DateTime.now().microsecondsSinceEpoch}',
  );
  try {
    temp.writeAsBytesSync(bytes, flush: true);
    if (target.existsSync()) target.deleteSync();
    temp.renameSync(target.path);
  } on Object {
    try {
      if (temp.existsSync()) temp.deleteSync();
    } on Object {
      // 清理临时文件失败不掩盖原始错误
    }
    rethrow;
  }
}

String _writeSafetySnapshot(String docsRoot, Uint8List bytes, int ms) {
  final dir = Directory(
    p.joinAll([docsRoot, ...MetaBackup._safetySubdir.split('/')]),
  )..createSync(recursive: true);
  final stamp = _stamp(ms);
  var file = File(p.join(dir.path, 'safety-$stamp.zip'));
  var suffix = 1;
  while (file.existsSync()) {
    file = File(p.join(dir.path, 'safety-$stamp-$suffix.zip'));
    suffix++;
  }
  _writeAtomic(file, bytes);
  _rotate(dir, 'safety', MetaBackup.safetyKeep);
  return file.path;
}

void _rotate(Directory dir, String prefix, int keep) {
  try {
    final files =
        dir.listSync(followLinks: false).whereType<File>().where((f) {
            final name = p.basename(f.path);
            return name.startsWith('$prefix-') && name.endsWith('.zip');
          }).toList()
          ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    for (var i = keep; i < files.length; i++) {
      try {
        files[i].deleteSync();
      } on Object {
        // 单个旧备份删不掉不影响新备份
      }
    }
  } on Object {
    // 轮转失败不影响导出/导入结果
  }
}

Future<int> _applyBackupSettings(Map<String, Object?> settings) async {
  if (settings.isEmpty) return 0;
  final sp = await SharedPreferences.getInstance().timeout(
    const Duration(seconds: 3),
  );
  var applied = 0;
  for (final entry in settings.entries) {
    final key = entry.key;
    if (!AppPrefs.kBackupPreferenceKeys.contains(key)) continue;
    final value = _safeSettingValue(key, entry.value);
    if (value == null) continue;
    if (value is bool) {
      await sp.setBool(key, value);
    } else if (value is int) {
      await sp.setInt(key, value);
    } else if (value is double) {
      await sp.setDouble(key, value);
    } else if (value is String) {
      await sp.setString(key, value);
    } else if (value is List<String>) {
      await sp.setStringList(key, value);
    } else {
      continue;
    }
    applied++;
  }
  return applied;
}

Object? _safeSettingValue(String key, Object? value) {
  if (key == 'codeLineNumbers') {
    if (value is bool) return value;
    if (value is String && (value == '0' || value == '1')) return value;
    return null;
  }
  if (MetaBackup._stringKeys.contains(key)) {
    if (value is! String || value.length > MetaBackup.maxSettingStringLength) {
      return null;
    }
    return value;
  }
  if (MetaBackup._boolKeys.contains(key)) {
    return value is bool ? value : null;
  }
  if (MetaBackup._intKeys.contains(key)) {
    return value is int ? value : null;
  }
  if (MetaBackup._doubleKeys.contains(key)) {
    return value is num && value.isFinite ? value.toDouble() : null;
  }
  if (MetaBackup._listKeys.contains(key)) {
    if (value is! List || value.length > MetaBackup.maxSettingListLength) {
      return null;
    }
    final out = <String>[];
    for (final item in value) {
      if (item is! String ||
          item.length > MetaBackup.maxSettingListItemLength) {
        return null;
      }
      out.add(item);
    }
    return out;
  }
  return null;
}

bool _isSafeRelative(String rel) {
  if (rel.isEmpty || rel.length > 512) return false;
  if (rel.startsWith('/') || rel.endsWith('/')) return false;
  if (rel.contains('\\') || rel.contains('\x00') || rel.contains(':')) {
    return false;
  }
  final parts = rel.split('/');
  for (final part in parts) {
    if (part.isEmpty || part == '.' || part == '..') return false;
  }
  return true;
}

String? _normalizeArchiveName(String raw) {
  if (raw.isEmpty || raw.startsWith('/') || raw.contains('\\')) return null;
  if (raw.contains('\x00') || raw.contains(':')) return null;
  final trimmed = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  if (trimmed.isEmpty || trimmed.length > 1024) return null;
  final parts = trimmed.split('/');
  for (final part in parts) {
    if (part.isEmpty || part == '.' || part == '..') return null;
  }
  return trimmed;
}

String _stamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}${two(d.month)}${two(d.day)}'
      '-${two(d.hour)}${two(d.minute)}${two(d.second)}'
      '-${d.millisecond.toString().padLeft(3, '0')}';
}

DateTime? _parseStamp(String stamp) {
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})-(\d{3})$')
      .firstMatch(stamp);
  if (match == null) return null;
  final v = [for (var i = 1; i <= 7; i++) int.parse(match.group(i)!)];
  return DateTime.utc(v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
}
