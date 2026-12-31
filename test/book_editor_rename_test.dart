import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/ui/books/book_editor_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory parent;
  late Directory repo;

  setUp(() async {
    parent = await Directory.systemTemp.createTemp('pullread-book-editor-');
    repo = Directory('${parent.path}${Platform.pathSeparator}notes')
      ..createSync();
  });

  tearDown(() async {
    if (parent.existsSync()) await parent.delete(recursive: true);
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    final book = UserBook(
      id: 'b1',
      title: 'My Book',
      chapters: const [UserChapter(path: 'a.md', title: 'Alpha')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BookEditorPage(sources: [repo], initialSource: repo, book: book),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('canceling chapter rename keeps the original title', (
    tester,
  ) async {
    await pumpEditor(tester);
    expect(find.text('Alpha'), findsOneWidget);

    await tester.tap(find.byTooltip('Chapter actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Changed',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Changed'), findsNothing);
  });

  testWidgets('confirming chapter rename saves the new title', (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.byTooltip('Chapter actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Changed',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();

    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    expect(
      UserBookStore.read(repo.path).single.chapters.single.title,
      'Changed',
    );
  });
}
