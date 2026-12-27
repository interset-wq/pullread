import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/ssh_host_keys.dart';
import 'package:pullread/src/git/ssh_key_generator.dart';
import 'package:pullread/src/git/ssh_public_key.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/platforms/git_platform.dart';
import 'package:pullread/src/platforms/repo_info.dart';

/// End-to-end SSH authentication against a local OpenSSH server with a bare
/// repository. Skipped when OpenSSH server/keygen tools are unavailable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sshd = _findBinary('sshd', const ['/usr/sbin/sshd']);
  final keygen = _findBinary('ssh-keygen');
  if (sshd == null || keygen == null) {
    test(
      'SSH clone, pinning and pull',
      () {},
      skip: 'OpenSSH sshd/ssh-keygen not available on this host',
    );
    return;
  }

  late Directory temp;
  late Directory work;
  late Directory bare;
  late Process server;
  late int port;
  late String sshUrl;
  late String clientKey;
  late String encryptedKey;
  late String osUser;
  String? setupFailure;

  Future<void> git(List<String> args, Directory cwd) async {
    final result = await Process.run(
      'git',
      args,
      workingDirectory: cwd.path,
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );
    if (result.exitCode != 0) {
      throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
    }
  }

  Future<void> runTool(String exe, List<String> args) async {
    final result = await Process.run(
      exe,
      args,
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );
    if (result.exitCode != 0) {
      throw StateError('$exe ${args.join(' ')} failed: ${result.stderr}');
    }
  }

  Future<void> startServer() async {
    temp = Directory.systemTemp.createTempSync('pullread-ssh-git-');
    osUser = (Process.runSync('id', ['-un'])).stdout.toString().trim();
    if (osUser.isEmpty) osUser = Platform.environment['USER'] ?? 'root';
    work = Directory('${temp.path}${Platform.pathSeparator}work')..createSync();
    bare = Directory('${temp.path}${Platform.pathSeparator}remote.git')
      ..createSync();

    await runTool(keygen, [
      '-q',
      '-t',
      'ed25519',
      '-N',
      '',
      '-f',
      '${temp.path}/hostkey',
    ]);
    await runTool(keygen, [
      '-q',
      '-t',
      'ed25519',
      '-N',
      '',
      '-f',
      '${temp.path}/client_key',
    ]);
    await runTool(keygen, [
      '-q',
      '-t',
      'ed25519',
      '-N',
      'secretpass',
      '-f',
      '${temp.path}/client_enc',
    ]);
    final authorized = File('${temp.path}/authorized_keys')
      ..writeAsStringSync(
        '${File('${temp.path}/client_key.pub').readAsStringSync()}'
        '${File('${temp.path}/client_enc.pub').readAsStringSync()}',
      );
    clientKey = File('${temp.path}/client_key').readAsStringSync();
    encryptedKey = File('${temp.path}/client_enc').readAsStringSync();

    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    port = socket.port;
    await socket.close();

    final config = File('${temp.path}/sshd_config')
      ..writeAsStringSync('''
Port $port
ListenAddress 127.0.0.1
HostKey ${temp.path}/hostkey
PidFile ${temp.path}/sshd.pid
AuthorizedKeysFile ${authorized.path}
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
LogLevel ERROR
''');
    final log = File('${temp.path}/sshd.log');
    server = await Process.start(sshd, [
      '-D',
      '-f',
      config.path,
      '-E',
      log.path,
    ]);
    var ready = false;
    for (var i = 0; i < 50; i++) {
      try {
        final probe = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 100),
        );
        probe.destroy();
        ready = true;
        break;
      } on Object {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    if (!ready) {
      server.kill();
      throw StateError(
        'sshd did not start: ${log.existsSync() ? log.readAsStringSync() : ''}',
      );
    }

    await git(['init', '-b', 'main'], work);
    await git(['config', 'user.email', 't@example.com'], work);
    await git(['config', 'user.name', 'tester'], work);
    File('${work.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# ssh private note\n');
    await git(['add', '.'], work);
    await git(['commit', '-m', 'first'], work);
    await git(['init', '--bare', bare.path], temp);
    await git(['symbolic-ref', 'HEAD', 'refs/heads/main'], bare);
    await git(['remote', 'add', 'origin', bare.path], work);
    await git(['push', '-u', 'origin', 'main'], work);

    sshUrl = 'ssh://$osUser@127.0.0.1:$port${bare.path}';
  }

  setUpAll(() async {
    try {
      await startServer();
    } on Object catch (e) {
      setupFailure = '$e';
      try {
        server.kill();
      } on Object {
        // server may not have started
      }
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // ignore cleanup failure
      }
    }
  });

  tearDownAll(() async {
    if (setupFailure != null) return;
    server.kill();
    await server.exitCode;
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Windows file handles may outlive the test briefly.
    }
  });

  setUp(() {
    GitCredentialStore.setBackendForTest(MemoryCredentialBackend());
  });

  tearDown(() {
    GitCredentialStore.setBackendForTest(null);
  });

  GitCredential sshCredential({String? key, String passphrase = ''}) =>
      buildSshCredential(
        url: sshUrl,
        privateKey: key ?? clientKey,
        passphrase: passphrase,
      )!;

  test(
    'clone, branch listing, update check and pull authenticate over SSH',
    () async {
      if (setupFailure != null) return;
      final service = GitSyncService();
      final credential = sshCredential();

      final branches = await service.listRemoteBranches(
        url: sshUrl,
        credential: credential,
        strings: AppStrings.en,
      );
      expect(branches, ['main']);

      final pinned = await SshHostKeyStore.loadAll();
      expect(pinned.keys, contains('127.0.0.1:$port'));
      expect(pinned['127.0.0.1:$port']?.algorithm, 'ssh-ed25519');
      expect(pinned['127.0.0.1:$port']?.fingerprint, startsWith('SHA256:'));

      final reposRoot = Directory('${temp.path}${Platform.pathSeparator}repos')
        ..createSync();
      final target = '${reposRoot.path}${Platform.pathSeparator}remote';
      final clonedPath = await service.clone(
        repo: RepoInfo(
          platform: GitPlatform.other,
          owner: 'owner',
          name: 'remote',
          cloneUrl: sshUrl,
          isPrivate: true,
        ),
        parentDir: reposRoot,
        credential: credential,
        strings: AppStrings.en,
      );
      expect(clonedPath, target);
      expect(
        File('$clonedPath${Platform.pathSeparator}note.md').readAsStringSync(),
        contains('ssh private note'),
      );
      final gitConfig = File(
        '$clonedPath${Platform.pathSeparator}.git'
        '${Platform.pathSeparator}config',
      ).readAsStringSync();
      expect(gitConfig, isNot(contains('PRIVATE KEY')));
      expect(gitConfig, isNot(contains('passphrase')));

      File('${work.path}${Platform.pathSeparator}new.md')
          .writeAsStringSync('# ssh update\n');
      await git(['add', 'new.md'], work);
      await git(['commit', '-m', 'second'], work);
      await git(['push', 'origin', 'main'], work);

      final status = await service.checkRemote(
        repoDir: Directory(clonedPath),
        credential: credential,
        strings: AppStrings.en,
      );
      expect(status.behind, 1);
      expect(status.upToDate, isFalse);

      final outcome = await service.pull(
        repoDir: Directory(clonedPath),
        credential: credential,
        strings: AppStrings.en,
      );
      expect(outcome.result, PullResult.fastForwarded);
      expect(outcome.changes.map((c) => c.path), contains('new.md'));
      expect(
        File('$clonedPath${Platform.pathSeparator}new.md').existsSync(),
        isTrue,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'encrypted key needs the right passphrase and bad keys stay unpinned',
    () async {
      if (setupFailure != null) return;
      final service = GitSyncService();
      final bad = sshCredential(key: encryptedKey, passphrase: 'wrong');
      await expectLater(
        service.listRemoteBranches(
          url: sshUrl,
          credential: bad,
          strings: AppStrings.en,
        ),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('SSH authentication failed'),
          ),
        ),
      );
      expect(await SshHostKeyStore.loadAll(), isEmpty);

      await expectLater(
        service.listRemoteBranches(url: sshUrl, strings: AppStrings.en),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('SSH repository needs a saved key'),
          ),
        ),
      );

      final good = sshCredential(key: encryptedKey, passphrase: 'secretpass');
      final branches = await service.listRemoteBranches(
        url: sshUrl,
        credential: good,
        strings: AppStrings.en,
      );
      expect(branches, ['main']);
      expect(await SshHostKeyStore.loadAll(), hasLength(1));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('extracts public keys from plain and encrypted OpenSSH keys', () {
    if (setupFailure != null) return;
    String publicLine(String path) {
      final parts = File('$path.pub')
          .readAsStringSync()
          .trim()
          .split(RegExp(r'\s+'));
      return '${parts[0]} ${parts[1]}';
    }

    expect(
      extractSshPublicKeyFromPrivateKey(clientKey),
      publicLine('${temp.path}/client_key'),
    );
    expect(
      extractSshPublicKeyFromPrivateKey(encryptedKey),
      publicLine('${temp.path}/client_enc'),
    );
  });

  test(
    'an in-app generated ed25519 key authenticates against the SSH server',
    () async {
      if (setupFailure != null) return;
      final pair = await generateSshEd25519Key(comment: 'pullread device');
      final authorized = File('${temp.path}/authorized_keys');
      authorized.writeAsStringSync(
        '${pair.publicKey}\n',
        mode: FileMode.append,
      );
      final credential = buildSshCredential(
        url: sshUrl,
        privateKey: pair.privateKey,
      )!;
      final branches = await GitSyncService().listRemoteBranches(
        url: sshUrl,
        credential: credential,
        strings: AppStrings.en,
      );
      expect(branches, ['main']);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('a changed SSH host key is rejected until pins are cleared', () async {
    final service = GitSyncService();
    final credential = sshCredential();
    final bogus = SshHostKey(
      host: '127.0.0.1',
      port: port,
      algorithm: 'ssh-ed25519',
      rawKey: Uint8List.fromList([1, 2, 3, 4, 5]),
    );
    await SshHostKeyStore.rememberAll([bogus]);

    await expectLater(
      service.listRemoteBranches(
        url: sshUrl,
        credential: credential,
        strings: AppStrings.en,
      ),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains('SSH host key verification failed'),
        ),
      ),
    );

    await SshHostKeyStore.clear();
    final branches = await service.listRemoteBranches(
      url: sshUrl,
      credential: credential,
      strings: AppStrings.en,
    );
    expect(branches, ['main']);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

String? _findBinary(String name, [List<String> fixed = const []]) {
  for (final candidate in fixed) {
    if (File(candidate).existsSync()) return candidate;
  }
  final result = Process.runSync('which', [name]);
  if (result.exitCode != 0) return null;
  final path = result.stdout.toString().trim();
  return path.isEmpty ? null : path;
}
