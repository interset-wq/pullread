import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/repo_auth.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/platforms/git_platform.dart';
import 'package:pullread/src/platforms/repo_url.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
  });

  group('credential model', () {
    test('normalizes id and parses it back', () {
      expect(
        credentialId(host: 'GitHub.COM', username: 'alice'),
        'github.com/alice',
      );
      expect(
        credentialId(host: 'git.example.com', port: 8443, username: 'bob'),
        'git.example.com:8443/bob',
      );
      expect(parseCredentialId('github.com/alice'), (
        host: 'github.com',
        port: null,
        username: 'alice',
      ));
      expect(parseCredentialId('git.example.com:8443/bob'), (
        host: 'git.example.com',
        port: 8443,
        username: 'bob',
      ));
      expect(parseCredentialId('bad'), isNull);
    });

    test('resolves default usernames for token hosts', () {
      expect(
        resolveGitUsername(platform: GitPlatform.github, input: ''),
        'x-access-token',
      );
      expect(
        resolveGitUsername(platform: GitPlatform.gitlab, input: ''),
        'oauth2',
      );
      expect(
        resolveGitUsername(platform: GitPlatform.other, input: ''),
        isNull,
      );
      expect(
        resolveGitUsername(platform: GitPlatform.other, input: 'me'),
        'me',
      );
    });

    test('builds credential with non-default port only', () {
      final defaultPort = buildGitCredential(
        url: 'https://github.com/owner/repo.git',
        platform: GitPlatform.github,
        secret: ' tok ',
      )!;
      expect(defaultPort.host, 'github.com');
      expect(defaultPort.port, isNull);
      expect(defaultPort.username, 'x-access-token');
      expect(defaultPort.secret, 'tok');

      final customPort = buildGitCredential(
        url: 'http://127.0.0.1:8080/owner/repo.git',
        platform: GitPlatform.other,
        username: 'alice',
        secret: 'secret',
      )!;
      expect(customPort.port, 8080);
      expect(customPort.id, '127.0.0.1:8080/alice');

      expect(
        buildGitCredential(
          url: 'https://git.example.com/owner/repo.git',
          platform: GitPlatform.other,
          secret: 'secret',
        ),
        isNull,
        reason: 'self-hosted hosts need an explicit username',
      );
    });

    test('toString never exposes the secret', () {
      const credential = GitCredential(
        host: 'github.com',
        username: 'alice',
        secret: 'super-secret-token',
      );
      expect(credential.toString(), isNot(contains('super-secret-token')));
    });

    test('strips embedded URL userinfo and detects it', () {
      const url = 'https://user:token@github.com/owner/repo.git';
      expect(urlHasUserInfo(url), isTrue);
      expect(stripUrlUserInfo(url), 'https://github.com/owner/repo.git');
      expect(urlHasUserInfo('https://github.com/owner/repo.git'), isFalse);
    });
  });

  group('credential store', () {
    late MemoryCredentialBackend backend;

    setUp(() {
      backend = MemoryCredentialBackend();
      GitCredentialStore.setBackendForTest(backend);
    });

    const credential = GitCredential(
      host: 'github.com',
      username: 'x-access-token',
      secret: 'ghp_secret',
    );

    test('persists, lists and looks up credentials', () async {
      await GitCredentialStore.remember(credential, persist: true);
      expect(await GitCredentialStore.listSaved(), hasLength(1));
      expect(
        (await GitCredentialStore.lookup(credential.id))?.secret,
        'ghp_secret',
      );

      // New process: memory is cleared, secure storage still has the credential.
      GitCredentialStore.clearMemory();
      expect(
        (await GitCredentialStore.lookup(credential.id))?.secret,
        'ghp_secret',
      );

      final found = await GitCredentialStore.lookupForUrl(
        url: 'https://github.com/owner/repo.git',
        platform: GitPlatform.github,
      );
      expect(found?.id, credential.id);
    });

    test('persist false keeps only a session credential', () async {
      await GitCredentialStore.remember(credential, persist: false);
      expect(await GitCredentialStore.listSaved(), isEmpty);
      expect(await GitCredentialStore.lookup(credential.id), isNotNull);
      GitCredentialStore.clearMemory();
      expect(await GitCredentialStore.lookup(credential.id), isNull);
    });

    test('delete removes both memory and saved copies', () async {
      await GitCredentialStore.remember(credential, persist: true);
      await GitCredentialStore.delete(credential.id);
      expect(GitCredentialStore.lookup(credential.id), completion(isNull));
      expect(GitCredentialStore.listSaved(), completion(isEmpty));
      expect(backend.values, isNotEmpty);
    });

    test(
      'persist false removes an older saved secret for the same id',
      () async {
        await GitCredentialStore.remember(credential, persist: true);
        const updated = GitCredential(
          host: 'github.com',
          username: 'x-access-token',
          secret: 'new_secret',
        );
        await GitCredentialStore.remember(updated, persist: false);
        expect(await GitCredentialStore.listSaved(), isEmpty);
        expect(
          (await GitCredentialStore.lookup(credential.id))?.secret,
          'new_secret',
        );
      },
    );
  });

  test('repo meta stores only the credential id, never the secret', () async {
    final root = Directory.systemTemp.createTempSync('pullread-meta-cred-');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final repo = Directory('${root.path}${Platform.pathSeparator}repo')
      ..createSync();
    RepoMeta.writeClone(
      repo.path,
      url: 'https://github.com/owner/repo.git',
      branch: 'main',
      credentialId: 'github.com/x-access-token',
    );
    final meta = RepoMeta.read(repo.path);
    expect(meta?.credentialId, 'github.com/x-access-token');
    final metaFile = File(
      '${root.path}${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}repo.json',
    );
    final text = metaFile.readAsStringSync();
    expect(text, isNot(contains('ghp_')));

    final backend = MemoryCredentialBackend();
    GitCredentialStore.setBackendForTest(backend);
    await GitCredentialStore.remember(
      const GitCredential(
        host: 'github.com',
        username: 'x-access-token',
        secret: 'ghp_secret',
      ),
      persist: true,
    );
    final resolved = await credentialForRepo(repo.path);
    expect(resolved?.secret, 'ghp_secret');
  });

  test(
    'credentialForRepo falls back to URL-matched saved credential',
    () async {
      final root = Directory.systemTemp.createTempSync(
        'pullread-meta-cred-fallback-',
      );
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final repo = Directory('${root.path}${Platform.pathSeparator}repo')
        ..createSync();
      RepoMeta.writeClone(
        repo.path,
        url: 'https://github.com/owner/private-repo.git',
        branch: 'main',
      );
      final backend = MemoryCredentialBackend();
      GitCredentialStore.setBackendForTest(backend);
      await GitCredentialStore.remember(
        const GitCredential(
          host: 'github.com',
          username: 'x-access-token',
          secret: 'ghp_secret',
        ),
        persist: true,
      );

      final resolved = await credentialForRepo(repo.path);
      expect(resolved?.secret, 'ghp_secret');
    },
  );

  test('friendly auth errors mention tokens and redact URL credentials', () {
    final auth = GitSyncService.friendlyErrorMessage(
      'authentication required',
      usedCredential: true,
      strings: AppStrings.zh,
    );
    expect(auth, contains('Token'));
    expect(auth, contains('无法访问仓库'));

    final notFound = GitSyncService.friendlyErrorMessage(
      'repository not found',
      usedCredential: true,
      strings: AppStrings.zh,
    );
    expect(notFound, contains('无权访问'));

    final redacted = GitSyncService.friendlyErrorMessage(
      'weird https://user:secret@example.com/repo.git',
    );
    expect(redacted, isNot(contains('secret')));
    expect(redacted, contains('<redacted>'));
  });
}
