import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/main.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/local/loose_file_service.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:pullread/src/ui/loose_file_page.dart';
import 'package:pullread/src/ui/markdown_viewer.dart';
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
  late Directory tempBase;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-loose-test-');
    tempBase = Directory(p.join(temp.path, 'tmp'))..createSync(recursive: true);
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

  group('prepareLooseFileSession', () {
    test(
      'moves the incoming file into an isolated temporary workspace',
      () async {
        const payload = '# Shared note\n\nBody\n';
        final incoming = File(p.join(temp.path, 'incoming.bin'))
          ..writeAsStringSync(payload);
        final session = await prepareLooseFileSession(
          IncomingLooseFile(path: incoming.path, name: 'shared.md'),
          tempBase: tempBase,
        );

        expect(incoming.existsSync(), isFalse, reason: 'native cache cleaned');
        expect(session.note.relativePath, 'shared.md');
        expect(session.note.absolutePath, endsWith(p.join('doc', 'shared.md')));
        expect(session.note.absolutePath, startsWith(session.sessionRoot.path));
        expect(session.note.sizeBytes, payload.length);
        expect(
          File(session.note.absolutePath).readAsStringSync(),
          contains('Body'),
        );
        expect(
          Directory(p.join(tempBase.path, 'loose_files')).existsSync(),
          isTrue,
        );

        RepoMeta.touchLastOpened(session.repoRoot, session.note.relativePath);
        expect(
          Directory(p.join(session.sessionRoot.path, '.meta')).existsSync(),
          isTrue,
        );
        final root = session.sessionRoot;
        session.dispose();
        expect(root.existsSync(), isFalse);
        expect(Directory(p.join(tempBase.path, '.meta')).existsSync(), isFalse);
      },
    );

    test(
      'rejects unsupported, missing and oversized files and cleans up',
      () async {
        final unsupported = File(p.join(temp.path, 'notes.exe'))
          ..writeAsStringSync('binary');
        await expectLater(
          prepareLooseFileSession(
            IncomingLooseFile(path: unsupported.path, name: 'notes.exe'),
            tempBase: tempBase,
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
          prepareLooseFileSession(
            IncomingLooseFile(
              path: p.join(temp.path, 'missing.md'),
              name: 'missing.md',
            ),
            tempBase: tempBase,
          ),
          throwsA(
            isA<LooseFileProblem>().having(
              (e) => e.kind,
              'kind',
              LooseFileProblemKind.readFailed,
            ),
          ),
        );

        final huge = File(p.join(temp.path, 'huge.md'));
        final raf = huge.openSync(mode: FileMode.write);
        raf.truncateSync(kLooseFileMaxBytes + 1);
        raf.closeSync();
        await expectLater(
          prepareLooseFileSession(
            IncomingLooseFile(path: huge.path, name: 'huge.md'),
            tempBase: tempBase,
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
        final looseRoot = Directory(p.join(tempBase.path, 'loose_files'));
        if (looseRoot.existsSync()) expect(looseRoot.listSync(), isEmpty);
      },
    );

    test('localizes failure messages and cleans stale sessions', () async {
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
        const LooseFileProblem(
          LooseFileProblemKind.readFailed,
          message: 'denied',
        ).localized(AppStrings.en),
        contains('denied'),
      );
      final stale = Directory(
        p.join(tempBase.path, 'loose_files', 'old-session'),
      )..createSync(recursive: true);
      File(p.join(stale.path, 'doc', 'old.md'))
        ..createSync(recursive: true)
        ..writeAsStringSync('# old');
      await cleanupStaleLooseFileSessions(tempBase: tempBase);
      expect(stale.existsSync(), isFalse);
    });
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

  testWidgets('LooseFilePage routes markdown and cleanup is disposal-bound', (
    tester,
  ) async {
    final incoming = File(p.join(temp.path, 'incoming.bin'))
      ..writeAsStringSync('# Loose\n\nbody\n');
    final session = await prepareLooseFileSession(
      IncomingLooseFile(path: incoming.path, name: 'loose.md'),
      tempBase: tempBase,
    );
    final root = session.sessionRoot;

    await tester.pumpWidget(MaterialApp(home: LooseFilePage(session: session)));
    await tester.pump();
    expect(find.byType(MarkdownViewerPage), findsOneWidget);
    expect(root.existsSync(), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(root.existsSync(), isFalse);
  });

  testWidgets('LooseFilePage routes plain text to the code viewer', (
    tester,
  ) async {
    final incoming = File(p.join(temp.path, 'incoming.txt'))
      ..writeAsStringSync('Douyin chat text\n第二行\n');
    final session = await prepareLooseFileSession(
      IncomingLooseFile(
        path: incoming.path,
        name: '聊天记录.txt',
        mimeType: 'text/plain',
      ),
      tempBase: tempBase,
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: LooseFilePage(session: session)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(CodeViewerPage), findsOneWidget);
    final rich = tester.widget<RichText>(
      find.descendant(
        of: find.byType(HighlightView),
        matching: find.byType(RichText),
      ),
    );
    expect(rich.text.toPlainText(), contains('Douyin chat text'));
  });

  testWidgets('LooseFilePage routes standalone HTML previews', (tester) async {
    final incoming = File(p.join(temp.path, 'incoming.bin'))
      ..writeAsStringSync('<html><body><p>Hello</p></body></html>');
    final session = await prepareLooseFileSession(
      IncomingLooseFile(path: incoming.path, name: 'page.html'),
      tempBase: tempBase,
    );
    final root = session.sessionRoot;

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: LooseFilePage(session: session)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.byType(StandalonePreviewPage), findsOneWidget);

    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(root.existsSync(), isFalse);
  });

  group('HomePage loose-file intake', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      PathProviderPlatform.instance = _FakePathProvider(temp.path);
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(looseFileChannel, null);
    });

    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() condition, {
      int tries = 20,
    }) async {
      for (var i = 0; i < tries; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (condition()) return;
      }
    }

    testWidgets('opens a shared file at launch and deletes it on pop', (
      tester,
    ) async {
      final incoming = File(p.join(temp.path, 'incoming-shared'))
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
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpUntil(
        tester,
        () => find.byType(LooseFilePage).evaluate().isNotEmpty,
      );
      expect(find.byType(LooseFilePage), findsOneWidget);
      expect(find.byType(MarkdownViewerPage), findsOneWidget);
      expect(incoming.existsSync(), isFalse);

      Navigator.of(tester.element(find.byType(LooseFilePage))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LooseFilePage), findsNothing);
      final looseRoot = Directory(p.join(temp.path, 'loose_files'));
      if (looseRoot.existsSync()) expect(looseRoot.listSync(), isEmpty);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opens a shared plain-text file in the code viewer', (
      tester,
    ) async {
      final incoming = File(p.join(temp.path, 'incoming-txt'))
        ..writeAsStringSync('聊天记录 1\n聊天记录 2\n');
      final replies = <Object?>[
        {'path': incoming.path, 'name': 'chat.txt', 'mimeType': 'text/plain'},
      ];
      messenger.setMockMethodCallHandler(looseFileChannel, (call) async {
        if (call.method != 'getPendingFile') return null;
        return replies.isEmpty ? null : replies.removeAt(0);
      });

      await tester.pumpWidget(const ReaderApp());
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pumpUntil(
        tester,
        () => find.byType(CodeViewerPage).evaluate().isNotEmpty,
      );
      expect(find.byType(LooseFilePage), findsOneWidget);
      expect(find.byType(CodeViewerPage), findsOneWidget);
      expect(incoming.existsSync(), isFalse);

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
      for (var i = 0; i < 40; i++) {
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

      final shared = File(p.join(temp.path, 'live-shared'))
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
        () => find.byType(LooseFilePage).evaluate().isNotEmpty,
      );
      expect(find.byType(LooseFilePage), findsOneWidget);
      expect(shared.existsSync(), isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    });
  });
}
