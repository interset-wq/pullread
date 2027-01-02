import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/local/loose_file_service.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:pullread/src/ui/markdown_viewer.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:pullread/src/ui/standalone_preview_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late Directory docs;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-loose-test-');
    docs = Directory(p.join(temp.path, 'docs'))..createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Ignore Windows handle-lock errors.
    }
  });

  group('resolveLooseFileName', () {
    test('accepts supported extensions case-insensitively', () {
      for (final name in [
        'note.md',
        'note.MARKDOWN',
        'note.mdx',
        'notebook.ipynb',
        'page.html',
        'page.HTM',
        'notes.txt',
      ]) {
        expect(resolveLooseFileName(name, null), name, reason: name);
      }
    });

    test('strips paths, control characters and unsafe fallbacks', () {
      expect(resolveLooseFileName(r'C:\docs\..\note.md', null), 'note.md');
      expect(resolveLooseFileName('../../secret.md', null), 'secret.md');
      expect(resolveLooseFileName('bad\u0000name.md', null), 'badname.md');
      expect(resolveLooseFileName('..', null), isNull);
    });

    test('infers supported extensions from MIME when missing', () {
      expect(resolveLooseFileName('shared', 'text/markdown'), 'shared.md');
      expect(resolveLooseFileName('shared', 'text/html'), 'shared.html');
      expect(
        resolveLooseFileName('shared', 'application/x-ipynb+json'),
        'shared.ipynb',
      );
      expect(resolveLooseFileName('shared', 'text/plain'), 'shared.txt');
    });

    test('rejects unsupported files and limits long names', () {
      expect(resolveLooseFileName('app.exe', null), isNull);
      final long = resolveLooseFileName('${'a' * 300}.md', null);
      expect(long, isNotNull);
      expect(long!.length, lessThanOrEqualTo(120));
      expect(long.endsWith('.md'), isTrue);
    });
  });

  group('storeIncomingLooseFile', () {
    test(
      'keeps incoming files in the persistent opened-files folder',
      () async {
        const payload = '# Shared note\n\nBody\n';
        final incoming = File(p.join(temp.path, 'incoming.bin'))
          ..writeAsStringSync(payload);
        final stored = await storeIncomingLooseFile(
          IncomingLooseFile(path: incoming.path, name: 'shared.md'),
          docsBase: docs,
        );

        expect(incoming.existsSync(), isFalse, reason: 'native cache cleaned');
        expect(
          stored.repoRoot,
          p.joinAll([docs.path, 'local', openedFilesFolderName]),
        );
        expect(stored.note.relativePath, 'shared.md');
        expect(
          stored.note.absolutePath,
          endsWith(p.join('opened', 'shared.md')),
        );
        expect(stored.note.sizeBytes, payload.length);
        expect(
          File(stored.note.absolutePath).readAsStringSync(),
          contains('Body'),
        );
        expect(isOpenedFilesFolder(stored.repoRoot), isTrue);
        expect(
          File(p.join(stored.repoRoot, '.pullread_local')).existsSync(),
          isTrue,
        );
        expect(countOpenedFiles(Directory(stored.repoRoot)), 1);

        RepoMeta.touchLastOpened(stored.repoRoot, stored.note.relativePath);
        expect(
          RepoMeta.read(stored.repoRoot)?.lastOpened,
          stored.note.relativePath,
        );
      },
    );

    test(
      'keeps existing files when a same-named file is opened again',
      () async {
        Future<StoredLooseFile> store(String content) {
          final incoming = File(
            p.join(temp.path, 'incoming-${content.hashCode}'),
          )..writeAsStringSync(content);
          return storeIncomingLooseFile(
            IncomingLooseFile(path: incoming.path, name: 'note.md'),
            docsBase: docs,
          );
        }

        final first = await store('first');
        final second = await store('second');
        final third = await store('third');

        expect(first.note.relativePath, 'note.md');
        expect(second.note.relativePath, 'note-2.md');
        expect(third.note.relativePath, 'note-3.md');
        expect(File(first.note.absolutePath).readAsStringSync(), 'first');
        expect(File(second.note.absolutePath).readAsStringSync(), 'second');
        expect(countOpenedFiles(Directory(first.repoRoot)), 3);
      },
    );

    test(
      'rejects unsupported, missing and oversized files without leaks',
      () async {
        final unsupported = File(p.join(temp.path, 'notes.exe'))
          ..writeAsStringSync('binary');
        await expectLater(
          storeIncomingLooseFile(
            IncomingLooseFile(path: unsupported.path, name: 'notes.exe'),
            docsBase: docs,
          ),
          throwsA(
            isA<LooseFileProblem>().having(
              (e) => e.kind,
              'kind',
              LooseFileProblemKind.unsupported,
            ),
          ),
        );
        expect(unsupported.existsSync(), isFalse);

        await expectLater(
          storeIncomingLooseFile(
            IncomingLooseFile(
              path: p.join(temp.path, 'missing.md'),
              name: 'missing.md',
            ),
            docsBase: docs,
          ),
          throwsA(
            isA<LooseFileProblem>().having(
              (e) => e.kind,
              'kind',
              LooseFileProblemKind.missing,
            ),
          ),
        );

        final huge = File(p.join(temp.path, 'huge.md'));
        final raf = huge.openSync(mode: FileMode.write);
        raf.truncateSync(kLooseFileMaxBytes + 1);
        raf.closeSync();
        await expectLater(
          storeIncomingLooseFile(
            IncomingLooseFile(path: huge.path, name: 'huge.md'),
            docsBase: docs,
          ),
          throwsA(
            isA<LooseFileProblem>().having(
              (e) => e.kind,
              'kind',
              LooseFileProblemKind.tooLarge,
            ),
          ),
        );
        expect(huge.existsSync(), isFalse);
        final opened = Directory(
          p.joinAll([docs.path, 'local', openedFilesFolderName]),
        );
        if (opened.existsSync()) expect(countOpenedFiles(opened), 0);
      },
    );

    test('prunes oldest opened files and honors the protected file', () {
      final opened = ensureOpenedFilesDir(docs);
      final base = DateTime(2026, 1, 1);
      final oldest = File(p.join(opened.path, 'oldest.md'))
        ..writeAsStringSync('a');
      oldest.setLastModifiedSync(base);
      final middle = File(p.join(opened.path, 'middle.md'))
        ..writeAsStringSync('bb');
      middle.setLastModifiedSync(base.add(const Duration(minutes: 1)));
      final newest = File(p.join(opened.path, 'newest.md'))
        ..writeAsStringSync('ccc');
      newest.setLastModifiedSync(base.add(const Duration(minutes: 2)));

      final removed = pruneOpenedFiles(
        opened,
        maxCount: 2,
        maxTotalBytes: 1024,
        keepFileName: 'oldest.md',
      );

      expect(removed, 1);
      expect(oldest.existsSync(), isTrue, reason: 'protected file kept');
      expect(newest.existsSync(), isTrue, reason: 'newest file kept');
      expect(middle.existsSync(), isFalse, reason: 'oldest unprotected pruned');

      // Total size limit prunes additional old files even under maxCount.
      final tiny = Directory(p.join(temp.path, 'tiny-opened'))..createSync();
      for (final (name, time, content) in [
        ('a.md', base, 'aaaa'),
        ('b.md', base.add(const Duration(minutes: 1)), 'bbbb'),
        ('c.md', base.add(const Duration(minutes: 2)), 'cccc'),
      ]) {
        final file = File(p.join(tiny.path, name))..writeAsStringSync(content);
        file.setLastModifiedSync(time);
      }
      final removedBySize = pruneOpenedFiles(
        tiny,
        maxCount: 10,
        maxTotalBytes: 8,
      );
      expect(removedBySize, 1);
      expect(File(p.join(tiny.path, 'a.md')).existsSync(), isFalse);
      expect(File(p.join(tiny.path, 'b.md')).existsSync(), isTrue);
      expect(File(p.join(tiny.path, 'c.md')).existsSync(), isTrue);
    });

    test(
      'storing a new file prunes beyond the default retained count',
      () async {
        final opened = ensureOpenedFilesDir(docs);
        final oldTime = DateTime(2020, 1, 1);
        for (var i = 0; i < kLooseFileMaxStoredCount; i++) {
          final file = File(
            p.join(opened.path, 'old-${i.toString().padLeft(2, '0')}.md'),
          )..writeAsStringSync('# old $i');
          file.setLastModifiedSync(oldTime.add(Duration(seconds: i)));
        }
        final incoming = File(p.join(temp.path, 'incoming-new'))
          ..writeAsStringSync('# newest');
        final stored = await storeIncomingLooseFile(
          IncomingLooseFile(path: incoming.path, name: 'newest.md'),
          docsBase: docs,
        );

        expect(countOpenedFiles(opened), kLooseFileMaxStoredCount);
        expect(
          File(p.join(opened.path, 'old-00.md')).existsSync(),
          isFalse,
          reason: 'oldest saved copy is pruned first',
        );
        expect(File(stored.note.absolutePath).existsSync(), isTrue);
      },
    );

    test('clearOpenedFiles removes saved files but keeps markers', () {
      final opened = ensureOpenedFilesDir(docs);
      File(p.join(opened.path, 'one.md')).writeAsStringSync('# one');
      File(p.join(opened.path, 'two.txt')).writeAsStringSync('two');
      File(p.join(opened.path, '.hidden.md')).writeAsStringSync('# hidden');

      final removed = clearOpenedFiles(opened);

      expect(removed, 2);
      expect(countOpenedFiles(opened), 0);
      expect(File(p.join(opened.path, '.hidden.md')).existsSync(), isTrue);
      expect(
        File(p.join(opened.path, openedFilesMarkerName)).existsSync(),
        isTrue,
      );
    });

    test(
      'localizes failure messages and cleans legacy temp sessions',
      () async {
        final error = const LooseFileProblem(LooseFileProblemKind.tooLarge)
            .localized(AppStrings.en);
        expect(error, contains('20.0 MB'));
        expect(
          const LooseFileProblem(LooseFileProblemKind.unsupported)
              .localized(AppStrings.zh),
          contains('Markdown'),
        );
        expect(
          const LooseFileProblem(LooseFileProblemKind.multiple)
              .localized(AppStrings.en),
          contains('one shared file'),
        );
        expect(
          const LooseFileProblem(LooseFileProblemKind.missing)
              .localized(AppStrings.en),
          contains('no longer exists'),
        );
        expect(
          const LooseFileProblem(
            LooseFileProblemKind.readFailed,
            message: 'denied',
          ).localized(AppStrings.en),
          contains('denied'),
        );
        final stale = Directory(p.join(temp.path, 'loose_files', 'old-session'))
          ..createSync(recursive: true);
        File(p.join(stale.path, 'doc', 'old.md'))
          ..createSync(recursive: true)
          ..writeAsStringSync('# old');
        final opened = ensureOpenedFilesDir(docs);
        File(p.join(opened.path, 'kept.md')).writeAsStringSync('# kept');
        await cleanupStaleLooseFileSessions(tempBase: temp);
        expect(stale.existsSync(), isFalse);
        expect(File(p.join(opened.path, 'kept.md')).existsSync(), isTrue);
      },
    );
  });

  group('LooseFileInbox channel', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(looseFileChannel, null);
    });

    test('parses pending files, native errors and empty replies', () async {
      final replies = <Object?>[
        {'path': '/tmp/a', 'name': 'a.md', 'mimeType': 'text/markdown'},
        {'error': 'multiple'},
        {'error': 'too_large'},
        {'error': 'read_failed', 'message': 'permission denied'},
        null,
      ];
      messenger.setMockMethodCallHandler(looseFileChannel, (call) async {
        expect(call.method, 'getPendingFile');
        return replies.removeAt(0);
      });

      const inbox = LooseFileInbox();
      final file = await inbox.takePending();
      expect(file?.file?.path, '/tmp/a');
      expect(file?.file?.name, 'a.md');
      expect(file?.file?.mimeType, 'text/markdown');

      expect(
        (await inbox.takePending())?.problem?.kind,
        LooseFileProblemKind.multiple,
      );
      expect(
        (await inbox.takePending())?.problem?.kind,
        LooseFileProblemKind.tooLarge,
      );
      final readError = await inbox.takePending();
      expect(readError?.problem?.kind, LooseFileProblemKind.readFailed);
      expect(readError?.problem?.message, 'permission denied');
      expect(await inbox.takePending(), isNull);
    });

    testWidgets('fileAvailable invokes the listener and cancel detaches', (
      tester,
    ) async {
      const inbox = LooseFileInbox();
      var calls = 0;
      inbox.listen(() => calls++);
      Future<void> notifyAvailable() async {
        await messenger.handlePlatformMessage(
          looseFileChannel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('fileAvailable'),
          ),
          (_) {},
        );
        await tester.pump();
      }

      await notifyAvailable();
      expect(calls, 1);
      inbox.cancel();
      await notifyAvailable();
      expect(calls, 1);
    });
  });

  group('HomePage loose-file intake', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      docs.createSync(recursive: true);
      PathProviderPlatform.instance = _FakePathProvider(docs.path);
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(looseFileChannel, null);
    });

    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() condition, {
      int tries = 40,
    }) async {
      for (var i = 0; i < tries; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (condition()) return;
      }
    }

    testWidgets('stores a shared file at launch and keeps it after pop', (
      tester,
    ) async {
      final incoming = File(p.join(docs.path, 'incoming-shared'))
        ..writeAsStringSync('# Shared\n\nbody\n');
      final replies = <Object?>[
        {
          'path': incoming.path,
          'name': 'shared.md',
          'mimeType': 'text/markdown',
        },
      ];
      messenger.setMockMethodCallHandler(looseFileChannel, (call) async {
        if (call.method != 'getPendingFile') return null;
        return replies.isEmpty ? null : replies.removeAt(0);
      });

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpUntil(
        tester,
        () => find.byType(MarkdownViewerPage).evaluate().isNotEmpty,
      );
      expect(find.byType(MarkdownViewerPage), findsOneWidget);
      expect(incoming.existsSync(), isFalse);
      final stored = File(
        p.joinAll([docs.path, 'local', 'opened', 'shared.md']),
      );
      expect(stored.existsSync(), isTrue);

      Navigator.of(tester.element(find.byType(MarkdownViewerPage))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MarkdownViewerPage), findsNothing);
      expect(stored.existsSync(), isTrue);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opens a shared plain-text file in the code viewer', (
      tester,
    ) async {
      final incoming = File(p.join(docs.path, 'incoming-txt'))
        ..writeAsStringSync('聊天记录 1\n聊天记录 2\n');
      final replies = <Object?>[
        {'path': incoming.path, 'name': 'chat.txt', 'mimeType': 'text/plain'},
      ];
      messenger.setMockMethodCallHandler(looseFileChannel, (call) async {
        if (call.method != 'getPendingFile') return null;
        return replies.isEmpty ? null : replies.removeAt(0);
      });

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpUntil(
        tester,
        () => find.byType(CodeViewerPage).evaluate().isNotEmpty,
      );
      expect(find.byType(CodeViewerPage), findsOneWidget);
      expect(incoming.existsSync(), isFalse);
      expect(
        File(p.joinAll([docs.path, 'local', 'opened', 'chat.txt']))
            .existsSync(),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });

    testWidgets('live fileAvailable opens a new route and reports errors', (
      tester,
    ) async {
      Map<String, Object?>? reply = {'path': '/missing', 'name': 'bad.exe'};
      messenger.setMockMethodCallHandler(looseFileChannel, (call) async {
        if (call.method != 'getPendingFile') return null;
        final out = reply;
        reply = null;
        return out;
      });

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpUntil(
        tester,
        () => find
            .text(
              'Only Markdown, plain text, Jupyter notebook and HTML files can be opened',
            )
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.text(
          'Only Markdown, plain text, Jupyter notebook and HTML files can be opened',
        ),
        findsOneWidget,
      );

      final shared = File(p.join(docs.path, 'live-shared'))
        ..writeAsStringSync('# Live\n\nbody\n');
      reply = {
        'path': shared.path,
        'name': 'live.md',
        'mimeType': 'text/markdown',
      };
      await messenger.handlePlatformMessage(
        looseFileChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('fileAvailable'),
        ),
        (_) {},
      );
      await pumpUntil(
        tester,
        () => find.byType(MarkdownViewerPage).evaluate().isNotEmpty,
      );
      expect(find.byType(MarkdownViewerPage), findsOneWidget);
      expect(shared.existsSync(), isFalse);
      expect(
        File(p.joinAll([docs.path, 'local', 'opened', 'live.md'])).existsSync(),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });

    testWidgets('Opened files card lists saved files in the local folder', (
      tester,
    ) async {
      final opened = ensureOpenedFilesDir(docs);
      File(p.join(opened.path, 'saved.md')).writeAsStringSync('# Saved\n');
      PathProviderPlatform.instance = _FakePathProvider(docs.path);

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Local folders'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Opened files'), findsOneWidget);
      expect(find.text('1 saved · tap to view'), findsOneWidget);
      await tester.tap(find.text('Opened files'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(RepoPage), findsOneWidget);
      expect(find.text('Opened files'), findsOneWidget);
      await pumpUntil(
        tester,
        () => find.text('saved.md').evaluate().isNotEmpty,
      );
      expect(find.text('saved.md'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });

    testWidgets('Opened files card clears saved files from its action sheet', (
      tester,
    ) async {
      final opened = ensureOpenedFilesDir(docs);
      File(p.join(opened.path, 'saved.md')).writeAsStringSync('# Saved\n');
      File(p.join(opened.path, 'more.txt')).writeAsStringSync('more\n');
      PathProviderPlatform.instance = _FakePathProvider(docs.path);

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Local folders'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('2 saved · tap to view'), findsOneWidget);
      final more = find.byTooltip('More actions');
      expect(more, findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear opened files'));
      await tester.pumpAndSettle();
      expect(find.text('Clear opened files?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await tester.pumpAndSettle();

      expect(countOpenedFiles(opened), 0);
      expect(
        find.text('No files yet · files opened from other apps are saved here'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });

    testWidgets('standalone HTML files from other apps open offline', (
      tester,
    ) async {
      final incoming = File(p.join(docs.path, 'incoming-html'))
        ..writeAsStringSync('<html><body><p>Hello</p></body></html>');
      final stored = await storeIncomingLooseFile(
        IncomingLooseFile(path: incoming.path, name: 'page.html'),
        docsBase: docs,
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: StandalonePreviewPage(
              note: stored.note,
              repoRoot: stored.repoRoot,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byType(StandalonePreviewPage), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });
  });
}
