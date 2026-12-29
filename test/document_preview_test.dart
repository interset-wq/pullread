import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/file_artifact.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';

Future<({int status, HttpHeaders headers, List<int> bytes})> _get(
  Uri uri,
) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    final response = await request.close();
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
    }
    return (
      status: response.statusCode,
      headers: response.headers,
      bytes: bytes,
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('maps common document extensions to built-in preview kinds', () {
    expect(documentPreviewKindForExtension('.PDF'), DocumentPreviewKind.pdf);
    expect(documentPreviewKindForExtension('.docx'), DocumentPreviewKind.docx);
    for (final ext in ['.xlsx', '.xls', '.ods']) {
      expect(
        documentPreviewKindForExtension(ext),
        DocumentPreviewKind.spreadsheet,
        reason: ext,
      );
    }
    expect(
      documentPreviewKindForExtension('.pptx'),
      DocumentPreviewKind.presentation,
    );
    for (final ext in ['.doc', '.ppt', '.zip', '.mp4', '']) {
      expect(documentPreviewKindForExtension(ext), isNull, reason: ext);
    }
  });

  test('vendored document viewer runtimes and licenses are present', () {
    const files = [
      'assets/reader/viewer/index.html',
      'assets/reader/viewer/viewer.css',
      'assets/reader/viewer/viewer.js',
      'assets/reader/viewer/vendor/pdf.min.js',
      'assets/reader/viewer/vendor/pdf.worker.min.js',
      'assets/reader/viewer/vendor/cmaps/78-EUC-H.bcmap',
      'assets/reader/viewer/vendor/standard_fonts/LiberationSans-Regular.ttf',
      'assets/reader/viewer/vendor/jszip.min.js',
      'assets/reader/viewer/vendor/docx-preview.min.js',
      'assets/reader/viewer/vendor/xlsx.full.min.js',
      'LICENSES/pdfjs-dist-Apache-2.0.txt',
      'LICENSES/pdfjs-cmaps-BSD-3-Clause.txt',
      'LICENSES/pdfjs-standard-fonts-Foxit-BSD-3-Clause.txt',
      'LICENSES/pdfjs-standard-fonts-Liberation-OFL.txt',
      'LICENSES/jszip-MIT.txt',
      'LICENSES/docx-preview-Apache-2.0.txt',
      'LICENSES/xlsx-Apache-2.0.txt',
    ];
    for (final path in files) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'missing $path');
      expect(file.lengthSync(), greaterThan(0), reason: 'empty $path');
    }
    final viewerScript = File('assets/reader/viewer/viewer.js')
        .readAsStringSync();
    expect(RegExp(r'[\u4e00-\u9fff]').hasMatch(viewerScript), isFalse);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/reader/viewer/vendor/cmaps/'));
    expect(pubspec, contains('- assets/reader/viewer/vendor/standard_fonts/'));
  });

  group('document preview server', () {
    HttpOverrides.global = null;

    late Directory temp;
    late LocalReaderServer server;
    late File pdf;

    setUp(() async {
      temp = Directory.systemTemp.createTempSync('pullread-doc-preview-');
      pdf = File(p.join(temp.path, 'paper.pdf'))
        ..writeAsBytesSync(utf8.encode('%PDF-1.4\npreview-bytes\n'));
      server = await LocalReaderServer.startDocumentPreview(
        filePath: pdf.path,
        fileName: 'paper.pdf',
        ui: webReaderUiLabelsForTest(AppStrings.zh),
        lang: webReaderLangTagForTest(AppStrings.zh),
      );
    });

    tearDown(() async {
      await server.close();
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('serves the viewer shell with strict session CSP', () async {
      final viewerUri = server.documentPreviewUri();
      expect(viewerUri.path, endsWith('/reader/viewer/index.html'));
      expect(viewerUri.queryParameters['file'], 'paper.pdf');
      final page = await _get(viewerUri);
      expect(page.status, HttpStatus.ok);
      final html = utf8.decode(page.bytes);
      expect(html, contains('viewer.js'));
      final csp = page.headers.value('content-security-policy') ?? '';
      expect(csp, contains("script-src 'self' 'unsafe-eval'"));
      expect(csp, contains("worker-src 'self' blob:"));
      expect(csp, contains("frame-src 'none'"));
      expect(csp, contains("connect-src 'self'"));
    });

    test('serves only the requested document with range support', () async {
      final doc = await _get(Uri.parse('${server.origin}/doc/paper.pdf'));
      expect(doc.status, HttpStatus.ok);
      expect(doc.headers.contentType?.mimeType, 'application/pdf');
      expect(utf8.decode(doc.bytes), contains('%PDF-1.4'));

      final rangeClient = HttpClient();
      try {
        final request = await rangeClient.getUrl(
          Uri.parse('${server.origin}/doc/paper.pdf'),
        );
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-3');
        final response = await request.close();
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
        }
        expect(response.statusCode, HttpStatus.partialContent);
        expect(bytes, utf8.encode('%PDF'));
      } finally {
        rangeClient.close(force: true);
      }

      final other = await _get(Uri.parse('${server.origin}/doc/other.pdf'));
      expect(other.status, isNot(HttpStatus.ok));
    });

    test('serves viewer scripts, cmaps and localized labels', () async {
      final script = await _get(
        Uri.parse('${server.origin}/reader/viewer/vendor/pdf.min.js'),
      );
      expect(script.status, HttpStatus.ok);
      expect(utf8.decode(script.bytes), contains('pdfjsLib'));

      final cmap = await _get(
        Uri.parse('${server.origin}/reader/viewer/vendor/cmaps/78-EUC-H.bcmap'),
      );
      expect(cmap.status, HttpStatus.ok);
      expect(cmap.bytes, isNotEmpty);

      final ui = await _get(Uri.parse('${server.origin}/config/ui.js'));
      expect(ui.status, HttpStatus.ok);
      final labels = utf8.decode(ui.bytes);
      expect(labels, contains('viewerLoading'));
      expect(labels, contains('正在加载文档'));
    });
  });
}

Map<String, String> webReaderUiLabelsForTest(AppStrings strings) => {
  'viewerLoading': strings('viewer.loading'),
  'viewerPage': strings('viewer.page'),
};
String webReaderLangTagForTest(AppStrings strings) =>
    strings.locale.toLanguageTag();
