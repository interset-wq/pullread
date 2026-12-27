/// Repository URL parsing and filesystem-target validation.
///
/// The clone flow used to take the last `/`-separated chunk of the URL and
/// `replaceAll('.git', '')`. A trailing slash produced an empty name, which
/// made the target path equal to the repos root — and the pre-clone cleanup
/// then recursively deleted every cloned repository (including `.meta` with
/// reading progress and bookmarks). Keep every path derivation in this file
/// pure and testable; see `test/clone_safety_test.dart`.
library;

import 'dart:io';

/// Result of parsing a clone URL into the pieces needed by [RepoInfo].
typedef RepoUrlParts = ({String owner, String name});

/// Parses [url] into a display owner and a **safe** single-segment repo name.
///
/// Returns null when no safe name can be derived. Accepts full URLs
/// (`https://host/owner/repo`, optional trailing slash, query or fragment) as
/// well as short `owner/repo` input; an owner-only or empty path is rejected.
RepoUrlParts? parseRepoUrl(String url) {
  final trimmed = normalizeGitUrl(url);
  if (trimmed.isEmpty) return null;
  Uri uri;
  try {
    uri = Uri.parse(trimmed);
  } on FormatException {
    return null;
  }
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  // `https://host/owner/` is an owner page, not a repository; the UI resolves
  // bare repo names against the default owner before calling this.
  if (segments.length < 2) return null;

  var name = segments.last;
  // Strip only a trailing `.git`, case-insensitively; `my.git.repo` stays.
  if (name.length > 4 && name.toLowerCase().endsWith('.git')) {
    name = name.substring(0, name.length - 4);
  }
  if (!isSafeRepoName(name)) return null;

  final owner = segments.length >= 2 ? segments[segments.length - 2] : '';
  return (owner: owner, name: name);
}

/// Parts of an SSH clone URL after SCP-style normalisation.
typedef SshUrlParts = ({String host, int? port, String username, String path});

final RegExp _scpLikePattern = RegExp(
  r'^(?<user>[A-Za-z0-9._-]+)@(?<host>\[[0-9A-Fa-f:]+\]|[A-Za-z0-9.-]+):(?<path>[^\s]+)$',
);

/// Normalises Git clone URL forms that libgit2 and the UI should both accept.
///
/// Turns `git+ssh://` into `ssh://` and SCP-style `git@host:owner/repo.git`
/// addresses into `ssh://git@host/owner/repo.git`; every other input is
/// returned trimmed. Pure helper so URL handling stays testable.
String normalizeGitUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return trimmed;
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('git+ssh://')) {
    return 'ssh://${trimmed.substring('git+ssh://'.length)}';
  }
  if (lower.startsWith('ssh://')) {
    return 'ssh://${trimmed.substring('ssh://'.length)}';
  }
  if (lower.contains('://')) return trimmed;
  final match = _scpLikePattern.firstMatch(trimmed);
  if (match == null) return trimmed;
  final user = match.namedGroup('user')!;
  final host = match.namedGroup('host')!;
  var path = match.namedGroup('path')!;
  while (path.startsWith('/')) {
    path = path.substring(1);
  }
  if (path.isEmpty) return trimmed;
  return 'ssh://$user@$host/$path';
}

/// Whether [url] is an SSH clone address (`ssh://…`, `git+ssh://…` or
/// SCP-style `git@host:owner/repo.git`).
bool isSshUrl(String url) {
  final normalized = normalizeGitUrl(url);
  final uri = Uri.tryParse(normalized);
  return uri != null &&
      uri.scheme.toLowerCase() == 'ssh' &&
      uri.host.isNotEmpty;
}

/// Parses an SSH URL into host, optional non-default port, login username and
/// repository path. Returns null for other schemes or incomplete addresses.
SshUrlParts? parseSshUrl(String url) {
  final normalized = normalizeGitUrl(url);
  final uri = Uri.tryParse(normalized);
  if (uri == null || uri.scheme.toLowerCase() != 'ssh' || uri.host.isEmpty) {
    return null;
  }
  var username = uri.userInfo;
  if (username.contains(':')) {
    username = username.split(':').first;
  }
  final port = uri.hasPort && uri.port != 22 ? uri.port : null;
  if (uri.path.isEmpty || uri.path == '/') return null;
  return (host: uri.host, port: port, username: username, path: uri.path);
}

/// Whether [url] embeds a password/token (`user:token@host`). An SSH login
/// username such as `git@github.com` is not a secret and is allowed.
bool urlHasUserInfo(String url) {
  final uri = Uri.tryParse(normalizeGitUrl(url));
  if (uri == null || uri.userInfo.isEmpty) return false;
  if (uri.scheme.toLowerCase() == 'ssh') {
    return uri.userInfo.contains(':');
  }
  return true;
}

/// Removes embedded secrets from [url] so it can be stored safely. SSH login
/// usernames are kept because SSH needs them for authentication.
String stripUrlUserInfo(String url) {
  final normalized = normalizeGitUrl(url);
  final uri = Uri.tryParse(normalized);
  if (uri == null || uri.userInfo.isEmpty) return normalized;
  if (uri.scheme.toLowerCase() == 'ssh') {
    if (!uri.userInfo.contains(':')) return normalized;
    final user = uri.userInfo.split(':').first;
    return uri.replace(userInfo: user).toString();
  }
  return uri.replace(userInfo: '').toString();
}

final RegExp _invalidFileNameChars = RegExp(r'[\\/:*?"<>|\x00-\x1F]');
final RegExp _windowsReservedNames = RegExp(
  r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
  caseSensitive: false,
);

/// Whether [name] is safe to use as a single directory name under the repos
/// root on every supported platform.
///
/// Deliberately rejects dot-prefixed names so `.meta` (reading progress,
/// bookmarks, index caches) can never become a clone target.
bool isSafeRepoName(String name) {
  if (name.isEmpty || name == '.' || name == '..') return false;
  if (name.trim().isEmpty) return false;
  if (name.startsWith('.')) return false;
  if (name.endsWith('.') || name.endsWith(' ')) return false;
  if (_invalidFileNameChars.hasMatch(name)) return false;
  if (_windowsReservedNames.hasMatch(name)) return false;
  // Most filesystems cap a single component at 255 bytes; leave margin.
  if (name.length > 200) return false;
  return true;
}

/// Whether [child] is exactly one level below [parent] after normalizing
/// `.`/`..` and separators.
///
/// Used before any recursive delete so a malformed name can never point at the
/// repos root, `.meta`, or an unrelated directory.
bool isDirectChildPath(String parent, String child) {
  final parentSegments = _pathSegments(parent);
  final childSegments = _pathSegments(child);
  if (childSegments.length != parentSegments.length + 1) return false;
  for (var i = 0; i < parentSegments.length; i++) {
    if (parentSegments[i] != childSegments[i]) return false;
  }
  return true;
}

/// Last path segment of [path] after normalization ('' when empty).
String pathBaseName(String path) {
  final segments = _pathSegments(path);
  return segments.isEmpty ? '' : segments.last;
}

List<String> _pathSegments(String path) {
  return Directory(path).absolute.uri
      .normalizePath()
      .pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
}
