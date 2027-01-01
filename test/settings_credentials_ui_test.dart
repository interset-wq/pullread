import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/ssh_host_keys.dart';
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

  testWidgets('saved credentials show host, kind, usage and can be deleted', (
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
    expect(find.text('git.example.com:8443'), findsOneWidget);
    expect(find.textContaining('HTTPS token'), findsOneWidget);
    expect(find.textContaining('alice'), findsWidgets);
    expect(
      find.textContaining('Not used by local repositories'),
      findsOneWidget,
    );
    expect(find.textContaining('top-secret-token'), findsNothing);

    await tester.ensureVisible(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    expect(find.text('Delete credential'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('git.example.com:8443'), findsNothing);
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

    expect(find.text('git.example.com:8443'), findsOneWidget);
    expect(find.textContaining('bob'), findsWidgets);
    expect(find.textContaining('HTTPS token'), findsOneWidget);
    expect(find.textContaining('new-secret'), findsNothing);
    final saved = await GitCredentialStore.listSaved();
    expect(saved, hasLength(1));
    expect(saved.single.id, 'git.example.com:8443/bob');
    expect(saved.single.secret, 'new-secret');
  });

  testWidgets('can add and delete an SSH key credential', (tester) async {
    const sampleKey = '''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACBfakekeymaterialfakekeymaterialfakekeymaterialfake
-----END OPENSSH PRIVATE KEY-----
''';
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: RepoSettingsPage(prefs: prefs)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add SSH key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add SSH key'));
    await tester.pumpAndSettle();

    // Mainstream platforms use built-in SSH addresses; only Other shows host
    // and username fields.
    await tester.tap(find.byKey(const ValueKey('ssh-platform-github')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('credential-ssh-host-field')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('credential-ssh-port-field')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('credential-ssh-username-field')),
      findsNothing,
    );
    expect(
      find.text('Will be saved as git@ssh.github.com:443'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('ssh-platform-other')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('credential-ssh-host-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('credential-ssh-username-field')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ssh-platform-github')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('credential-ssh-private-key-field')),
      sampleKey,
    );
    await tester.enterText(
      find.byKey(const ValueKey('credential-ssh-passphrase-field')),
      'key-passphrase',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('ssh.github.com:443'), findsOneWidget);
    expect(find.textContaining('SSH key'), findsWidgets);
    expect(find.textContaining('git@'), findsNothing);
    expect(
      find.textContaining('Also applies to github.com and ssh.github.com:443'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Not used by local repositories'),
      findsOneWidget,
    );
    expect(find.textContaining('PRIVATE KEY'), findsNothing);
    expect(find.textContaining('key-passphrase'), findsNothing);

    final saved = await GitCredentialStore.listSaved();
    expect(saved, hasLength(1));
    expect(saved.single.isSsh, isTrue);
    expect(saved.single.id, 'ssh:ssh.github.com:443/git');
    expect(saved.single.host, 'ssh.github.com');
    expect(saved.single.port, 443);
    expect(saved.single.username, 'git');
    expect(saved.single.privateKey, endsWith('\n'));
    expect(saved.single.passphrase, 'key-passphrase');

    await tester.ensureVisible(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete credential'));
    await tester.pumpAndSettle();
    expect(find.textContaining('saved SSH key'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await GitCredentialStore.listSaved(), isEmpty);
  });

  testWidgets('can generate an ed25519 SSH key and copy its public key', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: RepoSettingsPage(prefs: prefs)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add SSH key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add SSH key'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ssh-platform-github')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('credential-ssh-generate-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('credential-ssh-generate-button')),
    );
    await tester.pumpAndSettle();

    final keyField = tester.widget<TextField>(
      find.byKey(const ValueKey('credential-ssh-private-key-field')),
    );
    final generatedPrivateKey = keyField.controller!.text;
    expect(
      generatedPrivateKey,
      startsWith('-----BEGIN OPENSSH PRIVATE KEY-----'),
    );
    expect(isLikelySshPrivateKey(generatedPrivateKey), isTrue);
    expect(
      find.byKey(const ValueKey('ssh-public-key-preview')),
      findsOneWidget,
    );
    final publicKey = tester
        .widget<SelectableText>(
          find.descendant(
            of: find.byKey(const ValueKey('ssh-public-key-preview')),
            matching: find.byType(SelectableText),
          ),
        )
        .data!;
    expect(publicKey, startsWith('ssh-ed25519 '));
    expect(publicKey.split(' '), hasLength(2));

    await tester.ensureVisible(
      find.byKey(const ValueKey('ssh-copy-public-key')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ssh-copy-public-key')));
    await tester.pump();
    expect(
      calls.any(
        (call) =>
            call.method == 'Clipboard.setData' &&
            (call.arguments as Map)['text'] == publicKey,
      ),
      isTrue,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final saved = await GitCredentialStore.listSaved();
    expect(saved, hasLength(1));
    expect(saved.single.isSsh, isTrue);
    expect(saved.single.id, 'ssh:ssh.github.com:443/git');
    expect(saved.single.privateKey, generatedPrivateKey);

    final copySaved = find.byKey(
      const ValueKey('copy-ssh-public-key-ssh:ssh.github.com:443/git'),
    );
    expect(copySaved, findsOneWidget);
    calls.clear();
    await tester.ensureVisible(copySaved);
    await tester.pumpAndSettle();
    await tester.tap(copySaved);
    await tester.pump();
    final clipboardCall = calls.firstWhere(
      (call) => call.method == 'Clipboard.setData',
    );
    expect((clipboardCall.arguments as Map)['text'], publicKey);
  });

  testWidgets('trusted SSH host keys show fingerprints and can be forgotten', (
    tester,
  ) async {
    final key = SshHostKey(
      host: 'github.com',
      algorithm: 'ssh-ed25519',
      rawKey: Uint8List.fromList(List.generate(51, (i) => i)),
    );
    await SshHostKeyStore.rememberAll([key]);
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(home: RepoSettingsPage(prefs: prefs)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Trusted SSH host keys'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Trusted SSH host keys'), findsOneWidget);
    expect(find.text('github.com'), findsOneWidget);
    expect(find.text(key.fingerprint), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Forget host key'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Forget host key'));
    await tester.pumpAndSettle();
    expect(find.text('Forget SSH host key?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await SshHostKeyStore.loadAll(), isEmpty);
    expect(find.text('Trusted SSH host keys'), findsNothing);
  });
}
