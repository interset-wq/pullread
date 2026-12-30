import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/backup/meta_backup.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_locale.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Upgrade paths from older releases: a v3.2-style backup containing the
/// legacy allowlisted settings and `.meta` state must restore into the
/// current data model without dropping newer preferences or sibling records.
Uint8List _legacyV32Backup({
  required Map<String, Object?> settings,
  required Map<String, String> meta,
}) {
  final archive = Archive();
  archive.add(
    ArchiveFile.bytes(
      'manifest.json',
      utf8.encode(
        jsonEncode({
          'format': 'pullread-backup',
          'version': 1,
          'createdAt': '2026-11-30T12:00:00.000Z',
          'metaFiles': meta.length,
        }),
      ),
    ),
  );
  archive.add(
    ArchiveFile.bytes('settings.json', utf8.encode(jsonEncode(settings))),
  );
  for (final entry in meta.entries) {
    archive.add(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('compat-suite-');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
  });

  tearDown(() {
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Windows handle cleanup.
    }
  });

  test(
    'v3.2 backup restores legacy state and keeps newer preferences intact',
    () async {
      final repo = Directory(p.joinAll([docs.path, 'repos', 'notes']))
        ..createSync(recursive: true);
      Directory(p.joinAll([docs.path, 'local', 'notes']))
          .createSync(recursive: true);

      // Current preferences that did not exist in a v3.2 backup. Importing
      // an old backup must leave them untouched.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appLanguage': 'simplifiedChinese',
        'showRepoBooks': true,
        'autoHideChrome': false,
        'readAloudRate': 1.4,
        'savedSearches': [
          jsonEncode({'name': 'Assistant', 'query': 'offline'}),
        ],
      });
      final prefs = await AppPrefs.load();
      expect(prefs.appLanguage, AppLanguage.simplifiedChinese);
      expect(prefs.showRepoBooks, isTrue);
      expect(prefs.autoHideChrome, isFalse);

      final legacyMeta = jsonEncode({
        'url': 'https://github.com/owner/notes.git',
        'branch': 'main',
        'lastOpened': 'chapters/ch1.md',
        'syncedAt': '2026-11-30T08:00:00.000',
        'progress': {
          'chapters/ch1.md': 0.42,
          'chapters/ch2.md': {'f': 0.75, 'h': 4},
        },
        'bookmarks': [
          {
            'p': 'chapters/ch1.md',
            'f': 0.42,
            't': 'Chapter 1',
            'ts': '2026-11-29T10:00:00.000',
            'h': 1,
          },
        ],
        'readAloud': {
          'chapters/ch1.md': 7,
          'chapters/ch2.md': {'i': 3},
        },
        'bookProgress': {
          'books/demo': 'chapters/ch1.md',
          'books/other': {'p': 'intro.md', 'f': 0.1},
        },
        'bookShelf': {
          'books/demo': {
            'pinned': true,
            'status': 'reading',
            'progress': 0.3,
            'addedAt': '2026-11-20T10:00:00.000',
          },
        },
        'starred': ['chapters/ch1.md', 'chapters/ch2.md'],
        'readingQueue': [
          {
            'p': 'chapters/ch2.md',
            't': 'Chapter 2',
            'ts': '2026-11-28T10:00:00.000',
          },
        ],
        'collections': {
          'Favorites': [
            {
              'p': 'chapters/ch1.md',
              't': 'Chapter 1',
              'ts': '2026-11-27T10:00:00.000',
            },
          ],
        },
        'futureField': {'keep': true},
      });
      final legacyAnnotations = jsonEncode({
        'version': 1,
        'repos': {
          'notes': [
            {
              'id': 'ann-1',
              'path': 'chapters/ch1.md',
              'quote': 'Offline reading',
              'prefix': 'Before ',
              'suffix': ' after',
              'blockPath': [1, 0],
              'startOffset': 4,
              'endOffset': 19,
              'endBlockPath': [1, 0],
              'endBlockOffset': 19,
              'heading': 'Chapter 1',
              'headingIndex': 1,
              'fraction': 0.42,
              'note': 'Legacy highlight',
              'color': 'yellow',
              'createdAt': '2026-11-29T09:00:00.000',
              'updatedAt': '2026-11-29T09:05:00.000',
            },
          ],
        },
      });
      final legacyLocalMeta = jsonEncode({
        'progress': {'draft.md': 0.5},
        'starred': ['draft.md'],
      });

      final backup = _legacyV32Backup(
        settings: {
          'themeMode': 'dark',
          'gitPlatform': 'github',
          'defaultOwner': 'owner',
          'codeFont': 'JetBrains Mono',
          'appIcon': 'book',
          'paperLight': 'sepia',
          'paperDark': 'soft',
          'bodyFont': 'serif',
          'readerTextAlign': 'justify',
          'syncFrequency': 'daily',
          'keepScreenOn': true,
          'codeLineNumbers': '0',
          'codeFoldEnabled': true,
          'swipePaging': true,
          'wideTable': true,
          'ignoreDefaults': false,
          'ignoreRules': ['node_modules', 'build'],
          'detailsExpanded': true,
          'silentPull': false,
          'treeMode': true,
          'searchHistory': ['flutter', 'dart'],
          'dirTags': true,
          'tocNumbering': true,
          'obsidianCompat': true,
          'hapticFeedback': false,
          'autoBackupEnabled': true,
          'fontIndex': 2,
          'codeFoldThreshold': 50,
          'lineHeight': 1.65,
          'pageMargin': 20.0,
          'paragraphSpacing': 1.2,
          'paragraphIndent': 1.0,
          'textScaleMultiplier': 1.15,
        },
        meta: {
          'meta/repos/notes.json': legacyMeta,
          'meta/repos/annotations.json': legacyAnnotations,
          'meta/local/notes.json': legacyLocalMeta,
          'meta/repos/recents.json': jsonEncode({
            'recents': ['notes\tchapters/ch1.md\t2026-11-30T08:00:00.000'],
          }),
        },
      );

      final result = await MetaBackup.importBytes(
        docsRoot: docs.path,
        bytes: backup,
        prefs: prefs,
        now: DateTime.utc(2026, 12, 1),
      );
      expect(result.metaFileCount, 4);
      expect(result.sourceCreatedAt, DateTime.utc(2026, 11, 30, 12));
      expect(result.settingsCount, 33);
      expect(File(result.safetyBackupPath).existsSync(), isTrue);

      // Old settings are applied, including the legacy string boolean and
      // the old hapticFeedback key fallback.
      expect(prefs.mode.name, 'dark');
      expect(prefs.platform.name, 'github');
      expect(prefs.defaultOwner, 'owner');
      expect(prefs.codeLineNumbers, isFalse);
      expect(prefs.tapFeedback, isFalse);
      expect(prefs.lineHeight, 1.65);
      expect(prefs.readerTextAlign, 'justify');
      expect(prefs.savedSearches.single.name, 'Assistant');
      expect(prefs.savedSearches.single.query, 'offline');
      expect(prefs.appLanguage, AppLanguage.simplifiedChinese);
      expect(prefs.showRepoBooks, isTrue);
      expect(prefs.autoHideChrome, isFalse);
      expect(prefs.readAloudRate, 1.4);

      // `.meta` restored by the old backup is immediately readable by the
      // current APIs.
      final meta = RepoMeta.read(repo.path)!;
      expect(meta.url, 'https://github.com/owner/notes.git');
      expect(meta.branch, 'main');
      expect(meta.lastOpened, 'chapters/ch1.md');
      expect(RepoMeta.readProgressInfo(repo.path, 'chapters/ch1.md'), (
        0.42,
        null,
      ));
      expect(RepoMeta.readProgressInfo(repo.path, 'chapters/ch2.md'), (
        0.75,
        4,
      ));
      expect(RepoMeta.readBookmarks(repo.path).single.title, 'Chapter 1');
      expect(RepoMeta.readBookmarks(repo.path).single.excerpt, isNull);
      expect(RepoMeta.readReadAloudPosition(repo.path, 'chapters/ch1.md'), 7);
      expect(RepoMeta.readReadAloudPosition(repo.path, 'chapters/ch2.md'), 3);
      expect(
        RepoMeta.readBookProgress(repo.path, 'books/demo'),
        'chapters/ch1.md',
      );
      expect(RepoMeta.readAllBookProgress(repo.path), {
        'books/demo': 'chapters/ch1.md',
        'books/other': 'intro.md',
      });
      expect(
        RepoMeta.readBookShelfMeta(repo.path, 'books/demo').pinned,
        isTrue,
      );
      expect(RepoMeta.starredFiles(repo.path), [
        'chapters/ch1.md',
        'chapters/ch2.md',
      ]);
      expect(
        RepoMeta.readReadingQueue(repo.path).single.relativePath,
        'chapters/ch2.md',
      );
      expect(RepoMeta.collectionNames(repo.path), ['Favorites']);

      final localMirror = Directory(p.joinAll([docs.path, 'local', 'notes']));
      expect(RepoMeta.read(localMirror.path), isNotNull);
      expect(RepoMeta.readProgress(localMirror.path, 'draft.md'), 0.5);

      final annotations = AnnotationStore.read(repo.path);
      expect(annotations.single.id, 'ann-1');
      expect(annotations.single.note, 'Legacy highlight');

      // Extending restored state preserves legacy siblings and unknown
      // fields instead of rewriting the file from a partial schema.
      RepoMeta.saveProgressInfo(repo.path, 'chapters/ch3.md', 0.1, null);
      expect(RepoMeta.readProgressInfo(repo.path, 'chapters/ch1.md'), (
        0.42,
        null,
      ));
      final metaFile = File(
        p.joinAll([docs.path, 'repos', '.meta', 'notes.json']),
      );
      final rawMeta = jsonDecode(metaFile.readAsStringSync()) as Map;
      expect(rawMeta['futureField'], {'keep': true});

      AnnotationStore.add(
        repo.path,
        annotations.single.copyWith(note: 'Updated on new version'),
      );
      expect(
        AnnotationStore.read(repo.path).single.note,
        'Updated on new version',
      );
    },
  );

  test(
    'legacy annotation list layout upgrades without dropping sibling repos',
    () {
      final reposRoot = Directory(p.join(docs.path, 'repos'))..createSync();
      final repoA = Directory(p.join(reposRoot.path, 'repo-a'))..createSync();
      final repoB = Directory(p.join(reposRoot.path, 'repo-b'))..createSync();
      final file = AnnotationStore.fileFor(repoA.path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'futureTopLevel': true,
          'repos': {
            'repo-a': [
              {
                'id': 'legacy-a',
                'path': 'a.md',
                'quote': 'Old quote',
                'createdAt': '2026-11-01T10:00:00.000',
              },
            ],
            'repo-b': {
              'annotations': [
                {
                  'id': 'keep-b',
                  'path': 'b.md',
                  'quote': 'Keep me',
                  'createdAt': '2026-11-02T10:00:00.000',
                },
              ],
            },
          },
        }),
      );

      final legacy = AnnotationStore.read(repoA.path).single;
      expect(legacy.id, 'legacy-a');
      expect(legacy.note, isEmpty);
      expect(legacy.color.name, 'yellow');

      AnnotationStore.add(
        repoA.path,
        legacy.copyWith(note: 'Migrated', color: legacy.color),
      );
      expect(AnnotationStore.read(repoA.path).single.note, 'Migrated');
      expect(AnnotationStore.read(repoB.path).single.quote, 'Keep me');

      final upgraded = jsonDecode(file.readAsStringSync()) as Map;
      expect(upgraded['futureTopLevel'], isTrue);
      final repos = upgraded['repos'] as Map;
      expect(repos['repo-a'], isA<Map>());
      expect((repos['repo-b'] as Map)['annotations'], hasLength(1));
      expect(repoB.existsSync(), isTrue);
    },
  );
}
