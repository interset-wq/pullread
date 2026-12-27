import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/platforms/git_platform.dart';

void main() {
  test('guessPlatform recognises known hosts case-insensitively', () {
    expect(guessPlatform('https://GitHub.com/a/b'), GitPlatform.github);
    expect(guessPlatform('https://gitee.com/a/b'), GitPlatform.gitee);
    expect(guessPlatform('https://gitcode.com/a/b'), GitPlatform.gitcode);
    expect(guessPlatform('https://atomgit.com/a/b'), GitPlatform.atomgit);
    expect(guessPlatform('https://gitlab.com/a/b'), GitPlatform.gitlab);
  });

  test('self-hosted and unknown hosts fall back to other', () {
    expect(guessPlatform('https://git.example.com/a/b'), GitPlatform.other);
    expect(
      guessPlatform('https://gitea.mycompany.internal/team/notes'),
      GitPlatform.other,
    );
  });

  test('other has no webBase so short-form URLs are not built', () {
    expect(GitPlatform.other.webBase, isEmpty);
    for (final platform in GitPlatform.values) {
      if (platform == GitPlatform.other) continue;
      expect(platform.webBase, isNotEmpty, reason: '${platform.name} 可拼接短地址');
    }
  });

  test('built-in SSH endpoints avoid GitHub port 22', () {
    expect(GitPlatform.github.sshEndpoint?.host, 'ssh.github.com');
    expect(GitPlatform.github.sshEndpoint?.port, 443);
    expect(GitPlatform.github.sshEndpoint?.username, 'git');
    expect(GitPlatform.github.sshEndpoint?.displayHost, 'ssh.github.com:443');
    expect(GitPlatform.gitlab.sshEndpoint?.host, 'gitlab.com');
    expect(GitPlatform.gitlab.sshEndpoint?.port, isNull);
    expect(GitPlatform.other.sshEndpoint, isNull);
    expect(kSshKeyPlatforms.last, GitPlatform.other);
  });

  test('GitHub SSH input maps to the built-in 443 endpoint', () {
    expect(
      applyBuiltInSshEndpoint('ssh://git@github.com/owner/notes.git'),
      'ssh://git@ssh.github.com:443/owner/notes.git',
    );
    expect(
      applyBuiltInSshEndpoint('ssh://git@github.com:22/owner/notes.git'),
      'ssh://git@ssh.github.com:443/owner/notes.git',
    );
    expect(
      applyBuiltInSshEndpoint('ssh://git@ssh.github.com:443/owner/notes.git'),
      'ssh://git@ssh.github.com:443/owner/notes.git',
    );
    expect(
      applyBuiltInSshEndpoint('ssh://git@example.com:2222/owner/notes.git'),
      'ssh://git@example.com:2222/owner/notes.git',
    );
  });

  test('clone shorthand only expands to HTTPS, never SSH', () {
    expect(
      resolveCloneInput(
        'owner/notes',
        platform: GitPlatform.github,
        defaultOwner: 'me',
      ),
      'https://github.com/owner/notes.git',
    );
    expect(
      resolveCloneInput(
        'notes',
        platform: GitPlatform.gitlab,
        defaultOwner: 'me',
      ),
      'https://gitlab.com/me/notes.git',
    );
    expect(
      resolveCloneInput(
        'notes',
        platform: GitPlatform.github,
        defaultOwner: '',
      ),
      isNull,
    );
    expect(
      resolveCloneInput(
        'owner/notes',
        platform: GitPlatform.other,
        defaultOwner: 'me',
      ),
      isNull,
    );
    expect(
      resolveCloneInput(
        'git@github.com:owner/notes.git',
        platform: GitPlatform.github,
        defaultOwner: 'me',
      ),
      'ssh://git@ssh.github.com:443/owner/notes.git',
    );
    expect(
      resolveCloneInput(
        'https://example.com/owner/notes.git',
        platform: GitPlatform.github,
        defaultOwner: 'me',
      ),
      'https://example.com/owner/notes.git',
    );
  });
}
