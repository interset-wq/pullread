import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../git/git_credentials.dart';
import '../../git/repo_auth.dart';
import '../../git/repo_meta.dart';
import '../../git/ssh_host_keys.dart';
import '../../git/ssh_public_key.dart';
import '../../git/sync_policy.dart';
import '../../i18n/app_strings.dart';
import '../../platforms/git_platform.dart';
import '../../theme/app_prefs.dart';
import '../dialog_lifecycle_scope.dart';
import '../ssh_key_actions.dart';
import 'settings_components.dart';

class RepoSettingsPage extends StatefulWidget {
  const RepoSettingsPage({required this.prefs, this.focus, super.key});

  final AppPrefs prefs;

  /// 从设置搜索进入时要滚动到的锚点 id。
  final String? focus;

  @override
  State<RepoSettingsPage> createState() => _RepoSettingsPageState();
}

class _RepoSettingsPageState extends State<RepoSettingsPage> {
  late final TextEditingController _ownerController;
  late final FocusNode _ownerFocus;
  late String _savedOwner;
  bool _savedFlash = false;
  Timer? _flashTimer;
  List<GitCredential> _credentials = const [];
  Map<String, String> _credentialPublicKeys = const {};
  Map<String, SshHostKey> _sshHostKeys = const {};
  Map<String, List<String>> _credentialRepoNames = const {};
  bool _credentialsLoaded = false;

  AppPrefs get _prefs => widget.prefs;

  bool get _ownerDirty => _ownerController.text != _savedOwner;

  @override
  void initState() {
    super.initState();
    _savedOwner = _prefs.defaultOwner;
    _ownerController = TextEditingController(text: _savedOwner)
      ..addListener(_onOwnerChanged);
    _ownerFocus = FocusNode()..addListener(_onOwnerFocusChanged);
    unawaited(_loadCredentials());
  }

  String _syncFrequencyLabel(AppStrings strings, SyncFrequency frequency) {
    return switch (frequency) {
      SyncFrequency.launch => strings('settings.repo.syncFrequency.launch'),
      SyncFrequency.every15Minutes => strings(
        'settings.repo.syncFrequency.15m',
      ),
      SyncFrequency.hourly => strings('settings.repo.syncFrequency.hourly'),
      SyncFrequency.every6Hours => strings('settings.repo.syncFrequency.6h'),
      SyncFrequency.daily => strings('settings.repo.syncFrequency.daily'),
    };
  }

  Future<void> _loadCredentials() async {
    final saved = await GitCredentialStore.listSaved();
    final hosts = await SshHostKeyStore.loadAll();
    final publicKeys = <String, String>{};
    for (final credential in saved) {
      if (!credential.isSsh) continue;
      final publicKey = extractSshPublicKeyFromPrivateKey(
        credential.privateKey,
      );
      if (publicKey != null) publicKeys[credential.id] = publicKey;
    }
    if (!mounted) return;
    setState(() {
      _credentials = saved;
      _credentialPublicKeys = publicKeys;
      _sshHostKeys = hosts;
      _credentialsLoaded = true;
    });
    unawaited(_loadCredentialRepoNames(saved));
  }

  Future<void> _loadCredentialRepoNames(List<GitCredential> saved) async {
    final repoNames = await _credentialRepoNamesFor(saved);
    if (!mounted) return;
    setState(() {
      _credentialRepoNames = repoNames;
    });
  }

  Future<Map<String, List<String>>> _credentialRepoNamesFor(
    List<GitCredential> credentials,
  ) async {
    if (credentials.isEmpty) return const {};
    final byId = <String, List<String>>{};
    try {
      final docs = await getApplicationDocumentsDirectory();
      final reposRoot = Directory('${docs.path}${Platform.pathSeparator}repos');
      if (!reposRoot.existsSync()) return const {};
      final entries = reposRoot.listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
      for (final dir in entries) {
        final name = dir.path.split(Platform.pathSeparator).last;
        if (name == '.meta') continue;
        final meta = RepoMeta.read(dir.path);
        var credentialId = meta?.credentialId;
        if (credentialId == null || credentialId.isEmpty) {
          // Match the same fallback used by sync: URL-matched saved credential.
          final url = meta?.url?.trim() ?? '';
          if (url.isEmpty) continue;
          final matched = await GitCredentialStore.lookupForUrl(
            url: url,
            platform: guessPlatform(url),
          );
          if (matched == null || !credentialMatchesUrl(matched, url)) continue;
          credentialId = matched.id;
        }
        byId.putIfAbsent(credentialId, () => <String>[]).add(name);
      }
    } on Object {
      // Best-effort: usage labels are informational only.
    }
    return byId;
  }

