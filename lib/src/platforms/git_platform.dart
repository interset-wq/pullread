import '../i18n/app_strings.dart';
import 'repo_url.dart';

/// 支持的 git 托管平台。
enum GitPlatform {
  github('GitHub', 'https://api.github.com', 'https://github.com'),
  gitee('Gitee', 'https://gitee.com/api/v5', 'https://gitee.com'),
  gitcode('GitCode', 'https://gitcode.com/api/v5', 'https://gitcode.com'),
  atomgit('AtomGit', 'https://api.atomgit.com/api/v5', 'https://atomgit.com'),
  gitlab('GitLab', 'https://gitlab.com/api/v4', 'https://gitlab.com'),
  // 自建 Gitea/Gogs 等：没有可枚举的网页域名，只用于「来源展示 / 短名拼接」
  // 之外的兜底——克隆本身只依赖用户输入的完整 URL。
  other('Other', '', '');

  const GitPlatform(this.displayName, this.apiBase, this.webBase);

  final String displayName;
  final String apiBase;

  /// 网页域名：拼接 `owner/repo.git` 形式的克隆地址；未知平台为空串。
  final String webBase;

  /// Localized display label (brand names stay the same; `other` is translated).
  String label(AppStrings strings) =>
      this == other ? strings('platform.other') : displayName;

  /// Built-in SSH endpoint for mainstream hosts; null for self-hosted `other`.
  SshPlatformEndpoint? get sshEndpoint => switch (this) {
    GitPlatform.github => const SshPlatformEndpoint(
      host: 'ssh.github.com',
      port: 443,
    ),
    GitPlatform.gitlab => const SshPlatformEndpoint(host: 'gitlab.com'),
    GitPlatform.gitee => const SshPlatformEndpoint(host: 'gitee.com'),
    GitPlatform.gitcode => const SshPlatformEndpoint(host: 'gitcode.com'),
    GitPlatform.atomgit => const SshPlatformEndpoint(host: 'atomgit.com'),
    GitPlatform.other => null,
  };
}

/// Built-in SSH host, port and login account for a mainstream Git host.
class SshPlatformEndpoint {
  const SshPlatformEndpoint({
    required this.host,
    this.port,
    this.username = 'git',
  });

  final String host;
  final int? port;
  final String username;

  String get displayHost => port == null ? host : '$host:$port';

  String get address => 'ssh://$username@$displayHost';
}

/// Built-in platforms offered in Add SSH key, with self-hosted `other` last.
const List<GitPlatform> kSshKeyPlatforms = [
  GitPlatform.github,
  GitPlatform.gitlab,
  GitPlatform.gitee,
  GitPlatform.gitcode,
  GitPlatform.atomgit,
  GitPlatform.other,
];

/// Maps a mainstream host's SSH address to the app's built-in endpoint.
///
/// GitHub uses the official `ssh.github.com:443` endpoint because port 22 is
/// blocked on many networks; custom non-default ports are kept untouched.
String applyBuiltInSshEndpoint(String normalizedUrl) {
  final parts = parseSshUrl(normalizedUrl);
  if (parts == null || parts.port != null) return normalizedUrl;
  if (parts.host.toLowerCase() != 'github.com') return normalizedUrl;
  final endpoint = GitPlatform.github.sshEndpoint!;
  final user = parts.username.isEmpty ? endpoint.username : parts.username;
  return 'ssh://$user@${endpoint.host}:${endpoint.port}${parts.path}';
}

/// Resolves clone input into a repository URL.
///
/// Full HTTP(S) and SSH addresses are returned normalized; SSH GitHub
/// addresses are mapped to the built-in endpoint. Short `owner/repo` or
/// `repo` input only expands to an HTTPS URL (never SSH).
String? resolveCloneInput(
  String input, {
  required GitPlatform platform,
  required String defaultOwner,
}) {
  final value = input.trim();
  if (value.isEmpty) return null;
  final lower = value.toLowerCase();
  if (isSshUrl(value)) {
    return applyBuiltInSshEndpoint(normalizeGitUrl(value));
  }
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return normalizeGitUrl(value);
  }
  final parts = value.split('/').where((part) => part.isNotEmpty).toList();
  final owner = switch (parts.length) {
    2 => parts[0],
    1 => defaultOwner.trim(),
    _ => null,
  };
  final repo = parts.isEmpty ? '' : parts.last;
  if (owner == null || owner.isEmpty || repo.isEmpty) return null;
  final webBase = platform.webBase.trim();
  if (webBase.isEmpty) return null;
  final base = webBase.endsWith('/')
      ? webBase.substring(0, webBase.length - 1)
      : webBase;
  return '$base/$owner/$repo.git';
}

/// 按 URL 猜平台：识别不出时返回 [GitPlatform.other]。
///
/// 注意这只影响展示与「默认平台」提示，不参与克隆逻辑——克隆始终用
/// 用户给的完整 URL，因此自建 Gitea 等域名同样能克隆。
GitPlatform guessPlatform(String url) {
  final lower = url.toLowerCase();
  if (lower.contains('github.com')) return GitPlatform.github;
  if (lower.contains('gitee.com')) return GitPlatform.gitee;
  if (lower.contains('gitlab.com')) return GitPlatform.gitlab;
  if (lower.contains('atomgit.com')) return GitPlatform.atomgit;
  // gitcode.com 是 AtomGit 历史域名，两者均广泛使用，分别保留各自平台
  if (lower.contains('gitcode.com')) return GitPlatform.gitcode;
  return GitPlatform.other;
}
