import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:git2dart/git2dart.dart' hide GitCredential;

import '../i18n/app_strings.dart';
import '../platforms/repo_info.dart';
import '../platforms/repo_url.dart';
import '../review/change_review.dart';
import 'git_credentials.dart';
import 'repo_meta.dart';
import 'ssh_host_key_verifier.dart';
import 'ssh_host_keys.dart';

export '../review/change_review.dart' show RepoChange, ChangeKind;

/// Local repository sync service: wraps git2dart clone / pull / fetch.
/// Supports public repositories anonymously and private HTTPS repositories with
/// token-based credentials supplied per operation (never stored by the service).
/// All Git operations run in background isolates so large repositories do not
/// block the UI.
class GitSyncService {
  /// 克隆 [repo] 到 [parentDir] 下的同名目录。
  ///
  /// libgit2 不支持浅克隆，大仓库耗时较长；已在后台 isolate 执行，
  /// UI 不阻塞（系统通知与首页横幅展示进度，支持取消）。
  ///
  /// 超时/失败必须留下干净状态：早期实现用 `Isolate.run(...).timeout()`，
  /// Future 超时后 isolate 仍在写文件、半成品目录残留，用户重试只会得到
  /// 「本地目录已存在」。这里改为可 kill 的 isolate，结束后清理目标目录。
  ///
  /// [onProgress] 在对象传输阶段被回调（对象数/字节）；[cancelToken.cancel()]
  /// 后下一条进度消息到达时即终止克隆并清理目录（传输是阻塞原生调用，
  /// 取消只能借下一次进度回调生效）。
  /// 按目录记录在途的「优雅终止清理」：取消/超时后孤儿 isolate 仍会在
  /// 原生侧把克隆跑完，目录要等 isolate 退出才能删。
  static final Map<String, Future<void>> _gracefulCleanups = {};

  /// 大仓库在慢网络下仍可能持续传输：进度消息按事件重置的闲置超时放宽到
  /// 10 分钟，只要仍在推进就不会被误判超时。
  static const idleTimeout = Duration(minutes: 10);

  /// 仅 fetch 的远端检查没有进度事件，使用独立的 5 分钟上限。
  static const remoteCheckTimeout = Duration(minutes: 5);

