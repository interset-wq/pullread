import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:pullread/src/export/pdf_export.dart';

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
      final longTitle = String.fromCharCode(0x4E2D) * 100;
      final name = PdfExporter.fileNameFor(longTitle);
      expect(name.runes.length, 84); // 80 runes + ".pdf"
      expect(name.endsWith('.pdf'), isTrue);
    });
  });

  test(
    'exportUrl forwards loopback URL and progress without a fixed timeout',
    () async {
      String? seenUrl;
      String? seenOutput;
      String? seenTitle;
      final progress = <PdfExportProgress>[];
      messenger.setMockMethodCallHandler(PdfExporter.channel, (call) async {
        expect(call.method, 'exportPdf');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        seenUrl = args['url'] as String?;
        seenOutput = args['outputPath'] as String?;
        seenTitle = args['title'] as String?;
        expect(args.containsKey('timeoutMs'), isFalse);
        const codec = StandardMethodCodec();
        await messenger.handlePlatformMessage(
          PdfExporter.channel.name,
          codec.encodeMethodCall(
            const MethodCall('onProgress', {
              'stage': 'book',
              'done': 2,
              'total': 5,
            }),
          ),
          (_) {},
        );
        final output = File(seenOutput!);
        await output.writeAsBytes([0x25, 0x50, 0x44, 0x46], flush: true);
        return {'ok': true, 'bytes': 4};
      });

      final file = await PdfExporter.exportUrl(
        url: 'http://127.0.0.1:4321/t/token/reader/print.html?mode=book',
        title: 'A & <Book>',
        onProgress: progress.add,
      );

      expect(seenUrl, contains('127.0.0.1:4321'));
      expect(seenTitle, 'A & <Book>');
      expect(seenOutput, endsWith('A & Book.pdf'));
      expect(progress, hasLength(1));
      expect(progress.single.stage, 'book');
      expect(progress.single.done, 2);
      expect(progress.single.total, 5);
      expect(progress.single.fraction, 0.4);
      expect(file.path, seenOutput);
      expect(file.readAsBytesSync(), [0x25, 0x50, 0x44, 0x46]);
    },
  );

  test(
    'cancelActive calls native cancel and tolerates missing plugins',
    () async {
      MethodCall? call;
      messenger.setMockMethodCallHandler(PdfExporter.channel, (incoming) async {
        call = incoming;
        return true;
      });
      await PdfExporter.cancelActive();
      expect(call?.method, 'cancel');

      messenger.setMockMethodCallHandler(PdfExporter.channel, (incoming) async {
        throw MissingPluginException('no native handler');
      });
      await PdfExporter.cancelActive();
    },
  );

  test('print page reports chapter progress and yields between chapters', () {
    final script = File('assets/reader/print.js').readAsStringSync();
    expect(script, contains("setPdfProgress('book', 0, totalPages)"));
    expect(script, contains("setPdfProgress('book', i + 1, totalPages)"));
    expect(script, contains("setPdfProgress('print', 0, 0)"));
    expect(script, contains('yieldToBrowser'));
    expect(script, contains('setTimeout(finish, 150)'));
    expect(script, contains('buildCoverPage'));
    expect(script, contains('buildGeneratedCover'));
    expect(script, contains('buildPullreadFooter'));
    expect(script, contains('print-cover-art'));
    expect(script, contains('print-pullread'));
  });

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
    'surfaces native failure, cancellation and missing output as exceptions',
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
          isA<PdfExportException>()
              .having((error) => error.message, 'message', 'print failed')
              .having((error) => error.cancelled, 'cancelled', isFalse),
        ),
      );

      messenger.setMockMethodCallHandler(PdfExporter.channel, (call) async {
        throw PlatformException(
          code: 'cancelled',
          message: 'PDF export was cancelled',
        );
      });
      await expectLater(
        PdfExporter.exportUrl(
          url: 'http://localhost:4321/t/token/reader/print.html',
          title: 'x',
        ),
        throwsA(
          isA<PdfExportException>()
              .having(
                (error) => error.message,
                'message',
                'PDF export was cancelled',
              )
              .having((error) => error.cancelled, 'cancelled', isTrue),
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
}
