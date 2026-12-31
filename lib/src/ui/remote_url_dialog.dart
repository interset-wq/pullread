import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n/app_strings.dart';
import '../platforms/repo_url.dart';

/// Shows the repository's `origin` remote URL and lets the reader switch it,
/// for example from GitHub to a mirror host, without re-cloning.
///
/// [onSave] persists the normalized URL; the dialog closes with the new URL on
/// success and reports failures inline.
Future<String?> showRemoteUrlDialog(
  BuildContext context, {
  required String initialUrl,
  required Future<void> Function(String url) onSave,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RemoteUrlDialog(initialUrl: initialUrl, onSave: onSave),
  );
}

class _RemoteUrlDialog extends StatefulWidget {
  const _RemoteUrlDialog({required this.initialUrl, required this.onSave});

  final String initialUrl;
  final Future<void> Function(String url) onSave;

  @override
  State<_RemoteUrlDialog> createState() => _RemoteUrlDialogState();
}

class _RemoteUrlDialogState extends State<_RemoteUrlDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialUrl,
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static bool _isSupportedUrl(String normalized) {
    final lower = normalized.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final uri = Uri.tryParse(normalized);
      return uri != null && uri.host.isNotEmpty;
    }
    return isSshUrl(normalized);
  }

  Future<void> _copy() async {
    final url = _controller.text.trim();
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.s('repo.remoteCopied')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _save() async {
    final strings = context.strings;
    final normalized = normalizeGitUrl(_controller.text);
    String? errorKey;
    if (normalized.isEmpty || !_isSupportedUrl(normalized)) {
      errorKey = 'repo.remoteInvalid';
    } else if (urlHasUserInfo(normalized)) {
      errorKey = 'clone.urlCredentialsForbidden';
    } else if (parseRepoUrl(normalized) == null) {
      errorKey = 'clone.invalidRepoUrl';
    }
    if (errorKey != null) {
      final message = strings(errorKey);
      setState(() => _error = message);
      return;
    }
    if (normalized == normalizeGitUrl(widget.initialUrl)) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(normalized);
      if (mounted) Navigator.pop(context, normalized);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = strings('repo.remoteUpdateFailed', args: {'error': e});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return AlertDialog(
      title: Text(strings('repo.remoteTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.initialUrl.trim().isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(strings('repo.remoteMissing')),
              ),
            TextField(
              controller: _controller,
              enabled: !_saving,
              keyboardType: TextInputType.url,
              autocorrect: false,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) {
                if (!_saving) _save();
              },
              decoration: InputDecoration(
                labelText: strings('repo.remoteLabel'),
                hintText: 'https://github.com/owner/repo.git',
                helperText: strings('repo.remoteHelper'),
                helperMaxLines: 3,
                errorText: _error,
                errorMaxLines: 4,
                suffixIcon: IconButton(
                  tooltip: strings('repo.remoteCopyTooltip'),
                  icon: const Icon(Icons.copy, size: 20),
                  onPressed: _saving ? null : _copy,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(strings('common.cancel')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(strings('common.save')),
        ),
      ],
    );
  }
}
