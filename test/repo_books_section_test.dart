import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    root = Directory.systemTemp.createTempSync('pullread-repo-books-');
    repo = Directory('${root.path}${Platform.pathSeparator}repo')
      ..createSync(recursive: true);
    void write(String relative, String content) {
      final file = File(
        '${repo.path}${Platform.pathSeparator}'
        '${relative.replaceAll('/', Platform.pathSeparator)}',
      );
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    write('index.html', r'''
<script>window.$docsify = { name: 'Repo Book', loadSidebar: true };</script>
''');
    write('_sidebar.md', '- [One](one.md)\n- [Two](two.md)\n');
    write('one.md', '# One\n');
    write('two.md', '# Two\n');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows file handles may outlive the test briefly.
    }
  });

  testWidgets('repo books section is hidden by default and follows setting', (
    tester,
  ) async {
    final prefs = await AppPrefs.load();
    expect(prefs.showRepoBooks, isFalse);
    final detected = BookIndex.refreshFromFiles(
      repo.path,
      NoteScanner().scan(repo.path),
    );
    expect(detected, hasLength(1));

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(0.5)),
          child: RepoPage(repoDir: repo),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();
    expect(BookIndex.read(repo.path), hasLength(1));
    expect(find.text('Books in this repository'), findsNothing);

    await prefs.setShowRepoBooks(true);
    await tester.pump();
    expect(find.text('Books in this repository'), findsOneWidget);
    expect(find.text('Repo Book'), findsWidgets);

    await prefs.setShowRepoBooks(false);
    await tester.pump();
    expect(find.text('Books in this repository'), findsNothing);
  });
}
