import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/ui/settings/repo_settings_page.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
  });

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
  });

  testWidgets('saved credentials show host/username only and can be deleted', (
    tester,
  ) async {
    const credential = GitCredential(
      host: 'git.example.com',
      port: 8443,
      username: 'alice',
      secret: 'top-secret-token',
    );
    await GitCredentialStore.remember(credential, persist: true);
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: RepoSettingsPage(prefs: prefs)));
    await tester.pumpAndSettle();

    expect(find.text('Saved private repository credentials'), findsOneWidget);
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('git.example.com:8443'), findsOneWidget);
    expect(find.textContaining('top-secret-token'), findsNothing);

    await tester.ensureVisible(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    expect(find.text('Delete credential'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('alice'), findsNothing);
    expect(find.text('No saved credentials'), findsOneWidget);
    expect(await GitCredentialStore.listSaved(), isEmpty);
  });

  testWidgets('can add a credential from settings', (tester) async {
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: RepoSettingsPage(prefs: prefs)));
    await tester.pumpAndSettle();
    expect(find.text('No saved credentials'), findsOneWidget);

    await tester.ensureVisible(find.text('Add credential'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add credential'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('credential-host-field')),
      'https://git.example.com/owner/repo',
    );
    await tester.enterText(
      find.byKey(const ValueKey('credential-port-field')),
      '8443',
    );
    await tester.enterText(
      find.byKey(const ValueKey('credential-username-field')),
      'bob',
    );
    await tester.enterText(
      find.byKey(const ValueKey('credential-token-field')),
      'new-secret',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('bob'), findsOneWidget);
    expect(find.text('git.example.com:8443'), findsOneWidget);
    expect(find.textContaining('new-secret'), findsNothing);
    final saved = await GitCredentialStore.listSaved();
    expect(saved, hasLength(1));
    expect(saved.single.id, 'git.example.com:8443/bob');
    expect(saved.single.secret, 'new-secret');
  });
}
