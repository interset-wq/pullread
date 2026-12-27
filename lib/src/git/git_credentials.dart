import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../platforms/git_platform.dart';
import '../platforms/repo_url.dart';

/// Authentication method stored in a [GitCredential].
enum GitCredentialKind { token, ssh }

/// Credentials for one Git host/account: HTTPS token/basic auth or an SSH key.
///
/// Secrets (token, SSH private key and passphrase) are kept only in memory or
/// in the platform secure storage (Keychain / Keystore). They are never
/// written to repository URLs, `.git/config`, repository `.meta` files,
/// backups or logs.
@immutable
class GitCredential {
  const GitCredential({
    required this.host,
    this.port,
    required this.username,
    required this.secret,
  }) : kind = GitCredentialKind.token,
       privateKey = '',
       passphrase = '';

  const GitCredential.ssh({
    required this.host,
    this.port,
    required this.username,
    required this.privateKey,
    this.passphrase = '',
  }) : kind = GitCredentialKind.ssh,
       secret = '';

  final GitCredentialKind kind;
  final String host;
  final int? port;
  final String username;

  /// HTTPS token or password (empty for SSH credentials).
  final String secret;

  /// OpenSSH/PEM private key text (empty for token credentials).
  final String privateKey;

  /// Optional passphrase for an encrypted SSH private key.
  final String passphrase;

  bool get isSsh => kind == GitCredentialKind.ssh;

  String get normalizedHost => host.trim().toLowerCase();

  int? get normalizedPort => port;

  /// Stable lookup id stored in `.meta` (never contains the secret).
  String get id => isSsh
      ? sshCredentialId(host: host, port: port, username: username)
      : credentialId(host: host, port: port, username: username);

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'host': host,
    'port': port,
    'username': username,
    if (isSsh) ...{
      'privateKey': privateKey,
      'passphrase': passphrase,
    } else
      'secret': secret,
  };

  static GitCredential? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final host = raw['host'];
    final port = raw['port'];
    final username = raw['username'];
    if (host is! String || host.trim().isEmpty) return null;
    if (username is! String || username.trim().isEmpty) return null;
    final normalizedPort = port is int && port > 0 ? port : null;
    if (raw['kind'] == GitCredentialKind.ssh.name) {
      final privateKey = raw['privateKey'];
      if (privateKey is! String || privateKey.trim().isEmpty) return null;
      final passphrase = raw['passphrase'];
      return GitCredential.ssh(
        host: host.trim(),
        port: normalizedPort,
        username: username.trim(),
        privateKey: privateKey,
        passphrase: passphrase is String ? passphrase : '',
      );
    }
    final secret = raw['secret'];
    if (secret is! String || secret.isEmpty) return null;
    return GitCredential(
      host: host.trim(),
      port: normalizedPort,
      username: username.trim(),
      secret: secret,
    );
  }

  @override
  String toString() =>
      'GitCredential(kind: ${kind.name}, host: $host, port: $port, '
      'username: $username, secret: <redacted>)';
}

/// Normalized HTTPS credential id: `host[:port]/username`.
String credentialId({
  required String host,
  int? port,
  required String username,
}) {
  final h = host.trim().toLowerCase();
  final u = username.trim();
  return port == null || port <= 0 ? '$h/$u' : '$h:$port/$u';
}

/// Normalized SSH credential id: `ssh:host[:port]/username`.
///
/// Prefixed so an SSH key and an HTTPS token for the same host/account can be
/// stored side by side without overwriting each other.
String sshCredentialId({
  required String host,
  int? port,
  required String username,
}) => 'ssh:${credentialId(host: host, port: port, username: username)}';

/// Default usernames for token auth when the user leaves username blank.
String defaultGitUsername(GitPlatform platform) => switch (platform) {
  GitPlatform.github => 'x-access-token',
  GitPlatform.gitlab => 'oauth2',
  _ => '',
};

String? resolveGitUsername({
  required GitPlatform platform,
  required String input,
}) {
  final trimmed = input.trim();
  if (trimmed.isNotEmpty) return trimmed;
  final fallback = defaultGitUsername(platform);
  return fallback.isEmpty ? null : fallback;
}

/// SSH login username: explicit input, then the URL's `user@` part, otherwise
/// the standard `git` account used by GitHub/GitLab/Gitee/GitCode/AtomGit and
/// most self-hosted servers.
String resolveSshUsername({required String url, String input = ''}) {
  final trimmed = input.trim();
  if (trimmed.isNotEmpty) return trimmed;
  final fromUrl = parseSshUrl(url)?.username.trim() ?? '';
  if (fromUrl.isNotEmpty) return fromUrl;
  return 'git';
}

