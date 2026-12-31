import 'package:material_ui/material_ui.dart';

import '../git/git_credentials.dart';
import '../i18n/app_strings.dart';
import '../platforms/git_platform.dart';
import '../platforms/repo_url.dart';

/// Shows which saved credential a clone URL will use, without asking the user
/// to paste secrets in the clone dialog.
class CloneCredentialHint extends StatefulWidget {
  const CloneCredentialHint({
    required this.url,
    this.onManageCredentials,
    super.key,
  });

  /// Normalized clone URL, or null while the input is incomplete/invalid.
  final String? url;
  final VoidCallback? onManageCredentials;

  @override
  State<CloneCredentialHint> createState() => _CloneCredentialHintState();
}

typedef _CredentialLookup = ({String url, bool ssh, GitCredential? credential});

class _CloneCredentialHintState extends State<CloneCredentialHint> {
  Future<_CredentialLookup>? _future;

  @override
  void initState() {
    super.initState();
    _future = _lookup();
  }

  @override
  void didUpdateWidget(covariant CloneCredentialHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _future = _lookup();
    }
  }

  Future<_CredentialLookup>? _lookup() {
    final url = widget.url;
    if (url == null || url.isEmpty || parseRepoUrl(url) == null) return null;
    return _lookupUrl(url);
  }

  Future<_CredentialLookup> _lookupUrl(String url) async {
    final ssh = isSshUrl(url);
    GitCredential? credential;
    try {
      credential = await GitCredentialStore.lookupForUrl(
        url: url,
        platform: guessPlatform(url),
      );
    } on Object {
      credential = null;
    }
    return (url: url, ssh: ssh, credential: credential);
  }

  String _hostOf(GitCredential credential) => credential.port == null
      ? credential.host
      : '${credential.host}:${credential.port}';

  String _urlHost(String url) {
    final parts = parseSshUrl(url);
    if (parts == null) return Uri.tryParse(url)?.host ?? '';
    return parts.port == null ? parts.host : '${parts.host}:${parts.port}';
  }

  @override
  Widget build(BuildContext context) {
    final future = _future;
    if (future == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final strings = context.s;
    return FutureBuilder<_CredentialLookup>(
      future: future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null || data.url != widget.url) {
          return const SizedBox.shrink();
        }
        final credential = data.credential;
        if (!data.ssh && credential == null) {
          return const SizedBox.shrink();
        }
        final missingSsh = data.ssh && credential == null;
        final color = missingSsh
            ? theme.colorScheme.error
            : theme.colorScheme.primary;
        return Container(
          key: const ValueKey('clone-credential-hint'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.45,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: missingSsh
                  ? theme.colorScheme.error.withValues(alpha: 0.45)
                  : theme.colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    missingSsh
                        ? Icons.key_off_outlined
                        : Icons.check_circle_outline,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      missingSsh
                          ? strings(
                              'clone.missingSshKey',
                              args: {'host': _urlHost(data.url)},
                            )
                          : data.ssh
                          ? strings(
                              'clone.usingSshKey',
                              args: {
                                'user': credential!.username,
                                'host': _hostOf(credential),
                              },
                            )
                          : strings(
                              'clone.usingToken',
                              args: {
                                'user': credential!.username,
                                'host': _hostOf(credential),
                              },
                            ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: missingSsh
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (missingSsh && widget.onManageCredentials != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const ValueKey('clone-open-settings'),
                    onPressed: widget.onManageCredentials,
                    icon: const Icon(Icons.settings_outlined, size: 17),
                    label: Text(strings('clone.openSettings')),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