  Future<void> _pickSshKeyFile(
    TextEditingController keyCtrl, {
    required bool Function() isActive,
  }) async {
    final strings = context.s;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await openFile();
      if (picked == null || !mounted || !isActive()) return;
      final length = await picked.length();
      if (!mounted || !isActive()) return;
      if (length > 128 * 1024) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('settings.repo.credentials.sshKeyInvalid')),
          ),
        );
        return;
      }
      final text = await picked.readAsString();
      if (!mounted || !isActive()) return;
      if (!isLikelySshPrivateKey(text)) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('settings.repo.credentials.sshKeyInvalid')),
          ),
        );
        return;
      }
      keyCtrl.text = '${text.trim()}\n';
    } on Object {
      if (mounted && isActive()) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings('settings.repo.credentials.sshKeyInvalid')),
          ),
        );
      }
    }
  }

  Future<void> _addSshCredential() async {
    final strings = context.strings;
    final hostCtrl = TextEditingController();
    final portCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    var dialogActive = true;
    var selectedPlatform = _prefs.platform == GitPlatform.other
        ? GitPlatform.github
        : _prefs.platform;
    final draft =
        await showDialogWithControllers<
          ({
            String host,
            int? port,
            String username,
            String privateKey,
            String passphrase,
          })
        >(
          context: context,
          controllers: [hostCtrl, portCtrl, userCtrl, keyCtrl, passCtrl],
          builder: (dialogContext) {
            final dialogStrings = dialogContext.strings;
            return StatefulBuilder(
              builder: (context, setDialogState) {
                final preset = selectedPlatform.sshEndpoint;
                return AlertDialog(
                  title: Text(
                    dialogStrings('settings.repo.credentials.addSshTitle'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          dialogStrings('settings.repo.credentials.platform'),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final platform in kSshKeyPlatforms)
                              ChoiceChip(
                                key: ValueKey('ssh-platform-${platform.name}'),
                                label: Text(platform.label(dialogStrings)),
                                selected: selectedPlatform == platform,
                                onSelected: (_) => setDialogState(
                                  () => selectedPlatform = platform,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (preset != null)
                          Container(
                            key: const ValueKey('ssh-built-in-endpoint'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dialogStrings(
                                    'settings.repo.credentials.sshBuiltIn',
                                    args: {
                                      'user': preset.username,
                                      'host': preset.displayHost,
                                    },
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  dialogStrings(
                                    'settings.repo.credentials.sshBuiltInHelp',
                                  ),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          TextField(
                            key: const ValueKey('credential-ssh-host-field'),
                            controller: hostCtrl,
                            keyboardType: TextInputType.url,
                            decoration: InputDecoration(
                              labelText: dialogStrings(
                                'settings.repo.credentials.host',
                              ),
                              hintText: dialogStrings(
                                'settings.repo.credentials.hostHint',
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const ValueKey('credential-ssh-port-field'),
                            controller: portCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: dialogStrings(
                                'settings.repo.credentials.port',
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const ValueKey(
                              'credential-ssh-username-field',
                            ),
                            controller: userCtrl,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText: dialogStrings(
                                'settings.repo.credentials.username',
                              ),
                              helperText: dialogStrings(
                                'settings.repo.credentials.usernameHintSsh',
                              ),
                              helperMaxLines: 2,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey(
                            'credential-ssh-private-key-field',
                          ),
                          controller: keyCtrl,
                          minLines: 3,
                          maxLines: 5,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: dialogStrings(
                              'settings.repo.credentials.sshKey',
                            ),
                            helperText: dialogStrings(
                              'settings.repo.credentials.sshKeyHint',
                            ),
                            helperMaxLines: 2,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            OutlinedButton.icon(
                              key: const ValueKey(
                                'credential-ssh-import-button',
                              ),
                              onPressed: () => unawaited(
                                _pickSshKeyFile(
                                  keyCtrl,
                                  isActive: () => dialogActive,
                                ),
                              ),
                              icon: const Icon(
                                Icons.file_open_outlined,
                                size: 18,
                              ),
                              label: Text(
                                dialogStrings(
                                  'settings.repo.credentials.importKeyFile',
                                ),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey(
                                'credential-ssh-generate-button',
                              ),
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                await generateSshKeyInto(
                                  keyCtrl,
                                  messenger: messenger,
                                  strings: dialogStrings,
                                  isActive: () => dialogActive,
                                );
                              },
                              icon: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 18,
                              ),
                              label: Text(dialogStrings('ssh.generate')),
                            ),
                          ],
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: keyCtrl,
                          builder: (context, value, _) {
                            final publicKey = extractSshPublicKeyFromPrivateKey(
                              value.text,
                            );
                            if (publicKey == null) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: SshPublicKeyPreview(publicKey: publicKey),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey(
                            'credential-ssh-passphrase-field',
                          ),
                          controller: passCtrl,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: dialogStrings(
                              'settings.repo.credentials.sshPassphrase',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(dialogStrings('common.cancel')),
                    ),
                    FilledButton(
                      onPressed: () {
                        String host;
                        int? port;
                        String username;
                        if (preset == null) {
                          host = hostCtrl.text.trim();
                          if (host.contains('://')) {
                            final uri = Uri.tryParse(host);
                            if (uri != null && uri.host.isNotEmpty) {
                              host = uri.host;
                            }
                          }
                          host = host.toLowerCase();
                          final portText = portCtrl.text.trim();
                          port = portText.isEmpty
                              ? null
                              : int.tryParse(portText);
                          username = userCtrl.text.trim();
                          if (username.isEmpty) username = 'git';
                          if (portText.isNotEmpty &&
                              (port == null || port < 1 || port > 65535)) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                content: Text(
                                  dialogStrings(
                                    'settings.repo.credentials.portInvalid',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                        } else {
                          host = preset.host;
                          port = preset.port;
                          username = preset.username;
                        }
                        final privateKey = keyCtrl.text.trim();
                        if (host.isEmpty || privateKey.isEmpty) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                dialogStrings(
                                  'settings.repo.credentials.sshRequired',
                                ),
                              ),
                            ),
                          );
                          return;
                        }
                        if (!isLikelySshPrivateKey(privateKey)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                dialogStrings(
                                  'settings.repo.credentials.sshKeyInvalid',
                                ),
                              ),
                            ),
                          );
                          return;
                        }
                        Navigator.pop(dialogContext, (
                          host: host,
                          port: port,
                          username: username,
                          privateKey: '$privateKey\n',
                          passphrase: passCtrl.text,
                        ));
                      },
                      child: Text(dialogStrings('common.save')),
                    ),
                  ],
                );
              },
            );
          },
        );
    dialogActive = false;
    if (draft == null) return;
    final credential = GitCredential.ssh(
      host: draft.host,
      port: draft.port,
      username: draft.username,
      privateKey: draft.privateKey,
      passphrase: draft.passphrase,
    );
    await GitCredentialStore.remember(credential, persist: true);
    await _loadCredentials();
    if (!mounted) return;
    final host = credential.port == null
        ? credential.host
        : '${credential.host}:${credential.port}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings(
            'settings.repo.credentials.saved',
            args: {'user': credential.username, 'host': host},
          ),
        ),
      ),
    );
  }

  Future<void> _deleteSshHostKey(SshHostKey key) async {
    final strings = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings('settings.repo.credentials.sshHosts.deleteTitle')),
        content: Text(
          strings(
            'settings.repo.credentials.sshHosts.deleteBody',
            args: {'host': key.displayHost},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings('common.delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await SshHostKeyStore.delete(key.id);
    await _loadCredentials();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings(
            'settings.repo.credentials.sshHosts.deleted',
            args: {'host': key.displayHost},
          ),
        ),
      ),
    );
  }

  Future<void> _addCredential() async {
    final strings = context.s;
    final hostCtrl = TextEditingController();
    final portCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final draft =
        await showDialogWithControllers<
          ({String host, int? port, String username, String secret})
        >(
          context: context,
          controllers: [hostCtrl, portCtrl, userCtrl, tokenCtrl],
          builder: (dialogContext) => AlertDialog(
            title: Text(strings('settings.repo.credentials.addTitle')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('credential-host-field'),
                    controller: hostCtrl,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: strings('settings.repo.credentials.host'),
                      hintText: strings('settings.repo.credentials.hostHint'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('credential-port-field'),
                    controller: portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: strings('settings.repo.credentials.port'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('credential-username-field'),
                    controller: userCtrl,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: strings('settings.repo.credentials.username'),
                      helperText: strings(
                        'settings.repo.credentials.usernameHint',
                      ),
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('credential-token-field'),
                    controller: tokenCtrl,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: strings('settings.repo.credentials.token'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(strings('common.cancel')),
              ),
              FilledButton(
                onPressed: () {
                  var host = hostCtrl.text.trim();
                  if (host.contains('://')) {
                    final uri = Uri.tryParse(host);
                    if (uri != null && uri.host.isNotEmpty) host = uri.host;
                  }
                  host = host.toLowerCase();
                  final portText = portCtrl.text.trim();
                  final port = portText.isEmpty ? null : int.tryParse(portText);
                  final username = userCtrl.text.trim();
                  final secret = tokenCtrl.text.trim();
                  if (host.isEmpty || username.isEmpty || secret.isEmpty) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          strings('settings.repo.credentials.required'),
                        ),
                      ),
                    );
                    return;
                  }
                  if (portText.isNotEmpty &&
                      (port == null || port < 1 || port > 65535)) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          strings('settings.repo.credentials.portInvalid'),
                        ),
                      ),
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, (
                    host: host,
                    port: port,
                    username: username,
                    secret: secret,
                  ));
                },
                child: Text(strings('common.save')),
              ),
            ],
          ),
        );
    if (draft == null) return;
    final credential = GitCredential(
      host: draft.host,
      port: draft.port,
      username: draft.username,
      secret: draft.secret,
    );
    await GitCredentialStore.remember(credential, persist: true);
    await _loadCredentials();
    if (!mounted) return;
    final host = credential.port == null
        ? credential.host
        : '${credential.host}:${credential.port}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings(
            'settings.repo.credentials.saved',
            args: {'user': credential.username, 'host': host},
          ),
        ),
      ),
    );
  }

  Future<void> _deleteCredential(GitCredential credential) async {
    final strings = context.s;
    final host = credential.port == null
        ? credential.host
        : '${credential.host}:${credential.port}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings('settings.repo.credentials.deleteTitle')),
        content: Text(
          strings(
            credential.isSsh
                ? 'settings.repo.credentials.deleteBodySsh'
                : 'settings.repo.credentials.deleteBody',
            args: {'user': credential.username, 'host': host},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings('common.delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await GitCredentialStore.delete(credential.id);
    if (!mounted) return;
    setState(() {
      _credentials = [
        for (final item in _credentials)
          if (item.id != credential.id) item,
      ];
      _credentialPublicKeys = {
        for (final entry in _credentialPublicKeys.entries)
          if (entry.key != credential.id) entry.key: entry.value,
      };
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings(
            'settings.repo.credentials.deleted',
            args: {'user': credential.username},
          ),
        ),
      ),
    );
  }

  void _onOwnerChanged() {
    if (mounted) setState(() {});
  }

  void _onOwnerFocusChanged() {
    // 失焦兜底保存；显式保存时已更新 _savedOwner，这里不会重复触发反馈
    if (!_ownerFocus.hasFocus && _ownerController.text != _savedOwner) {
      _saveOwner();
    }
  }

  void _saveOwner() {
    final wasFocused = _ownerFocus.hasFocus;
    unawaited(_prefs.setDefaultOwner(_ownerController.text));
    _savedOwner = _ownerController.text;
    if (wasFocused) _ownerFocus.unfocus();
    _flashTimer?.cancel();
    setState(() => _savedFlash = true);
    _flashTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _savedFlash = false);
    });
  }

  Future<void> _reset() async {
    await _prefs.setPlatform(GitPlatform.gitcode);
    await _prefs.setDefaultOwner('');
    await _prefs.setSilentPull(false);
    await _prefs.setShowRepoBooks(false);
    await _prefs.setTreeMode(false);
    if (!mounted) return;
    _savedOwner = '';
    _ownerController.clear();
  }

  @override
  void dispose() {
    unawaited(_prefs.setDefaultOwner(_ownerController.text));
    _flashTimer?.cancel();
    _ownerController.removeListener(_onOwnerChanged);
    _ownerFocus
      ..removeListener(_onOwnerFocusChanged)
      ..dispose();
    _ownerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    return AnimatedBuilder(
      animation: _prefs,
      builder: (context, _) => SettingsSubpage(
        title: strings('settings.repo.title'),
        focus: widget.focus,
        onReset: _reset,
        children: [
          SettingsSection(
            title: strings('settings.repo.platformSection'),
            help: strings('settings.repo.platformHelp'),
            children: [
              SettingsAnchor(
                id: 'platform',
                child: RadioGroup<GitPlatform>(
                  groupValue: _prefs.platform,
                  onChanged: (platform) {
                    if (platform != null) {
                      unawaited(_prefs.setPlatform(platform));
                    }
                  },
                  child: Column(
                    children: [
                      for (final platform in GitPlatform.values)
                        if (platform.webBase.isNotEmpty)
                          RadioListTile<GitPlatform>(
                            value: platform,
                            contentPadding: EdgeInsets.zero,
                            title: Text(platform.label(context.strings)),
                            subtitle: Text(platform.webBase),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SettingsSection(
            title: strings('settings.repo.ownerSection'),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    const SettingsIconTile(icon: Icons.person_outline),
                    const SizedBox(width: 14),
                    Flexible(
                      child: Text(
                        strings('settings.repo.ownerLabel'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SettingsHelpButton(
                      title: strings('settings.repo.ownerSection'),
                      message: strings('settings.repo.ownerHelp'),
                    ),
                  ],
                ),
              ),
              SettingsAnchor(
                id: 'owner',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: TextField(
                    controller: _ownerController,
                    focusNode: _ownerFocus,
                    textInputAction: TextInputAction.done,
                    decoration: settingsInputDecoration(
                      context,
                      hint: strings('settings.repo.ownerHint'),
                      suffix: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TextButton(
                          onPressed: _ownerDirty ? _saveOwner : null,
                          style: TextButton.styleFrom(
                            backgroundColor: _ownerDirty
                                ? const Color(0xFF1F6F54)
                                : Theme.of(context).colorScheme.onSurface
                                      .withAlpha(20),
                            foregroundColor: _ownerDirty
                                ? Colors.white
                                : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            minimumSize: const Size(0, 32),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          child: Text(strings('common.save')),
                        ),
                      ),
                    ),
                    onSubmitted: (_) {
                      _saveOwner();
                      _ownerFocus.unfocus();
                    },
                    onTapOutside: (_) => _ownerFocus.unfocus(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 7, 18, 0),
                child: Text(
                  strings('settings.repo.ownerHelper'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _savedFlash
                    ? Padding(
                        key: const ValueKey('saved'),
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_circle,
                              size: 15,
                              color: Color(0xFF1F6F54),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              strings('settings.repo.ownerSaved'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: const Color(0xFF1F6F54),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          SettingsSection(
            title: context.s('settings.repo.credentials.title'),
            help: context.s('settings.repo.credentials.help'),
            children: [
              SettingsAnchor(
                id: 'credentials',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_credentialsLoaded)
                      const SizedBox(height: 8)
                    else if (_credentials.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          context.s('settings.repo.credentials.empty'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      for (final credential in _credentials)
                        Builder(
                          builder: (context) {
                            final host = credential.port == null
                                ? credential.host
                                : '${credential.host}:${credential.port}';
                            final kindLabel = context.s(
                              credential.isSsh
                                  ? 'settings.repo.credentials.sshKind'
                                  : 'settings.repo.credentials.tokenKind',
                            );
                            final repos =
                                _credentialRepoNames[credential.id] ??
                                const <String>[];
                            final usage = repos.isEmpty
                                ? context.s(
                                    'settings.repo.credentials.usedByNone',
                                  )
                                : context.s(
                                    'settings.repo.credentials.usedBy',
                                    args: {'repos': repos.join(', ')},
                                  );
                            final isGithubAlias =
                                credential.isSsh &&
                                ((credential.normalizedHost == 'github.com') ||
                                    (credential.normalizedHost ==
                                            'ssh.github.com' &&
                                        credential.normalizedPort == 443));
                            final details = <String>[
                              '$kindLabel · ${credential.username}',
                              if (isGithubAlias)
                                context.s(
                                  'settings.repo.credentials.githubAlias',
                                ),
                              usage,
                            ];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: SettingsIconTile(
                                icon: credential.isSsh
                                    ? Icons.vpn_key_outlined
                                    : Icons.key_outlined,
                              ),
                              title: Text(
                                host,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                details.join('\n'),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: details.length > 2,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_credentialPublicKeys[credential.id]
                                      case final publicKey?)
                                    IconButton(
                                      key: ValueKey(
                                        'copy-ssh-public-key-${credential.id}',
                                      ),
                                      tooltip: context.s('ssh.copyPublicKey'),
                                      icon: const Icon(Icons.copy_all_outlined),
                                      onPressed: () {
                                        final messenger = ScaffoldMessenger.of(
                                          context,
                                        );
                                        unawaited(
                                          copySshPublicKey(
                                            publicKey,
                                            messenger: messenger,
                                            strings: context.strings,
                                          ),
                                        );
                                      },
                                    ),
                                  IconButton(
                                    tooltip: context.s(
                                      'settings.repo.credentials.deleteTooltip',
                                    ),
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => unawaited(
                                      _deleteCredential(credential),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          TextButton.icon(
                            onPressed: () => unawaited(_addCredential()),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(
                              context.s('settings.repo.credentials.add'),
                            ),
                          ),
                          TextButton.icon(
                            key: const ValueKey('add-ssh-credential'),
                            onPressed: () => unawaited(_addSshCredential()),
                            icon: const Icon(Icons.vpn_key_outlined, size: 18),
                            label: Text(
                              context.s('settings.repo.credentials.addSsh'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_sshHostKeys.isNotEmpty)
            SettingsSection(
              title: context.s('settings.repo.credentials.sshHosts.title'),
              help: context.s('settings.repo.credentials.sshHosts.help'),
              children: [
                for (final hostKey
                    in _sshHostKeys.values.toList()
                      ..sort((a, b) => a.id.compareTo(b.id)))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const SettingsIconTile(
                      icon: Icons.verified_user_outlined,
                    ),
                    title: Text(
                      hostKey.displayHost,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      hostKey.fingerprint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: context.s(
                        'settings.repo.credentials.sshHosts.deleteTooltip',
                      ),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => unawaited(_deleteSshHostKey(hostKey)),
                    ),
                  ),
              ],
            ),
          SettingsSection(
            title: context.s('settings.repo.syncSection'),
            children: [
              SettingsSwitchTile(
                anchor: 'silentPull',
                icon: Icons.sync_outlined,
                title: strings('settings.repo.silentPull.title'),
                subtitle: strings('settings.repo.silentPull.subtitle'),
                value: _prefs.silentPull,
                onChanged: (v) => unawaited(_prefs.setSilentPull(v)),
                help: strings('settings.repo.silentPull.help'),
              ),
              if (_prefs.silentPull)
                SettingsAnchor(
                  id: 'syncFrequency',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const SettingsIconTile(
                      icon: Icons.schedule_outlined,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings('settings.repo.syncFrequency.title'),
                          ),
                        ),
                        SettingsHelpButton(
                          title: strings('settings.repo.syncFrequency.title'),
                          message: strings('settings.repo.syncFrequency.help'),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      strings('settings.repo.syncFrequency.subtitle'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: DropdownButton<SyncFrequency>(
                      key: const ValueKey('sync-frequency-dropdown'),
                      value: _prefs.syncFrequency,
                      underline: const SizedBox.shrink(),
                      isDense: true,
                      onChanged: (value) {
                        if (value == null) return;
                        unawaited(_prefs.setSyncFrequency(value));
                        setState(() {});
                      },
                      items: [
                        for (final frequency in SyncFrequency.values)
                          DropdownMenuItem(
                            value: frequency,
                            child: Text(
                              _syncFrequencyLabel(context.strings, frequency),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              SettingsSwitchTile(
                anchor: 'showRepoBooks',
                icon: Icons.menu_book_outlined,
                title: context.s('settings.repo.showBooks.title'),
                subtitle: context.s('settings.repo.showBooks.subtitle'),
                value: _prefs.showRepoBooks,
                onChanged: (v) => unawaited(_prefs.setShowRepoBooks(v)),
                help: context.s('settings.repo.showBooks.help'),
              ),
              SettingsSwitchTile(
                anchor: 'treeMode',
                icon: Icons.account_tree_outlined,
                title: strings('settings.repo.treeMode.title'),
                subtitle: strings('settings.repo.treeMode.subtitle'),
                value: _prefs.treeMode,
                onChanged: (v) => unawaited(_prefs.setTreeMode(v)),
                help: strings('settings.repo.treeMode.help'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
