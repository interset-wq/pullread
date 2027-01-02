import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/ui/repo_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 仓库页搜索框的清除按钮：需要有本地化的提示文字，并能清空搜索。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('search clear button exposes a localized tooltip', (
    tester,
  ) async {
    final repo = Directory.systemTemp.createTempSync('repo-search-clear-label');
    addTearDown(() {
      if (repo.existsSync()) repo.deleteSync(recursive: true);
    });
    File('${repo.path}${Platform.pathSeparator}alpha.md')
        .writeAsStringSync('# alpha\n');
    File('${repo.path}${Platform.pathSeparator}beta.md')
        .writeAsStringSync('# beta\n');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: RepoPage(repoDir: repo),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();

    // 没有输入时没有清除按钮
    expect(find.byTooltip('清空'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'alp');
    await tester.pump();
    expect(find.byTooltip('清空'), findsOneWidget);

    await tester.tap(find.byTooltip('清空'));
    await tester.pump();
    expect(find.byTooltip('清空'), findsNothing);
    expect(find.text('beta.md'), findsWidgets);
  });
}