  Future<String> clone({
    required RepoInfo repo,
    required Directory parentDir,
    GitCredential? credential,
    void Function(CloneProgress progress)? onProgress,
    CloneCancelToken? cancelToken,
    AppStrings strings = AppStrings.en,
  }) async {
    final targetPath = '${parentDir.path}${Platform.pathSeparator}${repo.name}';
    // 安全护栏：仓库名必须是单级、非隐藏目录名，目标必须严格位于 repos
    // 根下一层。尾斜杠 URL 曾经解析出空名字，使 targetPath == repos 根，
    // 随后 _prepareTarget 会递归删除所有仓库和 .meta。
    if (!isSafeRepoName(repo.name) ||
        !isDirectChildPath(parentDir.path, targetPath)) {
      throw SyncException(strings('sync.error.invalidRepoName'));
    }
    // 上一次被取消/超时的克隆若还在原生代码里跑，等它退出并清理完目录，
    // 否则重试会在半成品/已完成目录上误报「本地目录已存在」
    await waitForCleanup(targetPath);
    _prepareTarget(targetPath, parentDir: parentDir.path, strings: strings);
    final url = stripUrlUserInfo(repo.cloneUrl);
    final auth = _credentialArgs(credential);
    final knownHosts = SshHostKey.encodeMap(await SshHostKeyStore.loadAll());
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_cloneEntry, <Object?>[
      url,
      targetPath,
      port.sendPort,
      auth,
      strings.locale.languageCode,
      knownHosts,
    ]);
    var ok = false;
    // true = 克隆 isolate 可能正停在 libgit2 原生代码里（传输进行中），
    // 不能用 immediate kill 打断，否则进程崩溃（app 直接退出）
    var inNative = false;
    try {
      // 进度消息为 [0, received, total, bytes]；成功消息 [1, 新固定的主机密钥]；
      // 失败为错误字符串
      await for (final msg in port.timeout(idleTimeout)) {
        if (msg is List && msg.isNotEmpty && msg[0] == 0) {
          onProgress?.call(
            CloneProgress(
              receivedObjects: msg[1] as int,
              totalObjects: msg[2] as int,
              receivedBytes: msg[3] as int,
            ),
          );
          if (cancelToken?.isCancelled ?? false) {
            inNative = true;
            throw const SyncException('已取消克隆');
          }
          continue;
        }
        if (msg is String) {
          throw SyncException(msg);
        }
        if (msg is List && msg.isNotEmpty && msg[0] == 1) {
          final newKeys = SshHostKey.decodeMap(msg.length > 1 ? msg[1] : null);
          await SshHostKeyStore.rememberAll(newKeys.values);
          ok = true;
          break;
        }
        ok = true;
        break;
      }
      if (!ok) throw SyncException(strings('sync.error.cloneInterrupted'));
      return targetPath;
    } on TimeoutException {
      // 超时同样发生在原生克隆阻塞期间，走优雅终止
      inNative = true;
      throw SyncException(strings('sync.error.cloneTimeout'));
    } on SyncException {
      rethrow;
    } on Object catch (e) {
      throw SyncException(
        strings('sync.error.cloneFailed', args: {'error': e}),
      );
    } finally {
      port.close();
      if (!ok) {
        if (inNative) {
          // 优雅终止：kill 请求推迟到 isolate 下次响应事件时生效
          // （原生克隆自然返回后），目录清理等 isolate 真正退出后再做，
          // 避免与仍在写盘的克隆抢文件句柄。登记在案供重试方等待。
          final cleanup = _shutdownGracefully(isolate, targetPath);
          _gracefulCleanups[targetPath] = cleanup;
          unawaited(cleanup);
        } else {
          isolate.kill(priority: Isolate.immediate);
          // 被杀掉的 isolate 可能还占着文件句柄（Windows 尤甚），重试几次
          await _removeDir(targetPath);
        }
      }
    }
  }

  /// 等待 [targetPath] 上一次被取消/超时克隆的孤儿 isolate 退出并清理完目录。
  ///
  /// 传输期间 isolate 停在 libgit2 原生代码里，`Isolate.immediate` 会打断
  /// 原生执行并崩溃进程（用户点取消后 app 直接退出就是这个原因）；
  /// 这里先挂退出监听、再发 `beforeNextEvent` 的 kill 请求兜底（若克隆
  /// 永久卡死也能最终终止），等 isolate 真正退出后清理半成品目录。
  static Future<void> _shutdownGracefully(Isolate isolate, String path) async {
    final exited = Completer<void>();
    final exitPort = RawReceivePort((_) => exited.complete());
    try {
      isolate.addOnExitListener(exitPort.sendPort);
      isolate.kill(priority: Isolate.beforeNextEvent);
      await exited.future;
    } finally {
      exitPort.close();
    }
    await _removeDir(path);
  }

  /// 等待某目录上一次被取消/超时克隆的孤儿 isolate 退出并完成目录清理。
  ///
  /// UI 在取消克隆后调用它再刷新仓库列表，避免展示半成品目录；
  /// 重试克隆也会在开始前隐式等待。
  static Future<void> waitForCleanup(String targetPath) async {
    final prev = _gracefulCleanups.remove(targetPath);
    if (prev != null) {
      try {
        await prev;
      } on Object {
        // 清理失败（句柄占用等）：下次 clone 的 _prepareTarget 还会兜底
      }
    }
  }

  /// isolate 入口：克隆结果经 port 回传（成功 [1, 新主机密钥]，
  /// 失败为错误字符串）。原生异常对象不能跨 isolate 发送，统一转字符串。
  static void _cloneEntry(List<Object?> args) {
    final url = args[0] as String;
    final path = args[1] as String;
    final send = args[2] as SendPort;
    final auth = args.length > 3 ? args[3] : null;
    final strings = AppStrings.forLanguageCode(
      args.length > 4 ? args[4] as String? : null,
    );
    final knownHosts = args.length > 5 ? args[5] : null;
    final ssh = isSshUrl(url)
        ? SshHostKeyVerifier.forUrl(url, known: knownHosts)
        : null;
    try {
      _cloneAt(url, path, send, auth, ssh);
      send.send(<Object?>[1, ssh?.observedJson ?? const <String, Object?>{}]);
    } on Object catch (e) {
      send.send(
        friendlyErrorMessage(
          '$e',
          usedCredential: auth != null,
          ssh: isSshUrl(url),
          strings: strings,
        ),
      );
    }
  }

  static Map<String, Object?>? _credentialArgs(GitCredential? credential) {
    if (credential == null) return null;
    return <String, Object?>{
      'kind': credential.kind.name,
      'username': credential.username,
      if (credential.isSsh) ...{
        'privateKey': credential.privateKey,
        'passphrase': credential.passphrase,
      } else
        'secret': credential.secret,
    };
  }

  static bool _isSshAuth(Object? auth) =>
      auth is Map && auth['kind'] == GitCredentialKind.ssh.name;

  static Credentials? _credentialsFromArgs(Object? auth) {
    if (auth is! Map) return null;
    final username = auth['username'];
    if (username is! String || username.isEmpty) return null;
    if (auth['kind'] == GitCredentialKind.ssh.name) {
      final privateKey = auth['privateKey'];
      if (privateKey is! String || privateKey.isEmpty) return null;
      final passphrase = auth['passphrase'];
      return KeypairFromMemory(
        username: username,
        pubKey: '',
        privateKey: privateKey,
        passPhrase: passphrase is String ? passphrase : '',
      );
    }
    final secret = auth['secret'];
    if (secret is! String || secret.isEmpty) return null;
    return UserPass(username: username, password: secret);
  }

  static SshHostKeyVerifier? _sshVerifierForUrl(
    String url,
    Object? knownHosts,
  ) => isSshUrl(url) ? SshHostKeyVerifier.forUrl(url, known: knownHosts) : null;

  static bool _repoUrlIsSsh(String path) {
    final url = RepoMeta.read(path)?.url;
    return url != null && isSshUrl(url);
  }

  /// 把 libgit2 的英文错误换成用户能看懂、可行动的中文提示。
  ///
  /// 常见情况：空仓库（远端 HEAD 指向尚未存在的分支）、私有仓库/认证失败、
  /// 地址不受支持、DNS/网络/证书错误、设备空间不足。无法识别时保留原文并
  /// 限制长度，避免原始堆栈刷屏。
  static String friendlyErrorMessage(
    String raw, {
    bool usedCredential = false,
    bool ssh = false,
    AppStrings strings = AppStrings.en,
  }) {
    var text = raw.trim();
    text = text.replaceFirst(RegExp(r'^(?:Exception: |Bad state: )'), '');
    // Never echo embedded URL credentials (for example legacy pasted URLs).
    text = text.replaceAllMapped(
      RegExp(r'([a-zA-Z][a-zA-Z0-9+.-]*://)([^/\s@]+)@'),
      (match) => '${match.group(1)}<redacted>@',
    );
    if (text.isEmpty) return strings('sync.error.empty');
    final hostKeyMismatch = RegExp('$sshHostKeyMismatchMarker(\\S+)\\|(\\S+)')
        .firstMatch(text);
    if (hostKeyMismatch != null) {
      return strings(
        'sync.error.sshHostKeyChanged',
        args: {
          'host': hostKeyMismatch.group(1) ?? '',
          'fingerprint': hostKeyMismatch.group(2) ?? '',
        },
      );
    }
    final lower = text.toLowerCase();
    if (lower.contains("reference 'refs/heads/") &&
        lower.contains('not found')) {
      return strings('sync.error.repoEmpty');
    }
    if (lower.contains('no space left on device') ||
        lower.contains('disk full') ||
        lower.contains('not enough space')) {
      return strings('sync.error.noSpace');
    }
    if (lower.contains('unsupported url') ||
        lower.contains('unsupported protocol') ||
        lower.contains('invalid url') ||
        lower.contains('invalid repository')) {
      return strings('sync.error.unsupportedUrl');
    }
    if (lower.contains('host key') || lower.contains('hostkey')) {
      return strings(
        'sync.error.sshHostKeyChanged',
        args: {'host': '', 'fingerprint': 'unknown'},
      );
    }
    if (lower.contains('authentication') ||
        lower.contains('authorization') ||
        lower.contains('authenticate') ||
        lower.contains('incorrect credentials') ||
        lower.contains('invalid credential') ||
        lower.contains('publickey') ||
        lower.contains('private key') ||
        lower.contains('could not read username') ||
        lower.contains('could not read password') ||
        lower.contains('permission denied') ||
        lower.contains('access denied') ||
        lower.contains('401') ||
        lower.contains('403')) {
      return strings(
        usedCredential
            ? (ssh
                  ? 'sync.error.authWithSshKey'
                  : 'sync.error.authWithCredential')
            : (ssh ? 'sync.error.sshAuth' : 'sync.error.auth'),
      );
    }
    if (lower.contains('repository not found') ||
        lower.contains('does not exist') ||
        lower.contains('404')) {
      return strings(
        usedCredential
            ? (ssh
                  ? 'sync.error.notFoundWithSshKey'
                  : 'sync.error.notFoundWithCredential')
            : (ssh ? 'sync.error.notFoundSsh' : 'sync.error.notFound'),
      );
    }
    if (lower.contains('could not read refs')) {
      return strings(ssh ? 'sync.error.readRefsSsh' : 'sync.error.readRefs');
    }
    if (lower.contains('failed to resolve address') ||
        lower.contains('could not resolve') ||
        lower.contains('unable to connect') ||
        lower.contains('failed to connect') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection timed out') ||
        lower.contains('operation timed out') ||
        lower.contains('timed out') ||
        lower.contains('early eof') ||
        lower.contains('broken pipe') ||
        lower.contains('ssl') ||
        lower.contains('tls') ||
        lower.contains('certificate') ||
        lower.contains('git_error_net') ||
        lower.contains('network')) {
      return strings('sync.error.network');
    }
    if (lower.contains('could not find repository') ||
        lower.contains('not a git repository') ||
        lower.contains('failed to resolve path')) {
      return strings('sync.error.openLocal');
    }
    return text.length > 300 ? '${text.substring(0, 300)}…' : text;
  }

  /// 克隆到本地并检出远端 HEAD。
  ///
  /// 刻意不传 `checkoutBranch`：调用方对默认分支只能靠猜（以前猜 `main`，
  /// 猜错——比如默认分支是 `master` 的仓库——libgit2 会报
  /// `GIT_ERROR_REFERENCE`，随后整仓删掉重克隆，大仓库等于下载两遍）。
  /// 不指定分支时 libgit2 直接检出远端 HEAD，一次到位。
  static void _cloneAt(
    String url,
    String path,
    SendPort send,
    Object? auth,
    SshHostKeyVerifier? ssh,
  ) {
    final callbacks = Callbacks(
      credentials: _credentialsFromArgs(auth),
      certificateCheck: ssh?.check,
      transferProgress: (stats) => send.send(<Object?>[
        0,
        stats.receivedObjects,
        stats.totalObjects,
        stats.receivedBytes,
      ]),
    );
    try {
      final r = Repository.clone(
        url: url,
        localPath: path,
        callbacks: callbacks,
      );
      r.free();
    } on Object {
      if (ssh?.mismatch != null) ssh!.throwMismatch();
      rethrow;
    }
  }

  /// 列出远端仓库的分支名（升序，不含 `HEAD`），用于克隆前选择分支。
  ///
  /// 仅做一次 `ls-remote`：在系统临时目录建一个匿名 bare 仓库，添加临时
  /// remote 后连接远端读取引用，结束立即清理临时目录；不写入用户仓库。
  /// 不在这里猜默认分支——调用方拿到列表后让用户选择，或留空跟随远端 HEAD。
  Future<List<String>> listRemoteBranches({
    required String url,
    GitCredential? credential,
    AppStrings strings = AppStrings.en,
  }) async {
    if (url.trim().isEmpty) {
      throw SyncException(strings('sync.error.emptyUrl'));
    }
    final normalizedUrl = stripUrlUserInfo(url.trim());
    final auth = _credentialArgs(credential);
    final knownHosts = SshHostKey.encodeMap(await SshHostKeyStore.loadAll());
    try {
      final raw = await Isolate.run(
        () => _listRemoteBranchesAt(normalizedUrl, auth, knownHosts),
      ).timeout(const Duration(seconds: 30));
      final result = raw;
      final newKeys = SshHostKey.decodeMap(
        result.length > 1 ? result[1] : null,
      );
      await SshHostKeyStore.rememberAll(newKeys.values);
      final branches = result.isNotEmpty ? result[0] : null;
      return branches is List
          ? branches.whereType<String>().toList()
          : const <String>[];
    } on TimeoutException {
      throw SyncException(strings('sync.error.remoteBranchesTimeout'));
    } on SyncException {
      rethrow;
    } on Object catch (e) {
      final message = friendlyErrorMessage(
        '$e',
        usedCredential: credential != null,
        ssh: isSshUrl(normalizedUrl),
        strings: strings,
      );
      throw SyncException(
        strings('sync.error.remoteBranchesFailed', args: {'message': message}),
      );
    }
  }

  static List<Object?> _listRemoteBranchesAt(
    String url,
    Object? auth,
    Object? knownHosts,
  ) {
    final ssh = _sshVerifierForUrl(url, knownHosts);
    final temp = Directory.systemTemp.createTempSync('pullread-remote-refs-');
    try {
      final repo = Repository.init(path: temp.path, bare: true);
      try {
        final remote = Remote.create(repo: repo, name: 'origin', url: url);
        try {
          final names = <String>{};
          try {
            for (final ref in remote.ls(
              callbacks: Callbacks(
                credentials: _credentialsFromArgs(auth),
                certificateCheck: ssh?.check,
              ),
            )) {
              if (!ref.name.startsWith('refs/heads/')) continue;
              final short = ref.name.substring('refs/heads/'.length);
              // 符号引用/非法分支名不作为可选项
              if (short.isEmpty ||
                  short == 'HEAD' ||
                  !isSafeBranchName(short)) {
                continue;
              }
              names.add(short);
            }
          } on Object {
            if (ssh?.mismatch != null) ssh!.throwMismatch();
            rethrow;
          }
          final sorted = names.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          return <Object?>[
            sorted,
            ssh?.observedJson ?? const <String, Object?>{},
          ];
        } finally {
          remote.free();
        }
      } finally {
        repo.free();
      }
    } finally {
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } on Object {
        // 临时目录清理失败不影响结果
      }
    }
  }

  /// 读取本地仓库当前分支名（克隆后写 meta 用；读不到返回 null）。
  /// Reads the configured `origin` fetch URL, or an empty string when the
  /// repository or remote cannot be read.
  static String readRemoteUrl(String repoPath) {
    try {
      final repo = Repository.open(repoPath);
      try {
        final remote = Remote.lookup(repo: repo, name: 'origin');
        try {
          return remote.url;
        } finally {
          remote.free();
        }
      } finally {
        repo.free();
      }
    } on Object {
      return '';
    }
  }

  /// Updates the local `origin` fetch URL in `.git/config` without fetching or
  /// touching working-tree files. Only local configuration is changed.
  static void setRemoteUrl({required Directory repoDir, required String url}) {
    final normalized = normalizeGitUrl(url);
    if (normalized.isEmpty) {
      throw ArgumentError.value(url, 'url');
    }
    final repo = Repository.open(repoDir.path);
    try {
      if (Remote.list(repo).contains('origin')) {
        Remote.setUrl(repo: repo, remote: 'origin', url: normalized);
      } else {
        final remote = Remote.create(
          repo: repo,
          name: 'origin',
          url: normalized,
        );
        remote.free();
      }
    } finally {
      repo.free();
    }
  }

  static String? readHeadBranch(String repoPath) {
    try {
      final repo = Repository.open(repoPath);
      try {
        final head = repo.head;
        final name = head.name;
        head.free();
        return name.replaceFirst('refs/heads/', '');
      } finally {
        repo.free();
      }
    } on Object {
      return null;
    }
  }

  /// 列出本地可切换的分支（读取本地 `refs/remotes/origin/*`，克隆/pull 时
  /// 已经拿到全部远端分支引用，因此离线也能列出）。
  ///
  /// 返回的 [RepoBranches.current] 是当前 HEAD 分支；切换分支不会联网，
  /// 只是检出对应提交——需要新提交时再点同步。
  Future<RepoBranches> listBranches({
    required Directory repoDir,
    AppStrings strings = AppStrings.en,
  }) async {
    final path = repoDir.path;
    try {
      return await Isolate.run(() {
        try {
          return _listBranchesAt(path);
        } catch (e) {
          // 原生错误对象不能跨 isolate 发送，统一转普通异常
          throw Exception('$e');
        }
      }).timeout(const Duration(minutes: 2));
    } on TimeoutException {
      throw SyncException(strings('sync.error.localBranchesTimeout'));
    } on SyncException {
      rethrow;
    } on Object catch (e) {
      throw SyncException(friendlyErrorMessage('$e', strings: strings));
    }
  }

  static RepoBranches _listBranchesAt(String path) {
    final r = Repository.open(path);
    try {
      final names = <String>{};
      for (final b in Branch.list(repo: r, type: GitBranch.remote)) {
        try {
          final full = b.name;
          if (!full.startsWith('origin/')) continue;
          final short = full.substring('origin/'.length);
          // origin/HEAD 是符号引用，不是可检出的分支
          if (short.isEmpty || short == 'HEAD' || short.endsWith('/HEAD')) {
            continue;
          }
          names.add(short);
        } finally {
          b.free();
        }
      }
      String? current;
      try {
        current = _currentBranch(r);
      } on Object {
        // 空仓库/HEAD 异常时仍可列出远端分支
      }
      if (current != null && current.isNotEmpty) names.add(current);
      final sorted = names.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return RepoBranches(current: current, branches: sorted);
    } finally {
      r.free();
    }
  }

  /// 切换到 [branch]（只读切换，不做任何本地提交）。
  ///
  /// 本地分支不存在时从 `refs/remotes/origin/<branch>` 建一个并设置
  /// upstream；已存在则直接检出（可能落后于远端，需再同步）。仓库内容
  /// 由应用独占读取、不允许编辑，故用 force checkout 覆盖工作区。
  Future<void> switchBranch({
    required Directory repoDir,
    required String branch,
    AppStrings strings = AppStrings.en,
  }) async {
    final name = branch.trim();
    if (!isSafeBranchName(name)) {
      throw SyncException(strings('sync.error.invalidBranch'));
    }
    final path = repoDir.path;
    final languageCode = strings.locale.languageCode;
    try {
      await Isolate.run(() {
        try {
          _switchBranchAt(path, name, AppStrings.forLanguageCode(languageCode));
        } on Object catch (e) {
          // 原生错误对象不能跨 isolate 发送，统一转普通异常
          throw Exception('$e');
        }
      }).timeout(const Duration(minutes: 2));
    } on TimeoutException {
      throw SyncException(strings('sync.error.switchTimeout'));
    } on Object catch (e) {
      final message = friendlyErrorMessage('$e', strings: strings);
      throw SyncException(
        strings('sync.error.switchFailed', args: {'message': message}),
      );
    }
  }

  /// 分支名护栏：拒绝空名、路径穿越、控制字符和 git 不接受的前缀。
  static bool isSafeBranchName(String name) {
    if (name.isEmpty || name.length > 200) return false;
    if (name.startsWith('/') || name.endsWith('/')) return false;
    if (name.startsWith('-') || name.contains('..') || name.contains('//')) {
      return false;
    }
    if (name.contains(RegExp(r'[\s\\~^:?*\x00-\x1f]'))) return false;
    return !name.endsWith('.lock');
  }

  static void _switchBranchAt(String path, String branch, AppStrings strings) {
    final r = Repository.open(path);
    try {
      final current = _currentBranch(r);
      if (current == branch) return;

      Branch? local;
      try {
        local = Branch.lookup(repo: r, name: branch);
      } on Object {
        local = null;
      }
      if (local == null) {
        final remoteName = 'origin/$branch';
        Branch remote;
        try {
          remote = Branch.lookup(
            repo: r,
            name: remoteName,
            type: GitBranch.remote,
          );
        } on Object {
          throw SyncException(
            strings('sync.error.branchNoRemote', args: {'branch': branch}),
          );
        }
        final commit = Commit.lookup(repo: r, oid: remote.target);
        try {
          local = Branch.create(repo: r, name: branch, target: commit);
          local.setUpstream(remoteName);
        } finally {
          commit.free();
          remote.free();
        }
      }
      try {
        Checkout.reference(
          repo: r,
          name: 'refs/heads/$branch',
          strategy: const {GitCheckout.force, GitCheckout.recreateMissing},
        );
        r.setHead('refs/heads/$branch');
        // Checkout 只更新工作区，不清理「新分支里不存在」的旧文件；
        // reset --hard 让索引与工作区都对齐新 HEAD（仓库只读，无用户改动）。
        _checkoutHead(r);
      } finally {
        local.free();
      }
    } finally {
      r.free();
    }
  }

  /// 目标目录预检：有效仓库 → 报「已存在」；上次异常留下的半成品 → 清掉。
  ///
  /// 删除前再次校验目标必须是 [parentDir] 的直接子目录、且目录名安全：
  /// 即使调用方传错参数，也绝不递归删除 repos 根、`.meta` 或文档根。
  static void _prepareTarget(
    String path, {
    required String parentDir,
    required AppStrings strings,
  }) {
    if (!isDirectChildPath(parentDir, path) ||
        !isSafeRepoName(pathBaseName(path))) {
      throw SyncException(
        strings('sync.error.refuseClean', args: {'path': path}),
      );
    }
    final dir = Directory(path);
    if (!dir.existsSync()) return;
    try {
      final r = Repository.open(path);
      r.free();
      throw SyncException(
        strings('sync.error.localExists', args: {'path': path}),
      );
    } on SyncException {
      rethrow;
    } on Object {
      // 打不开说明不是完整仓库（多为上次克隆被打断的残留）
      try {
        dir.deleteSync(recursive: true);
      } on Object {
        // 下面统一报错
      }
      if (dir.existsSync()) {
        throw SyncException(
          strings('sync.error.cleanFailed', args: {'path': path}),
        );
      }
    }
  }

  static Future<void> _removeDir(String path) async {
    for (var i = 0; i < 4; i++) {
      final dir = Directory(path);
      if (!dir.existsSync()) return;
      try {
        dir.deleteSync(recursive: true);
      } on Object {
        // 句柄未释放：稍等再试
      }
      if (!dir.existsSync()) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// 远端状态：fetch 之后统计本地落后多少个提交，**不移动本地分支**。
  ///
  /// 供仓库页「检查远端更新」使用：先告诉用户有多少新内容，再决定是否 pull。
  Future<RemoteStatus> checkRemote({
    required Directory repoDir,
    GitCredential? credential,
    AppStrings strings = AppStrings.en,
  }) async {
    final path = repoDir.path;
    final auth = _credentialArgs(credential);
    final sshHint = (credential?.isSsh ?? false) || _repoUrlIsSsh(path);
    final knownHosts = SshHostKey.encodeMap(await SshHostKeyStore.loadAll());
    try {
      final raw = await Isolate.run(() {
        try {
          return _checkAt(path, auth, knownHosts);
        } catch (e) {
          // 原生错误对象不能跨 isolate 发送，统一转普通异常
          throw Exception('$e');
        }
      }).timeout(remoteCheckTimeout);
      final result = raw;
      final newKeys = SshHostKey.decodeMap(result['sshHostKeys']);
      await SshHostKeyStore.rememberAll(newKeys.values);
      return RemoteStatus(
        behind: result['behind'] is int ? result['behind'] as int : 0,
        upToDate: result['upToDate'] == true,
        diverged: result['diverged'] == true,
      );
    } on TimeoutException {
      throw SyncException(strings('sync.error.checkTimeout'));
    } on SyncException {
      rethrow;
    } on Object catch (e) {
      throw SyncException(
        friendlyErrorMessage(
          '$e',
          usedCredential: credential != null,
          ssh: sshHint,
          strings: strings,
        ),
      );
    }
  }

  static Map<String, Object?> _checkAt(
    String path,
    Object? auth,
    Object? knownHosts,
  ) {
    final r = Repository.open(path);
    try {
      final remote = Remote.lookup(repo: r, name: 'origin');
      final ssh = _sshVerifierForUrl(remote.url, knownHosts);
      try {
        remote.fetch(
          callbacks: Callbacks(
            credentials: _credentialsFromArgs(auth),
            certificateCheck: ssh?.check,
          ),
        );
      } on Object {
        if (ssh?.mismatch != null) ssh!.throwMismatch();
        rethrow;
      } finally {
        remote.free();
      }
      final observed = ssh?.observedJson ?? const <String, Object?>{};
      final branch = _currentBranch(r);
      final remoteOid = Reference.nameToId(
        repo: r,
        refName: 'refs/remotes/origin/$branch',
      );
      final head = r.head;
      final localOid = head.target;
      head.free();
      if (remoteOid.sha == localOid.sha) {
        return {
          'behind': 0,
          'upToDate': true,
          'diverged': false,
          'sshHostKeys': observed,
        };
      }
      // 从远端头出发、排除本地头可达的提交 → 正是本地没有的新提交
      final walker = RevWalk(r)
        ..push(remoteOid)
        ..hide(localOid);
      final behind = walker.walk(limit: 101).length;
      // 反向走一遍：本地有而远端没有的提交数 > 0 说明历史已分叉
      // （通常是远端改写了提交记录），此时 pull 必然无法 fast-forward
      var diverged = false;
      if (behind > 0) {
        final ahead = RevWalk(r)
          ..push(localOid)
          ..hide(remoteOid);
        diverged = ahead.walk(limit: 1).isNotEmpty;
      }
      return {
        'behind': behind,
        'upToDate': behind == 0,
        'diverged': diverged,
        'sshHostKeys': observed,
      };
    } finally {
      r.free();
    }
  }

  /// 拉取远端最新提交并 fast-forward 到本地分支（后台 isolate 执行）。
  ///
  /// 只处理 fast-forward 场景：本地有独立提交或产生冲突时抛出
  /// [SyncException]，由上层 UI 决定如何提示——绝不做破坏性操作。
  /// 成功 fast-forward 时同时返回本次变更的文件清单（相对仓库根、
  /// `/` 分隔），供「更新后的阅读感知」打标。
  /// [onProgress] 在对象传输阶段回调（对象数/已传输字节）；拉取不可安全
  /// 取消（fetch 是阻塞原生调用，kill 可能留下半截 packfile），所以只做进度。
  Future<PullOutcome> pull({
    required Directory repoDir,
    GitCredential? credential,
    void Function(CloneProgress progress)? onProgress,
    AppStrings strings = AppStrings.en,
  }) async {
    final path = repoDir.path;
    final port = ReceivePort();
    final auth = _credentialArgs(credential);
    final knownHosts = SshHostKey.encodeMap(await SshHostKeyStore.loadAll());
    await Isolate.spawn(_pullEntry, <Object?>[
      path,
      port.sendPort,
      auth,
      strings.locale.languageCode,
      knownHosts,
    ]);
    try {
      // 消息协议：进度 [0, received, total, bytes]；
      // 成功 [1, 'ff'|'same', [[路径, 新增?], …]]；
      // 失败 [2, 文案, 是否分叉]
      await for (final msg in port.timeout(idleTimeout)) {
        if (msg is! List || msg.isEmpty) continue;
        switch (msg[0]) {
          case 0:
            onProgress?.call(
              CloneProgress(
                receivedObjects: msg[1] as int,
                totalObjects: msg[2] as int,
                receivedBytes: msg[3] as int,
              ),
            );
          case 1:
            final rawChanges = (msg[2] as List?) ?? const [];
            final changes = <RepoChange>[];
            for (final raw in rawChanges) {
              final parsed = RepoChange.fromJson(raw);
              if (parsed != null) changes.add(parsed);
            }
            final newKeys = SshHostKey.decodeMap(
              msg.length > 5 ? msg[5] : null,
            );
            await SshHostKeyStore.rememberAll(newKeys.values);
            return PullOutcome(
              msg[1] == 'ff' ? PullResult.fastForwarded : PullResult.upToDate,
              changes: changes,
              fromCommit: msg.length > 3 ? msg[3] as String? : null,
              toCommit: msg.length > 4 ? msg[4] as String? : null,
            );
          case 2:
            throw SyncException(msg[1] as String, diverged: msg[2] == true);
        }
      }
      throw SyncException(strings('sync.error.pullInterrupted'));
    } on TimeoutException {
      throw SyncException(strings('sync.error.pullTimeout'));
    } finally {
      port.close();
      // 超时/异常不 kill：打断正在写的 packfile 风险大于收益，
      // 让 isolate 自然结束（与改造前 Isolate.run().timeout() 的行为一致）
    }
  }

  static void _pullEntry(List<Object?> args) {
    final path = args[0] as String;
    final send = args[1] as SendPort;
    final auth = args.length > 2 ? args[2] : null;
    final strings = AppStrings.forLanguageCode(
      args.length > 3 ? args[3] as String? : null,
    );
    final knownHosts = args.length > 4 ? args[4] : null;
    try {
      final result = _pullAt(path, send, auth, strings, knownHosts);
      final outcome = result.outcome;
      send.send(<Object?>[
        1,
        outcome.result == PullResult.fastForwarded ? 'ff' : 'same',
        [for (final c in outcome.changes) c.toJson()],
        outcome.fromCommit,
        outcome.toCommit,
        result.sshHostKeys,
      ]);
    } on SyncException catch (e) {
      send.send(<Object?>[2, e.message, e.diverged]);
    } on Object catch (e) {
      send.send(<Object?>[
        2,
        friendlyErrorMessage(
          '$e',
          usedCredential: auth != null,
          ssh: _isSshAuth(auth) || _repoUrlIsSsh(path),
          strings: strings,
        ),
        false,
      ]);
    }
  }

  static ({PullOutcome outcome, Map<String, Object?> sshHostKeys}) _pullAt(
    String path,
    SendPort progress,
    Object? auth,
    AppStrings strings,
    Object? knownHosts,
  ) {
    final r = Repository.open(path);
    try {
      final remote = Remote.lookup(repo: r, name: 'origin');
      final ssh = _sshVerifierForUrl(remote.url, knownHosts);
      final observed = ssh?.observedJson ?? const <String, Object?>{};
      try {
        remote.fetch(
          callbacks: Callbacks(
            credentials: _credentialsFromArgs(auth),
            certificateCheck: ssh?.check,
            transferProgress: (stats) => progress.send(<Object?>[
              0,
              stats.receivedObjects,
              stats.totalObjects,
              stats.receivedBytes,
            ]),
          ),
        );
      } on Object {
        if (ssh?.mismatch != null) ssh!.throwMismatch();
        rethrow;
      } finally {
        remote.free();
      }

      final branch = _currentBranch(r);
      final remoteOid = Reference.nameToId(
        repo: r,
        refName: 'refs/remotes/origin/$branch',
      );

      final analysis = Merge.analysis(repo: r, theirHead: remoteOid);
      final results = analysis.result;
      if (results.contains(GitMergeAnalysis.upToDate)) {
        return (
          outcome: const PullOutcome(PullResult.upToDate),
          sshHostKeys: observed,
        );
      }
      if (!results.contains(GitMergeAnalysis.fastForward)) {
        throw SyncException(strings('sync.error.diverged'), diverged: true);
      }

      final head = r.head;
      final localOid = head.target;
      head.free();
      final localRef = Reference.lookup(repo: r, name: 'refs/heads/$branch');
      Reference.setTarget(repo: r, name: localRef.name, target: remoteOid);
      _checkoutHead(r);
      return (
        outcome: PullOutcome(
          PullResult.fastForwarded,
          changes: _changedFiles(r, from: localOid, to: remoteOid),
          fromCommit: localOid.sha,
          toCommit: remoteOid.sha,
        ),
        sshHostKeys: observed,
      );
    } finally {
      r.free();
    }
  }

  /// 两个提交间的文件变更清单（新增/修改/删除），附带行数摘要和经过大小
  /// 限制的 unified diff 文本，供更新收件箱离线审阅。isolate 内执行，返回
  /// 纯数据可跨 isolate 传递；diff 生成失败时静默跳过详情，不影响 pull。
  static List<RepoChange> _changedFiles(
    Repository r, {
    required Oid from,
    required Oid to,
  }) {
    final changes = <RepoChange>[];
    Diff? diff;
    try {
      final oldCommit = Commit.lookup(repo: r, oid: from);
      final newCommit = Commit.lookup(repo: r, oid: to);
      diff = Diff.treeToTree(
        repo: r,
        oldTree: oldCommit.tree,
        newTree: newCommit.tree,
      );
      final deltas = diff.deltas;
      var totalDiffChars = 0;
      for (var i = 0; i < deltas.length; i++) {
        final delta = deltas[i];
        final status = delta.status;
        if (status == GitDelta.unmodified) continue;
        final added = status == GitDelta.added;
        final deleted = status == GitDelta.deleted;
        final rawPath = deleted ? delta.oldFile.path : delta.newFile.path;
        final path = rawPath.replaceAll('\\', '/');
        if (path.isEmpty) continue;

        final binary = deleted
            ? delta.oldFile.flags.contains(GitDiffFlag.binary)
            : delta.newFile.flags.contains(GitDiffFlag.binary);
        var additions = 0;
        var deletions = 0;
        var diffText = '';
        var truncated = false;
        Patch? patch;
        try {
          patch = Patch.fromDiff(diff: diff, index: i);
          final stats = patch.stats;
          additions = stats.insertions;
          deletions = stats.deletions;
          if (!binary && additions + deletions > 0) {
            final remaining = kMaxReviewTotalDiffChars - totalDiffChars;
            if (remaining <= 0) {
              truncated = true;
            } else {
              final full = patch.printedText;
              final limit = kMaxReviewDiffChars < remaining
                  ? kMaxReviewDiffChars
                  : remaining;
              if (full.length > limit) {
                diffText = _truncateDiffText(full, limit);
                truncated = true;
              } else {
                diffText = full;
              }
              totalDiffChars += diffText.length;
            }
          }
        } on Object {
          // 单个文件的 diff 详情失败不应影响其他文件或 pull 本身
        } finally {
          patch?.free();
        }

        changes.add(
          RepoChange(
            path: path,
            added: added,
            deleted: deleted,
            additions: additions,
            deletions: deletions,
            diff: diffText,
            diffTruncated: truncated,
            binary: binary,
          ),
        );
      }
    } on Object {
      // 变更清单只用于展示与审阅，算不出来时静默跳过，不影响 pull 本身
    } finally {
      diff?.free();
    }
    return changes;
  }

  /// 按字符上限截断 diff 文本，尽量在换行处结束且不拆开 UTF-16 代理对。
  static String _truncateDiffText(String text, int limit) {
    if (limit <= 0) return '';
    var cut = limit < text.length ? limit : text.length;
    if (cut < text.length) {
      final last = text.codeUnitAt(cut - 1);
      if (last >= 0xD800 && last <= 0xDBFF) cut--;
      final newline = text.lastIndexOf('\n', cut - 1);
      if (newline > limit ~/ 2) cut = newline + 1;
    }
    return text.substring(0, cut);
  }

  static String _currentBranch(Repository r) {
    final head = r.head;
    final name = head.name;
    head.free();
    return name.replaceFirst('refs/heads/', '');
  }

  static void _checkoutHead(Repository r) {
    final head = r.head;
    final oid = head.target;
    head.free();
    r.reset(oid: oid, resetType: GitReset.hard);
  }

  /// 删除本地仓库目录（不影响远端）。
  ///
  /// Windows 下 .git 的对象文件是只读的，系统递归删除会失败，
  /// 用 `rmdir /s /q` 清只读删除；其余平台只读文件可直接 unlink。
  Future<void> deleteRepo(
    String path, {
    required String reposRoot,
    AppStrings strings = AppStrings.en,
  }) async {
    if (!isDirectChildPath(reposRoot, path) ||
        !isSafeRepoName(pathBaseName(path))) {
      throw SyncException(
        strings('sync.error.refuseDelete', args: {'path': path}),
      );
    }
    final dir = Directory(path);
    if (!dir.existsSync()) return;
    if (Platform.isWindows) {
      final winPath = path.replaceAll('/', Platform.pathSeparator);
      final res = await Process.run('cmd.exe', [
        '/c',
        'rmdir',
        '/s',
        '/q',
        winPath,
      ]);
      if (dir.existsSync()) {
        throw SyncException(
          strings('sync.error.deleteFailed', args: {'error': res.stderr}),
        );
      }
    } else {
      await dir.delete(recursive: true);
    }
  }
}

enum PullResult { upToDate, fastForwarded }

/// 对象传输进度（clone / pull 共用）：packfile 下载/索引阶段的快照。
class CloneProgress {
  const CloneProgress({
    required this.receivedObjects,
    required this.totalObjects,
    required this.receivedBytes,
  });

  final int receivedObjects;
  final int totalObjects;
  final int receivedBytes;

  /// 0~1；totalObjects 未知（0）时返回 null，UI 显示不确定进度。
  double? get fraction => totalObjects > 0
      ? (receivedObjects / totalObjects).clamp(0.0, 1.0)
      : null;
}

/// 克隆取消令牌：UI 置位后，下一条进度消息到达时终止克隆并清理目录。
class CloneCancelToken {
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  bool get isCancelled => _cancelled;
}

/// 可切换分支列表：本地已有的远端分支（升序）+ 当前分支。
class RepoBranches {
  const RepoBranches({required this.current, required this.branches});

  /// 当前 HEAD 分支；detached HEAD 或读取失败时为 null。
  final String? current;

  /// 可切换的分支名（不含 `origin/` 前缀）。
  final List<String> branches;
}

/// pull 的完整结果：结果类型 + fast-forward 时本次变更的文件清单。
class PullOutcome {
  const PullOutcome(
    this.result, {
    this.changes = const <RepoChange>[],
    this.fromCommit,
    this.toCommit,
  });

  final PullResult result;

  /// 本次 pull 新增/修改/删除的文件（相对仓库根，`/` 分隔），附带审阅摘要。
  final List<RepoChange> changes;

  /// fast-forward 前后的提交 SHA，用于审阅快照记录提交范围。
  final String? fromCommit;
  final String? toCommit;
}

/// 远端相对本地的状态（[behind] 上限 101，超过按 101 返回即可）。
class RemoteStatus {
  const RemoteStatus({
    required this.behind,
    required this.upToDate,
    this.diverged = false,
  });

  final int behind;
  final bool upToDate;

  /// 本地有远端没有的提交 → 历史已分叉（远端可能改写了提交记录），
  /// pull 无法 fast-forward，UI 应询问是否重新克隆。
  final bool diverged;
}

class SyncException implements Exception {
  const SyncException(this.message, {this.diverged = false});

  final String message;

  /// 本地与远端历史已分叉（远端可能改写了提交记录），只能重新克隆。
  final bool diverged;

  @override
  String toString() => message;
}
