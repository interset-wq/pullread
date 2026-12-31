import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/collection_picker_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory repo;

  setUp(() {
    root = Directory.systemTemp.createTempSync('collection-picker-');
    repo = Directory(p.join(root.path, 'notes'))..createSync(recursive: true);
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on Object {
      // Windows 句柄占用时忽略
    }
  });

  testWidgets('creates a collection and toggles existing membership', (
    tester,
  ) async {
    RepoMeta.addToCollection(repo.path, '读书会', 'other.md', title: 'Other');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCollectionPickerSheet(
                context,
                repoRoot: repo.path,
                relativePath: 'a.md',
                title: '当前文章',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('加入合集'), findsOneWidget);
    expect(find.text('读书会'), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' 研究 ');
    await tester.tap(find.byTooltip('创建合集'));
    await tester.pump();
    expect(RepoMeta.isInCollection(repo.path, '研究', 'a.md'), isTrue);
    expect(find.text('研究'), findsOneWidget);

    await tester.tap(find.text('读书会'));
    await tester.pump();
    expect(RepoMeta.isInCollection(repo.path, '读书会', 'a.md'), isTrue);

    await tester.tap(find.text('读书会'));
    await tester.pump();
    expect(RepoMeta.isInCollection(repo.path, '读书会', 'a.md'), isFalse);
  });
}
