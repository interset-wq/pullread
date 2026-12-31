import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/reader/reader_nav.dart';

void main() {
  NoteFile note(String rel) => NoteFile(
    relativePath: rel,
    absolutePath: '/repo/$rel',
    modified: DateTime.fromMillisecondsSinceEpoch(0),
    sizeBytes: 0,
  );

  testWidgets('首尾按钮置灰，点击相邻项回调对应笔记', (tester) async {
    final siblings = [note('a.md'), note('b.md')];
    NoteFile? opened;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: ReaderPrevNextNav(
            siblings: siblings,
            index: 0,
            onOpen: (value) => opened = value,
          ),
        ),
      ),
    );

    expect(find.text('已是第一篇'), findsOneWidget);
    expect(find.text('b'), findsOneWidget);

    await tester.tap(find.text('b'));
    expect(opened?.relativePath, 'b.md');

    // 第一篇时上一篇不可点
    final prev = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '已是第一篇'),
    );
    expect(prev.onPressed, isNull);
  });

  testWidgets('labels 覆盖文件名（电子书章节）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: ReaderPrevNextNav(
            siblings: [note('c1.md'), note('c2.md'), note('c3.md')],
            labels: const ['第一章', '第二章', '第三章'],
            index: 1,
            onOpen: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('第三章'), findsOneWidget);
  });
}
