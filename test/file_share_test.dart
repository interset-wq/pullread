import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/share/file_share.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  tearDown(() => FileShare.setInvokerForTest(null));

  test('maps file extensions to useful share MIME types', () {
    expect(mimeTypeForName('note.md'), 'text/markdown');
    expect(mimeTypeForName('README.MARKDOWN'), 'text/markdown');
    expect(mimeTypeForName('chat.txt'), 'text/plain');
    expect(mimeTypeForName('main.dart'), 'text/plain');
    expect(mimeTypeForName('notebook.ipynb'), 'application/x-ipynb+json');
    expect(mimeTypeForName('page.html'), 'text/html');
    expect(mimeTypeForName('photo.png'), 'image/png');
    expect(mimeTypeForName('manual.pdf'), 'application/pdf');
    expect(mimeTypeForName('archive.zip'), 'application/zip');
    expect(mimeTypeForName('data.unknown'), 'application/octet-stream');
  });

  test('shares an existing file by its original path and name', () async {
    final temp = Directory.systemTemp.createTempSync('pullread-share-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final source = File(p.join(temp.path, 'note.md'))
      ..writeAsStringSync('# Shared\n');
    ShareParams? captured;
    FileShare.setInvokerForTest((params) async {
      captured = params;
      return const ShareResult('ok', ShareResultStatus.success);
    });

    await FileShare.shareFile(path: source.path, fileName: '笔记.md');

    expect(captured, isNotNull);
    final file = captured!.files!.single;
    expect(file.path, source.path);
    expect(file.name, 'note.md');
    expect(file.mimeType, 'text/markdown');
    expect(captured!.fileNameOverrides, ['笔记.md']);
    expect(captured!.subject, '笔记.md');
    expect(source.existsSync(), isTrue);
  });

  test('rejects missing files with a localized error', () async {
    final missing = p.join(Directory.systemTemp.path, 'missing-share.md');
    await expectLater(
      FileShare.shareFile(path: missing),
      throwsA(
        isA<FileShareException>().having(
          (e) => e.error,
          'error',
          FileShareError.missing,
        ),
      ),
    );
    expect(
      fileShareErrorMessage(
        const FileShareException(FileShareError.missing),
        AppStrings.en,
      ),
      'File no longer exists.',
    );
    expect(
      fileShareErrorMessage(StateError('no app'), AppStrings.zh),
      contains('无法分享文件'),
    );
  });
}
