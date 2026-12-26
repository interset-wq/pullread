import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/export/pdf_export.dart';
import 'package:pullread/src/ui/pdf_export_progress.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-pdf-');
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(PdfExporter.channel, null);
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup on platforms with delayed handles.
    }
  });

  group('PdfExporter.fileNameFor', () {
    test('sanitizes unsafe characters and strips an existing extension', () {
      expect(PdfExporter.fileNameFor('A & <Book>'), 'A & Book.pdf');
      expect(
        PdfExporter.fileNameFor('notes/final: v2?.pdf'),
        'notes final v2.pdf',
      );
      expect(PdfExporter.fileNameFor('  ...hidden  '), 'hidden.pdf');
      expect(PdfExporter.fileNameFor(''), 'document.pdf');
      expect(PdfExporter.fileNameFor('...'), 'document.pdf');
    });

    test('caps long titles by runes without breaking unicode', () {
      final name = PdfExporter.fileNameFor('中' * 100);
      expect(name.runes.length, 84); // 80 runes + ".pdf"
      expect(name.endsWith('.pdf'), isTrue);
    });
  });

  test(
    'exportUrl forwards loopback URL and returns the generated PDF',
    () async {
      String? seenUrl;
      String? seenOutput;
      String? seenTitle;
      messenger.setMockMethodCallHandler(PdfExporter.channel, (call) async {
        expect(call.method, 'exportPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        seenUrl = args['url'] as String?;
        seenOutput = args['outputPath'] as String?;
        seenTitle = args['title'] as String?;
        expect(args['timeoutMs'], PdfExporter.defaultTimeout.inMilliseconds);
        final output = File(seenOutput!);
        await output.writeAsBytes([0x25, 0x50, 0x44, 0x46], flush: true);
        return {'ok': true, 'bytes': 4};
      });

      final file = await PdfExporter.exportUrl(
        url: 'http://127.0.0.1:4321/t/token/reader/print.html?mode=book',
        title: 'A & <Book>',
      );

      expect(seenUrl, contains('127.0.0.1:4321'));
      expect(seenTitle, 'A & <Book>');
      expect(seenOutput, endsWith('A & Book.pdf'));
      expect(file.path, seenOutput);
      expect(file.readAsBytesSync(), [0x25, 0x50, 0x44, 0x46]);
    },
  );

  test('rejects non-loopback URLs before calling native code', () async {
    var called = false;
    messenger.setMockMethodCallHandler(PdfExporter.channel, (call) async {
      called = true;
      return {'ok': true};
    });
    await expectLater(
      PdfExporter.exportUrl(url: 'https://example.com/print', title: 'x'),
      throwsA(isA<PdfExportException>()),
    );
    expect(called, isFalse);
  });

  test(
    'surfaces native failure and missing output as PdfExportException',
    () async {
      messenger.setMockMethodCallHandler(
        PdfExporter.channel,
        (call) async => {'ok': false, 'error': 'print failed'},
      );
      await expectLater(
        PdfExporter.exportUrl(
          url: 'http://localhost:4321/t/token/reader/print.html',
          title: 'x',
        ),
        throwsA(
          isA<PdfExportException>().having(
            (error) => error.message,
            'message',
            'print failed',
          ),
        ),
      );

      messenger.setMockMethodCallHandler(
        PdfExporter.channel,
        (call) async => {'ok': true},
      );
      await expectLater(
        PdfExporter.exportUrl(
          url: 'http://localhost:4321/t/token/reader/print.html',
          title: 'x',
        ),
        throwsA(isA<PdfExportException>()),
      );
    },
  );

  testWidgets('progress dialog is shown and dismissed around the task', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => runPdfExportTask<void>(
                context,
                label: 'Exporting PDF…',
                task: () async {
                  await Future<void>.delayed(const Duration(milliseconds: 50));
                },
              ),
              child: const Text('start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pump();
    expect(find.text('Exporting PDF…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pumpAndSettle();
    expect(find.text('Exporting PDF…'), findsNothing);
  });
}
