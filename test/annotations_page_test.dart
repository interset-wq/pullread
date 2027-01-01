import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/annotations/annotation.dart';
import 'package:pullread/src/annotations/annotation_store.dart';
import 'package:pullread/src/ui/annotations_page.dart';
import 'package:pullread/src/ui/reader/annotation_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repoA;
  late Directory repoB;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('annotations-ui-');
    repoA = Directory(p.join(root.path, 'notes-a'))
      ..createSync(recursive: true);
    repoB = Directory(p.join(root.path, 'notes-b'))
      ..createSync(recursive: true);
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  Annotation sample({
    required String id,
    required String path,
    required String quote,
    String note = '',
    String? heading,
    AnnotationColor color = AnnotationColor.yellow,
    DateTime? updatedAt,
  }) {
    final stamp = updatedAt ?? DateTime(2026, 12, 19, 10);
    return Annotation(
      id: id,
      relativePath: path,
      quote: quote,
      prefix: '前文',
      suffix: '后文',
      blockPath: const [2, 0],
      startOffset: 0,
      endOffset: quote.length,
      endBlockPath: const [2, 0],
      endBlockOffset: quote.length,
      heading: heading,
      headingIndex: heading == null ? null : 1,
      fraction: 0.35,
      note: note,
      color: color,
      createdAt: stamp,
      updatedAt: stamp,
    );
  }

  testWidgets('global annotations page groups by source and deletes', (
    tester,
  ) async {
    AnnotationStore.add(
      repoA.path,
      sample(
        id: 'a1',
        path: 'docs/readme.md',
        quote: '长期保存的阅读价值',
        note: '值得反复看',
        heading: '第一章',
        color: AnnotationColor.blue,
      ),
    );
    AnnotationStore.add(
      repoB.path,
      sample(
        id: 'b1',
        path: 'other.md',
        quote: '另一来源的高亮',
        updatedAt: DateTime(2026, 12, 20, 9),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: AnnotationsPage(
          sources: [
            AnnotationSource(name: 'notes-a', root: repoA),
            AnnotationSource(name: 'notes-b', root: repoB),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('批注（2）'), findsOneWidget);
    expect(find.text('notes-a'), findsOneWidget);
    expect(find.text('notes-b'), findsOneWidget);
    expect(find.text('长期保存的阅读价值'), findsOneWidget);
    expect(find.text('值得反复看'), findsOneWidget);
    expect(find.textContaining('docs/readme.md'), findsOneWidget);
    expect(find.text('另一来源的高亮'), findsOneWidget);

    await tester.tap(find.byTooltip('导出全部批注'));
    await tester.pumpAndSettle();
    expect(find.text('导出批注 · 2 条'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除批注').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('批注（1）'), findsOneWidget);
    expect(find.text('长期保存的阅读价值'), findsNothing);
    expect(AnnotationStore.read(repoA.path), isEmpty);
    expect(AnnotationStore.read(repoB.path), hasLength(1));
  });

  testWidgets('annotations page filters by text and keeps export complete', (
    tester,
  ) async {
    AnnotationStore.add(
      repoA.path,
      sample(
        id: 'a1',
        path: 'docs/guides.md',
        quote: 'Flutter 状态管理',
        note: '离线笔记',
        heading: '移动开发',
      ),
    );
    AnnotationStore.add(
      repoB.path,
      sample(
        id: 'b1',
        path: 'kitchen.md',
        quote: 'Cooking recipe',
        note: 'weekend menu',
        updatedAt: DateTime(2026, 12, 20, 9),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: AnnotationsPage(
          sources: [
            AnnotationSource(name: 'notes-a', root: repoA),
            AnnotationSource(name: 'notes-b', root: repoB),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Flutter 状态管理'), findsOneWidget);
    expect(find.text('Cooking recipe'), findsOneWidget);

    final field = find.byKey(const ValueKey('annotations-search-field'));
    await tester.enterText(field, 'flutter');
    await tester.pump();
    expect(find.text('Flutter 状态管理'), findsOneWidget);
    expect(find.text('Cooking recipe'), findsNothing);
    expect(find.text('notes-b'), findsNothing);
    expect(find.text('显示 1 / 2 条'), findsOneWidget);

    // Terms match across quote/note/heading/path/source with AND semantics.
    await tester.enterText(field, '离线 移动开发');
    await tester.pump();
    expect(find.text('Flutter 状态管理'), findsOneWidget);
    await tester.enterText(field, 'notes-b weekend');
    await tester.pump();
    expect(find.text('Cooking recipe'), findsOneWidget);
    expect(find.text('Flutter 状态管理'), findsNothing);

    // Export still includes every annotation, not only the filtered matches.
    await tester.tap(find.byTooltip('导出全部批注'));
    await tester.pumpAndSettle();
    expect(find.text('导出批注 · 2 条'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.enterText(field, '不存在的关键词');
    await tester.pump();
    expect(find.text('没有匹配的批注'), findsOneWidget);
    expect(find.text('显示 0 / 2 条'), findsOneWidget);
    expect(find.text('Flutter 状态管理'), findsNothing);

    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    expect(find.text('Flutter 状态管理'), findsOneWidget);
    expect(find.text('Cooking recipe'), findsOneWidget);
    expect(find.textContaining('/ 2 条'), findsNothing);
  });

  testWidgets('annotation editor and detail sheets return user action', (
    tester,
  ) async {
    AnnotationEditResult? edited;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () async {
                    edited = await showAnnotationEditorSheet(
                      context,
                      quote: '选中的原文',
                      initialNote: '旧笔记',
                      initialColor: AnnotationColor.yellow,
                    );
                  },
                  child: const Text('打开编辑器'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开编辑器'));
    await tester.pumpAndSettle();
    expect(find.text('选中的原文'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新的笔记');
    await tester.tap(find.bySemanticsLabel('蓝色高亮'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(edited?.note, '新的笔记');
    expect(edited?.color, AnnotationColor.blue);

    final annotation = sample(
      id: 'a1',
      path: 'docs/readme.md',
      quote: '已保存的引文',
      note: '已保存的笔记',
      color: AnnotationColor.green,
    );
    AnnotationDetailAction? action;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                action = await showAnnotationDetailSheet(
                  context,
                  annotation: annotation,
                );
              },
              child: const Text('打开详情'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开详情'));
    await tester.pumpAndSettle();
    expect(find.text('已保存的引文'), findsOneWidget);
    expect(find.text('已保存的笔记'), findsOneWidget);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(action, AnnotationDetailAction.edit);
  });

  testWidgets('note annotations sheet edits/deletes in place', (tester) async {
    AnnotationStore.add(
      repoA.path,
      sample(id: 'a1', path: 'docs/readme.md', quote: '本文高亮', note: '原有笔记'),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showNoteAnnotationsSheet(
                context,
                repoRoot: repoA.path,
                noteRelativePath: 'docs/readme.md',
                onGo: (_) {},
              ),
              child: const Text('打开本文批注'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开本文批注'));
    await tester.pumpAndSettle();
    expect(find.text('本文批注 · 1'), findsOneWidget);
    expect(find.text('本文高亮'), findsOneWidget);

    await tester.tap(find.byTooltip('删除批注'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(AnnotationStore.read(repoA.path), isEmpty);
    expect(find.textContaining('长按选中正文'), findsOneWidget);
  });

  testWidgets('annotations page handles empty source without crashing', (
    tester,
  ) async {
    final emptyRepo = Directory.systemTemp.createTempSync('ann-empty-');
    addTearDown(() {
      if (emptyRepo.existsSync()) emptyRepo.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: AnnotationsPage(
          sources: [AnnotationSource(name: 'empty', root: emptyRepo)],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No annotations yet'), findsOneWidget);
  });
}
