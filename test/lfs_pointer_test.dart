import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/lfs_pointer.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/code_viewer.dart';
import 'package:pullread/src/ui/reader/reader_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Git LFS 指针识别与提示（阅读页正文替换 + 代码查看器横幅）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pointerText =
      'version https://git-lfs.github.com/spec/v1\r\n'
      'oid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daa'
      'a2ecc1da8b3b5c1a\r\n'
      'size 12345\r\n';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('parses LFS pointers with BOM/CRLF and rejects ordinary text', () {
    final pointer = parseLfsPointer('\uFEFF$pointerText');
    expect(pointer, isNotNull);
    expect(
      pointer!.oid,
      'sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daa'
      'a2ecc1da8b3b5c1a',
    );
    expect(pointer.size, 12345);
    expect(isLfsPointer(pointerText), isTrue);

    expect(
      isLfsPointer('# 普通笔记\n\nversion https://git-lfs.github.com/spec/v1'),
      isFalse,
    );
    expect(
      isLfsPointer('version https://example.com/other/spec/v1\nsize 1\n'),
      isFalse,
    );
    // 指针只允许很短；正文里引用版本行再加大量内容不能误判
    expect(
      isLfsPointer('version https://git-lfs.github.com/spec/v1\n${'x' * 3000}'),
      isFalse,
    );
  });

  test('notice markdown carries size and oid', () {
    final notice = lfsPointerNoticeMarkdown(
      parseLfsPointer(pointerText)!,
      strings: AppStrings.zh,
    );
    expect(notice, contains('Git LFS 指针文件'));
    expect(notice, contains('12345 字节'));
    expect(notice, contains('sha256:'));
    expect(notice, contains('git lfs install && git lfs pull'));
  });

  test('ReaderController replaces pointer body with a notice', () async {
    final temp = Directory.systemTemp.createTempSync('lfs-reader-');
    try {
      final repo = Directory('${temp.path}${Platform.pathSeparator}repo')
        ..createSync();
      File('${repo.path}${Platform.pathSeparator}video.md')
          .writeAsStringSync(pointerText);
      final notes = NoteScanner().scan(repo.path);
      final note = notes.firstWhere((n) => n.relativePath == 'video.md');

      final controller = ReaderController(
        note: note,
        repoRoot: repo.path,
        strings: AppStrings.zh,
      );
      final body = await controller.load(normalizeHtml: false);
      expect(controller.lfsPointer, isNotNull);
      expect(controller.lfsPointer!.size, 12345);
      expect(controller.rawSource, startsWith('version https://git-lfs'));
      expect(body, contains('Git LFS 指针文件'));
      expect(body, isNot(contains('oid sha256')));
      expect(controller.toc, isEmpty);
      expect(controller.tags, isEmpty);
    } finally {
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // Windows 句柄占用时忽略
      }
    }
  });

  testWidgets('CodeViewerPage shows a banner for LFS pointer files', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('lfs-code-viewer-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final file = File('${temp.path}${Platform.pathSeparator}large.png')
      ..writeAsStringSync(pointerText);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: CodeViewerPage(path: file.path, fileName: 'large.png'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('lfs-pointer-banner')), findsOneWidget);
    expect(find.textContaining('Git LFS 指针文件'), findsOneWidget);
    expect(find.textContaining('12345 字节'), findsOneWidget);
    expect(
      find.textContaining('git lfs install && git lfs pull'),
      findsOneWidget,
    );
  });
}
