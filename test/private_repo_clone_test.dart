import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/git/sync_service.dart';
import 'package:pullread/src/platforms/git_platform.dart';
import 'package:pullread/src/platforms/repo_info.dart';

/// End-to-end HTTPS-style token authentication against a local smart HTTP Git
/// server (git http-backend) that requires Basic auth.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late Directory work;
  late HttpServer server;
  late String remoteUrl;
  late String httpRoot;

  const username = 'x-access-token';
  const token = 'secret-token-value';
  const credential = GitCredential(
    host: '127.0.0.1',
    username: username,
    secret: token,
  );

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

  Future<void> handleRequest(HttpRequest request) async {
    final expected = 'Basic ${base64Encode(utf8.encode('$username:$token'))}';
    if (request.headers.value(HttpHeaders.authorizationHeader) != expected) {
      request.response.statusCode = HttpStatus.unauthorized;
      request.response.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        'Basic realm="pullread-test"',
      );
      await request.response.close();
      return;
    }
    final body = await request.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    final env = <String, String>{
      ...Platform.environment,
      'GIT_PROJECT_ROOT': httpRoot,
      'GIT_HTTP_EXPORT_ALL': '1',
      'REQUEST_METHOD': request.method,
      'PATH_INFO': request.uri.path,
      'QUERY_STRING': request.uri.query,
      'CONTENT_TYPE': request.headers.contentType?.mimeType ?? '',
      'REMOTE_ADDR': '127.0.0.1',
      'SERVER_PROTOCOL': 'HTTP/1.1',
    };
    final process = await Process.start(
      'git',
      ['http-backend'],
      environment: env,
      includeParentEnvironment: false,
    );
    process.stdin.add(body);
    await process.stdin.close();
    final out = <int>[
      for (final chunk in await process.stdout.toList()) ...chunk,
    ];
    await process.stderr.drain<void>();
    await process.exitCode;

    int findBytes(List<int> haystack, List<int> needle) {
      for (var i = 0; i <= haystack.length - needle.length; i++) {
        var matched = true;
        for (var j = 0; j < needle.length; j++) {
          if (haystack[i + j] != needle[j]) {
            matched = false;
            break;
          }
        }
        if (matched) return i;
      }
      return -1;
    }

    final crlf = findBytes(out, const [13, 10, 13, 10]);
    final lf = crlf < 0 ? findBytes(out, const [10, 10]) : -1;
    final headerEnd = crlf >= 0 ? crlf : lf;
    final sep = crlf >= 0 ? 4 : 2;
    final headerText = latin1.decode(
      headerEnd >= 0 ? out.sublist(0, headerEnd) : out,
    );
    final bodyBytes = headerEnd >= 0 ? out.sublist(headerEnd + sep) : <int>[];
    final headerLines = headerText.split(RegExp(r'\r?\n'));
    var status = HttpStatus.ok;
    for (final line in headerLines) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim();
      final value = line.substring(colon + 1).trim();
      if (name.toLowerCase() == 'status') {
        final code = int.tryParse(value.split(' ').first);
        if (code != null) status = code;
      } else if (name.toLowerCase() != 'content-length') {
        request.response.headers.set(name, value);
      }
    }
    request.response.statusCode = status;
    request.response.add(bodyBytes);
    await request.response.close();
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('pullread-private-git-');
    work = Directory('${temp.path}${Platform.pathSeparator}work')..createSync();
    final bare = Directory('${temp.path}${Platform.pathSeparator}remote.git');
    httpRoot = temp.path;

    await git(['init', '-b', 'main'], work);
    await git(['config', 'user.email', 't@example.com'], work);
    await git(['config', 'user.name', 'tester'], work);
    File('${work.path}${Platform.pathSeparator}note.md')
        .writeAsStringSync('# private note\n');
    await git(['add', '.'], work);
    await git(['commit', '-m', 'first'], work);
    await git(['init', '--bare', bare.path], temp);
    await git(['symbolic-ref', 'HEAD', 'refs/heads/main'], bare);
    await git(['remote', 'add', 'origin', bare.path], work);
    await git(['push', '-u', 'origin', 'main'], work);

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    remoteUrl = 'http://127.0.0.1:${server.port}/remote.git';
    server.listen(handleRequest);
  });

  tearDown(() async {
    await server.close(force: true);
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on Object {
      // Windows file handles may outlive the test briefly.
    }
  });

  RepoInfo repoInfo() => RepoInfo(
    platform: GitPlatform.other,
    owner: 'owner',
    name: 'remote',
    cloneUrl: remoteUrl,
    isPrivate: true,
  );

  test(
    'private clone, branch listing, check and pull require credentials',
    () async {
      final service = GitSyncService();
      final reposRoot = Directory('${temp.path}${Platform.pathSeparator}repos')
        ..createSync();
      final target = '${reposRoot.path}${Platform.pathSeparator}remote';

      await expectLater(
        service.clone(repo: repoInfo(), parentDir: reposRoot),
        throwsA(isA<SyncException>()),
      );
      expect(Directory(target).existsSync(), isFalse);

      await expectLater(
        service.listRemoteBranches(url: remoteUrl),
        throwsA(isA<SyncException>()),
      );

      final branches = await service.listRemoteBranches(
        url: remoteUrl,
        credential: credential,
      );
      expect(branches, ['main']);

      await expectLater(
        service.clone(
          repo: repoInfo(),
          parentDir: reposRoot,
          credential: const GitCredential(
            host: '127.0.0.1',
            username: username,
            secret: 'wrong-token',
          ),
        ),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('Token'),
          ),
        ),
      );
      expect(Directory(target).existsSync(), isFalse);

      final clonedPath = await service.clone(
        repo: repoInfo(),
        parentDir: reposRoot,
        credential: credential,
      );
      expect(
        File('$clonedPath${Platform.pathSeparator}note.md').readAsStringSync(),
        contains('private note'),
      );
      final gitConfig = File(
        '$clonedPath${Platform.pathSeparator}.git'
        '${Platform.pathSeparator}config',
      ).readAsStringSync();
      expect(gitConfig, isNot(contains(token)));
      expect(gitConfig, isNot(contains('$username:')));

      // Add a commit remotely; checkRemote and pull must authenticate again.
      File('${work.path}${Platform.pathSeparator}new.md')
          .writeAsStringSync('# update\n');
      await git(['add', 'new.md'], work);
      await git(['commit', '-m', 'second'], work);
      await git(['push', 'origin', 'main'], work);

      await expectLater(
        service.checkRemote(repoDir: Directory(clonedPath)),
        throwsA(isA<SyncException>()),
      );
      final status = await service.checkRemote(
        repoDir: Directory(clonedPath),
        credential: credential,
      );
      expect(status.behind, 1);
      expect(status.upToDate, isFalse);

      await expectLater(
        service.pull(repoDir: Directory(clonedPath)),
        throwsA(isA<SyncException>()),
      );
      final outcome = await service.pull(
        repoDir: Directory(clonedPath),
        credential: credential,
      );
      expect(outcome.result, PullResult.fastForwarded);
      expect(outcome.changes.map((c) => c.path), contains('new.md'));
      expect(
        File('$clonedPath${Platform.pathSeparator}new.md').existsSync(),
        isTrue,
      );
      final upToDate = await service.checkRemote(
        repoDir: Directory(clonedPath),
        credential: credential,
      );
      expect(upToDate.upToDate, isTrue);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
