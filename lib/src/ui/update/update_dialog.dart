import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../diagnostics/app_log.dart';
import '../../i18n/app_strings.dart';
import '../../update/app_update_installer.dart';
import '../../update/app_update_service.dart';

/// Shows the update prompt for a newer GitHub Release.
Future<void> showUpdateAvailableDialog(
  BuildContext context, {
  required AppRelease release,
  required String currentVersion,
  required AppUpdateService service,
  UpdateInstaller? installer,
  bool? isAndroid,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => UpdateAvailableDialog(
      release: release,
      currentVersion: currentVersion,
      service: service,
      installer: installer,
      isAndroid: isAndroid,
    ),
  );
}

class UpdateAvailableDialog extends StatefulWidget {
  const UpdateAvailableDialog({
    required this.release,
    required this.currentVersion,
    required this.service,
    this.installer,
    this.isAndroid,
    super.key,
  });

  final AppRelease release;
  final String currentVersion;
  final AppUpdateService service;
  final UpdateInstaller? installer;

  /// Test override; defaults to [Platform.isAndroid].
  final bool? isAndroid;

  @override
  State<UpdateAvailableDialog> createState() => _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends State<UpdateAvailableDialog>
    with WidgetsBindingObserver {
  UpdateInstaller? _installer;
  File? _downloadedFile;
  bool _busy = false;
  bool _downloading = false;
  bool _permissionPending = false;
  double? _progress;
  int? _percent;
  int _lastReceived = 0;
  int _lastPercent = -1;
  String? _errorKey;

  bool get _isAndroid => widget.isAndroid ?? Platform.isAndroid;

  UpdateInstaller get _effectiveInstaller =>
      _installer ??= widget.installer ?? const MethodChannelUpdateInstaller();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _permissionPending &&
        _isAndroid &&
        mounted) {
      unawaited(_refreshInstallPermission());
    }
  }

  Future<void> _refreshInstallPermission() async {
    final allowed = await _effectiveInstaller.canRequestPackageInstalls();
    if (!mounted || !allowed) return;
    setState(() => _permissionPending = false);
  }

  String _formatNotes(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final cleaned = <String>[];
    for (final line in lines) {
      final trimmed = line.trimRight();
      if (trimmed.startsWith('### ')) {
        cleaned.add(trimmed.substring(4));
      } else if (trimmed.startsWith('## ')) {
        cleaned.add(trimmed.substring(3));
      } else {
        cleaned.add(trimmed);
      }
    }
    final text = cleaned.join('\n').trim();
    if (text.length <= 4000) return text;
    return '${text.substring(0, 4000)}…';
  }

  void _handleProgress(int received, int? total) {
    if (!mounted) return;
    final int? percent = total != null && total > 0
        ? ((received * 100) / total).clamp(0, 100).floor()
        : null;
    if (percent != null) {
      if (percent == _lastPercent) return;
      _lastPercent = percent;
    } else if (received - _lastReceived < 256 * 1024) {
      return;
    }
    _lastReceived = received;
    setState(() {
      _progress = total != null && total > 0 ? received / total : null;
      _percent = percent;
    });
  }

  Future<void> _openReleasePage() async {
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    var failureKey = 'update.errorOpen';
    try {
      final opened = await launchUrl(
        widget.release.releaseUri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!opened) {
        setState(() => _errorKey = failureKey);
        return;
      }
      Navigator.of(context).maybePop();
    } on Object catch (e) {
      AppLog.instance.warn(
        'update',
        'opening release page failed',
        details: '$e',
      );
      if (mounted) setState(() => _errorKey = failureKey);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onPrimaryPressed() async {
    if (_busy) return;
    if (!_isAndroid || widget.release.apkUri == null) {
      await _openReleasePage();
      return;
    }
    await _downloadAndInstall();
  }

  Future<void> _downloadAndInstall() async {
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    var failureKey = 'update.errorDownload';
    try {
      final installer = _effectiveInstaller;
      var file = _downloadedFile;
      if (file == null || !await file.exists()) {
        final allowed = await installer.canRequestPackageInstalls();
        if (!mounted) return;
        if (!allowed) {
          setState(() => _permissionPending = true);
          failureKey = 'update.errorSettings';
          final opened = await installer.openInstallSettings();
          if (!opened && mounted) {
            setState(() => _errorKey = failureKey);
          }
          return;
        }
        setState(() {
          _permissionPending = false;
          _downloading = true;
          _progress = 0;
          _percent = 0;
          _lastReceived = 0;
          _lastPercent = -1;
        });
        file = await widget.service.downloadApk(
          widget.release,
          onProgress: _handleProgress,
        );
        _downloadedFile = file;
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _progress = 1;
          _percent = 100;
        });
      }
      failureKey = 'update.errorInstall';
      final launched = await installer.installApk(file.path);
      if (!mounted) return;
      switch (launched) {
        case UpdateInstallLaunch.started:
          Navigator.of(context).maybePop();
        case UpdateInstallLaunch.permissionRequired:
          setState(() => _permissionPending = true);
          failureKey = 'update.errorSettings';
          final opened = await installer.openInstallSettings();
          if (!opened && mounted) {
            setState(() => _errorKey = failureKey);
          }
        case UpdateInstallLaunch.failed:
          setState(() => _errorKey = failureKey);
      }
    } on Object catch (e) {
      AppLog.instance.warn(
        'update',
        'downloading or installing update failed',
        details: '$e',
      );
      if (mounted) {
        setState(() {
          _errorKey = failureKey;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloading = false;
        });
      }
    }
  }

  String _primaryLabel(AppStrings strings) {
    if (_permissionPending) return strings('update.openSettings');
    if (!_isAndroid || widget.release.apkUri == null) {
      return strings('update.openRelease');
    }
    if (_downloadedFile != null && _errorKey != 'update.errorDownload') {
      return strings('update.install');
    }
    if (_errorKey == 'update.errorDownload') return strings('update.retry');
    return strings('update.download');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final notes = _formatNotes(widget.release.notes);
    final downloaded = _downloadedFile != null;
    final String? progressText = _downloading
        ? (_percent == null
              ? strings('update.downloading')
              : strings(
                  'update.downloadingPercent',
                  args: {'percent': _percent},
                ))
        : null;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(strings('update.title')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings(
                    'update.versionLine',
                    args: {
                      'version': widget.release.version.toString(),
                      'current': widget.currentVersion,
                    },
                  ),
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    strings('update.notesTitle'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(notes, style: theme.textTheme.bodyMedium),
                ],
                if (_isAndroid && widget.release.apkUri != null) ...[
                  if (_permissionPending) ...[
                    const SizedBox(height: 12),
                    Text(
                      strings('update.permissionHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ] else if (!downloaded && !_downloading) ...[
                    const SizedBox(height: 12),
                    Text(
                      strings('update.downloadHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ] else ...[
                  const SizedBox(height: 12),
                  Text(
                    strings('update.releaseHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_downloading || progressText != null) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    key: const ValueKey('update-download-progress'),
                    value: _progress,
                  ),
                  if (progressText != null) ...[
                    const SizedBox(height: 6),
                    Text(progressText, style: theme.textTheme.bodySmall),
                  ],
                ],
                if (_errorKey != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    strings(_errorKey!),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
            child: Text(strings('update.later')),
          ),
          FilledButton(
            onPressed: _busy ? null : _onPrimaryPressed,
            child: Text(_primaryLabel(context.strings)),
          ),
        ],
      ),
    );
  }
}
