import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/ssh_host_keys.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/platforms/git_platform.dart';
import 'package:pullread/src/platforms/repo_url.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
  });

  group('SSH URL normalisation', () {
    test('normalises SCP-like and git+ssh addresses', () {
      expect(
        normalizeGitUrl('git@github.com:owner/notes.git'),
        'ssh://git@github.com/owner/notes.git',
      );
      expect(
        normalizeGitUrl('git@gitcode.com:owner/notes'),
        'ssh://git@gitcode.com/owner/notes',
      );
      expect(
        normalizeGitUrl('git+ssh://git@example.com/owner/notes.git'),
        'ssh://git@example.com/owner/notes.git',
      );
      expect(
        normalizeGitUrl('https://github.com/owner/notes.git'),
        'https://github.com/owner/notes.git',
      );
      expect(normalizeGitUrl('owner/notes'), 'owner/notes');
    });

    test('detects SSH addresses and parses host, port and username', () {
      for (final url in [
        'git@github.com:owner/notes.git',
        'ssh://git@github.com/owner/notes.git',
        'git+ssh://git@github.com/owner/notes.git',
      ]) {
        expect(isSshUrl(url), isTrue, reason: url);
      }
      expect(isSshUrl('https://github.com/owner/notes.git'), isFalse);
      expect(isSshUrl('owner/notes'), isFalse);

      expect(parseSshUrl('ssh://git@example.com:2222/owner/notes.git'), (
        host: 'example.com',
        port: 2222,
        username: 'git',
        path: '/owner/notes.git',
      ));
      expect(parseSshUrl('ssh://git@example.com:22/owner/notes')?.port, isNull);
      expect(parseSshUrl('https://example.com/owner/notes'), isNull);
    });

    test('parses SCP-style repo names with the existing safety rules', () {
      expect(parseRepoUrl('git@github.com:owner/notes.git'), (
        owner: 'owner',
        name: 'notes',
      ));
      expect(parseRepoUrl('ssh://git@gitlab.com/group/sub/notes.git'), (
        owner: 'sub',
        name: 'notes',
      ));
      expect(parseRepoUrl('git@github.com:owner/.meta'), isNull);
    });

    test('allows an SSH username but forbids embedded passwords', () {
      expect(urlHasUserInfo('ssh://git@github.com/owner/notes.git'), isFalse);
      expect(urlHasUserInfo('git@github.com:owner/notes.git'), isFalse);
      expect(
        urlHasUserInfo('ssh://git:secret@github.com/owner/notes.git'),
        isTrue,
      );
      expect(urlHasUserInfo('https://github.com/owner/notes.git'), isFalse);
      expect(
        stripUrlUserInfo('ssh://git@github.com/owner/notes.git'),
        'ssh://git@github.com/owner/notes.git',
      );
      expect(
        stripUrlUserInfo('ssh://git:secret@github.com/owner/notes.git'),
        'ssh://git@github.com/owner/notes.git',
      );
      expect(
        stripUrlUserInfo('git@github.com:owner/notes.git'),
        'ssh://git@github.com/owner/notes.git',
      );
      expect(
        stripUrlUserInfo('https://user:token@github.com/owner/notes.git'),
        'https://github.com/owner/notes.git',
      );
    });
  });

  group('SSH credentials', () {
    const sampleKey = '''
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACBfakekeymaterialfakekeymaterialfakekeymaterialfake
-----END OPENSSH PRIVATE KEY-----
''';

    test('validates and builds an SSH credential from a URL', () {
      expect(isLikelySshPrivateKey(sampleKey), isTrue);
      expect(isLikelySshPrivateKey('not a key'), isFalse);
      expect(
        isLikelySshPrivateKey(
          '-----BEGIN PUBLIC KEY-----\nAAAA\n-----END PUBLIC KEY-----',
        ),
        isFalse,
      );

      final credential = buildSshCredential(
        url: 'git@github.com:owner/notes.git',
        privateKey: sampleKey,
        passphrase: 'secret',
      )!;
      expect(credential.isSsh, isTrue);
      expect(credential.kind, GitCredentialKind.ssh);
      expect(credential.host, 'github.com');
      expect(credential.port, isNull);
      expect(credential.username, 'git');
      expect(credential.passphrase, 'secret');
      expect(credential.id, 'ssh:github.com/git');
      expect(credential.privateKey, endsWith('\n'));

      final custom = buildSshCredential(
        url: 'ssh://alice@git.example.com:2200/owner/notes.git',
        privateKey: sampleKey,
      )!;
      expect(custom.username, 'alice');
      expect(custom.port, 2200);
      expect(custom.id, 'ssh:git.example.com:2200/alice');

      expect(
        buildSshCredential(
          url: 'https://github.com/o/r.git',
          privateKey: sampleKey,
        ),
        isNull,
      );
      expect(
        buildSshCredential(url: 'git@github.com:o/r.git', privateKey: 'bad'),
        isNull,
      );
    });

    test('toString never exposes the private key or passphrase', () {
      final credential = buildSshCredential(
        url: 'git@github.com:owner/notes.git',
        privateKey: sampleKey,
        passphrase: 'super-secret-passphrase',
      )!;
      final text = credential.toString();
      expect(text, isNot(contains('PRIVATE KEY')));
      expect(text, isNot(contains('super-secret-passphrase')));
      expect(text, contains('<redacted>'));
    });

    test(
      'GitHub SSH keys work for both github.com and ssh.github.com:443',
      () async {
        final backend = MemoryCredentialBackend();
        GitCredentialStore.setBackendForTest(backend);
        final builtIn = buildSshCredential(
          url: 'ssh://git@ssh.github.com:443/owner/notes.git',
          privateKey: sampleKey,
        )!;
        await GitCredentialStore.remember(builtIn, persist: true);
        expect(builtIn.id, 'ssh:ssh.github.com:443/git');

        final standard = await GitCredentialStore.lookupForUrl(
          url: 'git@github.com:owner/notes.git',
          platform: GitPlatform.github,
        );
        expect(standard?.id, builtIn.id);

        GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
        final legacy = buildSshCredential(
          url: 'git@github.com:owner/notes.git',
          privateKey: sampleKey,
        )!;
        await GitCredentialStore.remember(legacy, persist: true);
        final mapped = await GitCredentialStore.lookupForUrl(
          url: 'ssh://git@ssh.github.com:443/owner/notes.git',
          platform: GitPlatform.github,
        );
        expect(mapped?.id, legacy.id);
      },
    );

    test(
      'lookupForUrl uses the only saved token for a self-hosted host',
      () async {
        final backend = MemoryCredentialBackend();
        GitCredentialStore.setBackendForTest(backend);
        const token = GitCredential(
          host: 'git.example.com',
          port: 8443,
          username: 'bob',
          secret: 'secret',
        );
        await GitCredentialStore.remember(token, persist: true);
        final found = await GitCredentialStore.lookupForUrl(
          url: 'https://git.example.com:8443/team/notes.git',
          platform: GitPlatform.other,
        );
        expect(found?.id, 'git.example.com:8443/bob');
      },
    );

    test('persists SSH credentials separately from HTTPS tokens', () async {
      final backend = MemoryCredentialBackend();
      GitCredentialStore.setBackendForTest(backend);
      final ssh = buildSshCredential(
        url: 'git@github.com:owner/notes.git',
        privateKey: sampleKey,
        passphrase: 'pw',
      )!;
      const token = GitCredential(
        host: 'github.com',
        username: 'git',
        secret: 'ghp_token',
      );
      expect(token.id, 'github.com/git');
      expect(ssh.id, isNot(token.id));

      await GitCredentialStore.remember(ssh, persist: true);
      await GitCredentialStore.remember(token, persist: true);
      expect(await GitCredentialStore.listSaved(), hasLength(2));

      GitCredentialStore.clearMemory();
      final loadedSsh = await GitCredentialStore.lookup(ssh.id);
      expect(loadedSsh?.isSsh, isTrue);
      expect(loadedSsh?.privateKey, endsWith('\n'));
      expect(loadedSsh?.passphrase, 'pw');
      final loadedToken = await GitCredentialStore.lookup(token.id);
      expect(loadedToken?.isSsh, isFalse);
      expect(loadedToken?.secret, 'ghp_token');

      final byUrl = await GitCredentialStore.lookupForUrl(
        url: 'git@github.com:owner/notes.git',
        platform: GitPlatform.github,
      );
      expect(byUrl?.id, ssh.id);
      expect(
        backend.values.values.any((v) => v.contains('PRIVATE KEY')),
        isTrue,
        reason: 'the private key belongs only in secure storage',
      );
    });
  });

  group('SSH host key pinning', () {
    test('fingerprint is stable and host key maps round-trip', () {
      final a = SshHostKey(
        host: 'GitHub.com',
        algorithm: 'ssh-ed25519',
        rawKey: Uint8List.fromList(List.generate(51, (i) => i)),
      );
      final b = SshHostKey(
        host: 'github.com',
        algorithm: 'ssh-ed25519',
        rawKey: Uint8List.fromList(List.generate(51, (i) => i)),
      );
      final other = SshHostKey(
        host: 'github.com',
        algorithm: 'ssh-ed25519',
        rawKey: Uint8List.fromList(List.generate(51, (i) => i + 1)),
      );
      expect(a.id, 'github.com');
      expect(a.displayHost, 'GitHub.com');
      expect(a.matches(b), isTrue);
      expect(a.matches(other), isFalse);
      expect(a.fingerprint, startsWith('SHA256:'));
      expect(a.fingerprint, isNot(contains('=')));

      final decoded = SshHostKey.decodeMap(SshHostKey.encodeMap({a.id: a}));
      expect(decoded[a.id]?.matches(a), isTrue);
      expect(decoded[a.id]?.fingerprint, a.fingerprint);
    });

    test('store remembers, deletes and clears pins', () async {
      final backend = MemoryCredentialBackend();
      GitCredentialStore.setBackendForTest(backend);
      final key = SshHostKey(
        host: 'example.com',
        port: 2222,
        algorithm: 'ssh-ed25519',
        rawKey: Uint8List.fromList([1, 2, 3, 4]),
      );
      await SshHostKeyStore.rememberAll([key]);
      expect((await SshHostKeyStore.loadAll())[key.id]?.matches(key), isTrue);

      final next = SshHostKey(
        host: key.host,
        port: key.port,
        algorithm: key.algorithm,
        rawKey: Uint8List.fromList([5, 6, 7, 8]),
      );
      await SshHostKeyStore.rememberAll([next]);
      expect((await SshHostKeyStore.loadAll())[key.id]?.matches(next), isTrue);

      await SshHostKeyStore.delete(key.id);
      expect(await SshHostKeyStore.loadAll(), isEmpty);

      await SshHostKeyStore.rememberAll([key]);
      expect(backend.values.values.join(), contains('ssh-ed25519'));
      await SshHostKeyStore.clear();
      expect(await SshHostKeyStore.loadAll(), isEmpty);
    });
  });

  test('SSH errors map to actionable localized messages', () {
    final auth = GitSyncService.friendlyErrorMessage(
      'failed to authenticate SSH session: publickey',
      usedCredential: true,
      ssh: true,
      strings: AppStrings.en,
    );
    expect(auth, contains('SSH authentication failed'));

    final noKey = GitSyncService.friendlyErrorMessage(
      'authentication required but no callback set',
      ssh: true,
      strings: AppStrings.en,
    );
    expect(noKey, contains('this SSH repository needs a saved key'));

    final mismatch = GitSyncService.friendlyErrorMessage(
      'Exception: __pullread_ssh_host_key_mismatch__github.com:2222|SHA256:abc',
      usedCredential: true,
      ssh: true,
      strings: AppStrings.en,
    );
    expect(
      mismatch,
      contains('SSH host key verification failed for github.com:2222'),
    );
    expect(mismatch, contains('SHA256:abc'));
  });
}
