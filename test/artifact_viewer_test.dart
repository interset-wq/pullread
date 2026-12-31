import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/file_artifact.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/artifact_platform.dart';
import 'package:pullread/src/ui/artifact_viewer_page.dart';
import 'package:pullread/src/ui/hex_view.dart';
import 'package:pullread/src/ui/open_note.dart';

import 'support/fake_webview_platform.dart';

const MethodChannel _artifactChannel = MethodChannel('pullread/artifact');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('formatHexDump', () {
    test('formats full rows with offsets and printable ASCII', () {
      final bytes = Uint8List.fromList(List.generate(16, (i) => 0x40 + i));
      expect(
        formatHexDump(bytes, offset: 0x10),
        '00000010  40 41 42 43 44 45 46 47 48 49 4a 4b 4c 4d 4e 4f  '
        '|@ABCDEFGHIJKLMNO|',
      );
    });

    test('pads short rows and masks non-printable bytes', () {
      final bytes = Uint8List.fromList([0x00, 0x41, 0x7e, 0x7f, 0xff]);
      expect(
        formatHexDump(bytes, offset: 0x120),
        '00000120  00 41 7e 7f ff                                   '
        '|.A~..|',
      );
      expect(formatHexDump(Uint8List(0), offset: 0), isEmpty);
    });
  });

  group('mimeTypeForExtension', () {
    test('maps common documents, media and binaries', () {
      expect(mimeTypeForExtension('.PDF'), 'application/pdf');
      expect(
        mimeTypeForExtension('.docx'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(
        mimeTypeForExtension('.xlsx'),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      expect(mimeTypeForExtension('.pptx'), contains('presentationml'));
      expect(mimeTypeForExtension('.mp3'), 'audio/mpeg');
      expect(mimeTypeForExtension('.mp4'), 'video/mp4');
      expect(mimeTypeForExtension('.zip'), 'application/zip');
      expect(mimeTypeForExtension('.unknown'), 'application/octet-stream');
    });
  });

  group('NoteScanner common repository artifacts', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('pullread-artifacts-');
    });

    tearDown(() {
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // Best-effort cleanup on platforms that briefly keep handles open.
      }
    });

    test('lists PDF, Office, media, archives and unknown large files', () {
      final paths = [
        'note.md',
        'paper.pdf',
        'report.docx',
        'budget.xlsx',
        'slides.pptx',
        'clip.mp4',
        'track.mp3',
        'bundle.zip',
        'small.unknownext',
        'large.unknownext',
        'diagram.svg',
        '.hidden.pdf',
      ];
      for (final path in paths) {
        final file = File('${temp.path}${Platform.pathSeparator}$path');
        if (path == 'large.unknownext') {
          file.writeAsBytesSync(
            List<int>.filled(NoteScanner.unknownTextMaxBytes + 1, 0),
          );
        } else {
          file.writeAsStringSync(path == 'small.unknownext' ? 'hello' : 'x');
        }
      }

      final notes = NoteScanner().scan(temp.path);
      final byPath = {for (final note in notes) note.relativePath: note};
      for (final path in paths.where((p) => !p.startsWith('.'))) {
        expect(byPath, contains(path), reason: '$path must stay visible');
      }
      expect(byPath.keys, isNot(contains('.hidden.pdf')));

      for (final path in [
        'paper.pdf',
        'report.docx',
        'budget.xlsx',
        'slides.pptx',
        'clip.mp4',
        'track.mp3',
        'bundle.zip',
        'large.unknownext',
      ]) {
        final note = byPath[path]!;
        expect(note.isBinaryArtifact, isTrue, reason: path);
        expect(
          note.isBinary || note.sizeBytes > NoteScanner.unknownTextMaxBytes,
          isTrue,
        );
      }
      expect(byPath['note.md']!.isBinaryArtifact, isFalse);
      expect(byPath['small.unknownext']!.isBinaryArtifact, isFalse);
      expect(byPath['diagram.svg']!.isStandalonePreview, isTrue);
      expect(byPath['diagram.svg']!.isBinaryArtifact, isFalse);
    });
  });

  group('openArtifactWithSystemViewer', () {
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(_artifactChannel, null);
    });

    test('invokes the native channel with path, name and MIME type', () async {
      MethodCall? received;
      messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
        received = call;
        return true;
      });

      final result = await openArtifactWithSystemViewer(
        path: '/tmp/paper.pdf',
        fileName: 'paper.pdf',
        mimeType: 'application/pdf',
      );

      expect(result.status, ArtifactOpenStatus.opened);
      expect(received?.method, 'open');
      expect(received?.arguments, {
        'path': '/tmp/paper.pdf',
        'fileName': 'paper.pdf',
        'mimeType': 'application/pdf',
      });
    });

    test('maps native errors to viewer fallback states', () async {
      messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
        throw PlatformException(code: 'no_handler', message: 'none');
      });
      expect(
        (await openArtifactWithSystemViewer(
          path: '/tmp/a.bin',
          fileName: 'a.bin',
          mimeType: 'application/octet-stream',
        )).status,
        ArtifactOpenStatus.noViewer,
      );

      messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
        throw PlatformException(code: 'failed', message: 'copy failed');
      });
      final failed = await openArtifactWithSystemViewer(
        path: '/tmp/a.bin',
        fileName: 'a.bin',
        mimeType: 'application/octet-stream',
      );
      expect(failed.status, ArtifactOpenStatus.failed);
      expect(failed.error, 'copy failed');

      messenger.setMockMethodCallHandler(_artifactChannel, null);
      expect(
        (await openArtifactWithSystemViewer(
          path: '/tmp/a.bin',
          fileName: 'a.bin',
          mimeType: 'application/octet-stream',
        )).status,
        ArtifactOpenStatus.unsupported,
      );
    });
  });

  group('ArtifactViewerPage', () {
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    late Directory temp;
    late File file;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('pullread-artifact-page-');
      file = File('${temp.path}${Platform.pathSeparator}paper.pdf')
        ..writeAsBytesSync('Hello artifact'.codeUnits);
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(_artifactChannel, null);
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // Ignore cleanup failures.
      }
    });

    Widget wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: AppStrings.localizationsDelegates,
      home: child,
    );

    NoteFile noteFor(File file, String relativePath) => NoteFile(
      relativePath: relativePath,
      absolutePath: file.path,
      modified: DateTime(2026),
      sizeBytes: file.lengthSync(),
    );

    Future<void> settlePage(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          wrap(ArtifactViewerPage(note: noteFor(file, 'paper.pdf'))),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }

    testWidgets('opens through the platform and keeps a hex fallback', (
      tester,
    ) async {
      MethodCall? call;
      messenger.setMockMethodCallHandler(_artifactChannel, (methodCall) async {
        call = methodCall;
        return true;
      });
      await settlePage(tester);

      expect(call?.method, 'open');
      expect(call?.arguments, {
        'path': file.path,
        'fileName': 'paper.pdf',
        'mimeType': 'application/pdf',
      });
      expect(find.text('paper.pdf'), findsWidgets);
      expect(find.textContaining('application/pdf'), findsOneWidget);
      expect(find.text('PDF · 14 B · application/pdf'), findsOneWidget);
      expect(find.text('Hex preview'), findsOneWidget);
      expect(find.textContaining('48 65 6c 6c 6f'), findsOneWidget);
      expect(find.byKey(const ValueKey('artifact-notice')), findsNothing);
    });

    testWidgets('shows no-viewer notice while preserving hex preview', (
      tester,
    ) async {
      messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
        throw PlatformException(code: 'no_handler');
      });
      await settlePage(tester);

      expect(find.byKey(const ValueKey('artifact-notice')), findsOneWidget);
      expect(
        find.text(
          'No installed app can open this file. Showing a hex preview instead.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('48 65 6c 6c 6f'), findsOneWidget);
    });

    testWidgets('previews PDF in-app on mobile and keeps external action', (
      tester,
    ) async {
      final platform = installFakeWebViewPlatform();
      final externalCalls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
        externalCalls.add(call);
        return true;
      });
      await tester.runAsync(() async {
        await tester.pumpWidget(
          wrap(
            ArtifactViewerPage(
              note: noteFor(file, 'paper.pdf'),
              supportsEmbeddedPreview: true,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 160));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('fake-webview-widget')), findsOneWidget);
      expect(platform.loadedUris, hasLength(1));
      final viewerUri = platform.loadedUris.single;
      expect(viewerUri.path, endsWith('/reader/viewer/index.html'));
      expect(viewerUri.queryParameters['file'], 'paper.pdf');
      expect(externalCalls, isEmpty);
      expect(find.text('Hex preview'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('artifact-open-external-appbar')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      expect(externalCalls, hasLength(1));

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
    });

    testWidgets('shows platform-unavailable notice without native support', (
      tester,
    ) async {
      messenger.setMockMethodCallHandler(_artifactChannel, null);
      await settlePage(tester);

      expect(
        find.text(
          'System file preview is not available on this device. '
          'Showing a hex preview instead.',
        ),
        findsOneWidget,
      );
      expect(find.text('Hex preview'), findsOneWidget);
    });
  });

  group('HexView', () {
    testWidgets('pages through a file by offset', (tester) async {
      final temp = Directory.systemTemp.createTempSync('pullread-hex-');
      addTearDown(() {
        try {
          if (temp.existsSync()) temp.deleteSync(recursive: true);
        } on Object {
          // Ignore cleanup failures.
        }
      });
      final file = File('${temp.path}${Platform.pathSeparator}blob.bin')
        ..writeAsBytesSync(List<int>.generate(5000, (i) => i % 256));

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: AppStrings.localizationsDelegates,
            home: Scaffold(body: HexView(path: file.path, pageSize: 4096)),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      expect(find.text('Page 1 / 2'), findsOneWidget);
      expect(find.textContaining('0x00000000'), findsOneWidget);
      expect(find.textContaining('0x00000fff'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('hex-next')));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));

      expect(find.text('Page 2 / 2'), findsOneWidget);
      expect(find.textContaining('0x00001000'), findsOneWidget);
      expect(find.textContaining('0x00001387'), findsOneWidget);
      expect(find.textContaining('00000fff'), findsNothing);
    });
  });

  testWidgets('openNoteFile routes binary artifacts to ArtifactViewerPage', (
    tester,
  ) async {
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_artifactChannel, (call) async {
      throw PlatformException(code: 'no_handler');
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(_artifactChannel, null),
    );

    final temp = Directory.systemTemp.createTempSync('pullread-route-');
    addTearDown(() {
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // Ignore cleanup failures.
      }
    });
    final repo = Directory(
      '${temp.path}${Platform.pathSeparator}repos${Platform.pathSeparator}sample',
    )..createSync(recursive: true);
    final file = File('${repo.path}${Platform.pathSeparator}slides.pptx')
      ..writeAsBytesSync([0x50, 0x4b, 0x03, 0x04]);
    final note = NoteFile(
      relativePath: 'slides.pptx',
      absolutePath: file.path,
      modified: DateTime(2026),
      sizeBytes: file.lengthSync(),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    openNoteFile(context, repoRoot: repo.path, note: note),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.byType(ArtifactViewerPage), findsOneWidget);
    expect(find.text('slides.pptx'), findsWidgets);
    expect(
      find.text(
        'No installed app can open this file. Showing a hex preview instead.',
      ),
      findsOneWidget,
    );
  });
}