/// Cheap format check for a pasted/imported SSH private key. It rejects public
/// keys and obviously truncated text before hitting libgit2; cryptographic
/// validity is still verified by libgit2 during authentication.
bool isLikelySshPrivateKey(String text) {
  final trimmed = text.trim();
  if (trimmed.length < 64 || trimmed.length > 100000) return false;
  if (!RegExp(r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----').hasMatch(trimmed)) {
    return false;
  }
  if (!RegExp(r'-----END [A-Z0-9 ]*PRIVATE KEY-----').hasMatch(trimmed)) {
    return false;
  }
  if (trimmed.contains('PUBLIC KEY-----')) return false;
  return true;
}

/// Builds an SSH key credential from a clone URL and key input.
///
/// Returns null when the URL is not an SSH address, the key looks incomplete,
/// or no username can be resolved.
GitCredential? buildSshCredential({
  required String url,
  String username = '',
  required String privateKey,
  String passphrase = '',
}) {
  final parts = parseSshUrl(url);
  if (parts == null) return null;
  final key = privateKey.trim();
  if (!isLikelySshPrivateKey(key)) return null;
  final user = resolveSshUsername(url: url, input: username);
  if (user.isEmpty) return null;
  return GitCredential.ssh(
    host: parts.host,
    port: parts.port,
    username: user,
    privateKey: '$key\n',
    passphrase: passphrase,
  );
}

/// Builds a credential from a repository URL and form inputs.
///
/// Returns null when the URL has no host, the token is empty, or no username
/// can be determined (self-hosted servers require an explicit username).
GitCredential? buildGitCredential({
  required String url,
  required GitPlatform platform,
  String username = '',
  required String secret,
}) {
  final token = secret.trim();
  if (token.isEmpty) return null;
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final user = resolveGitUsername(platform: platform, input: username);
  if (user == null || user.isEmpty) return null;
  return GitCredential(
    host: uri.host,
    port: credentialPortForUri(uri),
    username: user,
    secret: token,
  );
}

/// Explicit non-default port of [uri], or null for implicit defaults.
int? credentialPortForUri(Uri uri) {
  if (!uri.hasPort) return null;
  final port = uri.port;
  final scheme = uri.scheme.toLowerCase();
  if ((scheme == 'https' && port == 443) ||
      (scheme == 'http' && port == 80) ||
      (scheme == 'ssh' && port == 22)) {
    return null;
  }
  return port;
}

/// Parses a credential id back to host/port/username (no secret).
({String host, int? port, String username})? parseCredentialId(String id) {
  final slash = id.lastIndexOf('/');
  if (slash <= 0 || slash == id.length - 1) return null;
  final authority = id.substring(0, slash);
  final username = id.substring(slash + 1);
  final colon = authority.lastIndexOf(':');
  if (colon > 0) {
    final port = int.tryParse(authority.substring(colon + 1));
    if (port == null || port <= 0) return null;
    return (
      host: authority.substring(0, colon),
      port: port,
      username: username,
    );
  }
  return (host: authority, port: null, username: username);
}

/// Backend for stored credentials. Tests inject an in-memory backend.
abstract class CredentialBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _SecureCredentialBackend implements CredentialBackend {
  const _SecureCredentialBackend();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory backend for tests and platforms without secure storage.
class MemoryCredentialBackend implements CredentialBackend {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

/// Secure credential store keyed by normalized `host[:port]/username`.
class GitCredentialStore {
  GitCredentialStore._();

  static const storageKey = 'pullread.git.credentials.v1';

  static CredentialBackend _backend = const _SecureCredentialBackend();
  static final Map<String, GitCredential> _memory = {};

  @visibleForTesting
  static void setBackendForTest(CredentialBackend? backend) {
    _backend = backend ?? const _SecureCredentialBackend();
    _memory.clear();
  }

  static void clearMemory() => _memory.clear();

  /// Shared secure-storage access for small auxiliary JSON blobs such as the
  /// SSH known-host key pin store.
  static Future<String?> readAux(String key) async {
    try {
      return await _backend.read(key);
    } on Object {
      return null;
    }
  }

  static Future<void> writeAux(String key, String value) async {
    try {
      await _backend.write(key, value);
    } on Object {
      // Secure storage unavailable: callers fall back to memory/session state.
    }
  }

  static Future<Map<String, GitCredential>> _readSaved() async {
    try {
      final raw = await _backend.read(storageKey);
      if (raw == null || raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, GitCredential>{};
      for (final entry in decoded.entries) {
        final credential = GitCredential.fromJson(entry.value);
        if (credential == null) continue;
        out[entry.key is String ? entry.key as String : credential.id] =
            credential;
      }
      return out;
    } on Object {
      return {};
    }
  }

  static Future<void> _writeSaved(Map<String, GitCredential> saved) async {
    try {
      await _backend.write(
        storageKey,
        jsonEncode({
          for (final entry in saved.entries) entry.key: entry.value.toJson(),
        }),
      );
    } on Object {
      // Secure storage unavailable: the credential stays usable in memory.
    }
  }

  /// Stores [credential] in memory and optionally in secure storage.
  ///
  /// When [persist] is false any older saved secret for the same id is removed.
  static Future<void> remember(
    GitCredential credential, {
    required bool persist,
  }) async {
    _memory[credential.id] = credential;
    final saved = await _readSaved();
    if (persist) {
      saved[credential.id] = credential;
      await _writeSaved(saved);
    } else if (saved.remove(credential.id) != null) {
      await _writeSaved(saved);
    }
  }

  /// Keeps [credential] only for the current process without touching storage.
  static void keepInMemory(GitCredential credential) {
    _memory[credential.id] = credential;
  }

  static Future<GitCredential?> lookup(String id) async {
    final cached = _memory[id];
    if (cached != null) return cached;
    final saved = await _readSaved();
    final credential = saved[id];
    if (credential != null) _memory[id] = credential;
    return credential;
  }

  static Future<GitCredential?> find({
    required String host,
    int? port,
    required String username,
    GitCredentialKind kind = GitCredentialKind.token,
  }) async {
    if (kind == GitCredentialKind.ssh) {
      final direct = await lookup(
        sshCredentialId(host: host, port: port, username: username),
      );
      if (direct != null) return direct;
      // GitHub's standard host and ssh.github.com:443 are the same account;
      // keys saved by either built-in path authenticate both addresses.
      final h = host.trim().toLowerCase();
      final alias = switch ((h, port)) {
        ('github.com', null) ||
        ('github.com', 22) => (host: 'ssh.github.com', port: 443),
        ('ssh.github.com', 443) => (host: 'github.com', port: null),
        _ => null,
      };
      if (alias != null) {
        return lookup(
          sshCredentialId(
            host: alias.host,
            port: alias.port,
            username: username,
          ),
        );
      }
      return null;
    }
    return lookup(credentialId(host: host, port: port, username: username));
  }

  static Future<List<GitCredential>> listSaved() async {
    final saved = await _readSaved();
    final list = saved.values.toList()
      ..sort((a, b) {
        final byHost = a.normalizedHost.compareTo(b.normalizedHost);
        if (byHost != 0) return byHost;
        final byUser = a.username.toLowerCase().compareTo(
          b.username.toLowerCase(),
        );
        if (byUser != 0) return byUser;
        return (a.port ?? 0).compareTo(b.port ?? 0);
      });
    return list;
  }

  static Future<void> delete(String id) async {
    _memory.remove(id);
    final saved = await _readSaved();
    if (saved.remove(id) != null) await _writeSaved(saved);
  }

  /// Looks up the credential recorded for [url] in the clone form.
  static Future<GitCredential?> lookupForUrl({
    required String url,
    required GitPlatform platform,
    String username = '',
  }) async {
    if (isSshUrl(url)) {
      final parts = parseSshUrl(url);
      if (parts == null) return null;
      final resolved = resolveSshUsername(url: url, input: username);
      return find(
        host: parts.host,
        port: parts.port,
        username: resolved,
        kind: GitCredentialKind.ssh,
      );
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.host.isEmpty) return null;
    final port = credentialPortForUri(uri);
    final resolved = resolveGitUsername(platform: platform, input: username);
    if (resolved != null) {
      final exact = await find(host: uri.host, port: port, username: resolved);
      if (exact != null) return exact;
    }
    // Self-hosted hosts often have no default token username; a single saved
    // token for that host/port is unambiguous and can be used automatically.
    final saved = await listSaved();
    final matches = saved
        .where(
          (credential) =>
              !credential.isSsh &&
              credential.normalizedHost == uri.host.toLowerCase() &&
              credential.normalizedPort == port,
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }
}

/// Removes any userinfo from a stored URL defensively.
String sanitizeCloneUrlForStorage(String url) => stripUrlUserInfo(url);
