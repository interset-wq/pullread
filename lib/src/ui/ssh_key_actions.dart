import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../git/ssh_key_generator.dart';
import '../i18n/app_strings.dart';

/// Generates a new ed25519 key, puts the private key into [keyCtrl] and returns
/// the public key line for display/copying.
Future<String?> generateSshKeyInto(
  TextEditingController keyCtrl, {
  required ScaffoldMessengerState messenger,
  required AppStrings strings,
  bool Function()? isActive,
}) async {
  try {
    final pair = await generateSshEd25519Key();
    if (isActive != null && !isActive()) return null;
    keyCtrl.text = pair.privateKey;
    messenger.showSnackBar(
      SnackBar(
        content: Text(strings('ssh.generated')),
        duration: const Duration(seconds: 2),
      ),
    );
    return pair.publicKey;
  } on Object {
    if (isActive == null || isActive()) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings('ssh.generateFailed'))),
      );
    }
    return null;
  }
}

Future<void> copySshPublicKey(
  String publicKey, {
  required ScaffoldMessengerState messenger,
  required AppStrings strings,
}) async {
  await Clipboard.setData(ClipboardData(text: publicKey));
  messenger.showSnackBar(
    SnackBar(
      content: Text(strings('ssh.publicKeyCopied')),
      duration: const Duration(seconds: 2),
    ),
  );
}

/// Shows a freshly generated public key with a one-tap copy action.
class SshPublicKeyPreview extends StatelessWidget {
  const SshPublicKeyPreview({required this.publicKey, super.key});

  final String publicKey;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('ssh-public-key-preview'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings('ssh.publicKey'), style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          SelectableText(
            publicKey,
            style: const TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('ssh-copy-public-key'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await copySshPublicKey(
                  publicKey,
                  messenger: messenger,
                  strings: strings,
                );
              },
              icon: const Icon(Icons.copy_all_outlined, size: 17),
              label: Text(strings('ssh.copyPublicKey')),
            ),
          ),
        ],
      ),
    );
  }
}
