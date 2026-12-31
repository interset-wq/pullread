import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../diagnostics/app_log.dart';
import '../../i18n/app_strings.dart';
import '../../update/app_update_installer.dart';
import '../../update/app_update_service.dart';
import '../../update/app_version.dart';
import '../update/update_dialog.dart';
import 'settings_components.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({
    super.key,
    this.updateService,
    this.installer,
    this.isAndroid,
  });

  /// Test overrides for the update checker and Android installer.
  final AppUpdateService? updateService;
  final UpdateInstaller? installer;
  final bool? isAndroid;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static const _repoUrl = 'https://github.com/interset-wq/pullread';
  static const _licenseUrl = '$_repoUrl/blob/main/LICENSE';

  late final AppUpdateService _updateService;
  AppVersionInfo? _info;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _updateService = widget.updateService ?? AppUpdateService();
    _load();
  }

  Future<void> _load() async {
    final info = await readAppVersionInfo();
    if (mounted && info != null) setState(() => _info = info);
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      // 无浏览器等情况下静默忽略
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    final strings = context.s;
    setState(() => _checkingUpdate = true);
    UpdateCheckResult? result;
    String? failureKey;
    try {
      result = await _updateService.check();
    } on UpdateCheckException catch (e) {
      failureKey = e.error == UpdateCheckError.noVersion
          ? 'update.errorVersion'
          : 'update.errorCheck';
    } on Object catch (e) {
      AppLog.instance.warn(
        'update',
        'manual update check failed',
        details: '$e',
      );
      failureKey = 'update.errorCheck';
    }
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (failureKey != null) {
      _showSnack(strings(failureKey));
      return;
    }
    final check = result!;
    final release = check.release;
    if (release == null) {
      _showSnack(
        strings(
          'update.upToDate',
          args: {'version': check.currentVersion.toString()},
        ),
      );
      return;
    }
    await showUpdateAvailableDialog(
      context,
      release: release,
      currentVersion: check.currentVersion.toString(),
      service: _updateService,
      installer: widget.installer,
      isAndroid: widget.isAndroid,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final version = _info?.displayVersion;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(strings('settings.about.title')),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kSettingsContentMaxWidth),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              const SizedBox(height: 40),
              Center(
                child: SvgPicture.asset(
                  'design/icons/icon_page_transparent.svg',
                  width: 96,
                  height: 96,
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  strings('about.appName'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (version != null) ...[
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    'v$version',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 40),
              if (_info != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.tag_outlined),
                  title: Text(strings('about.packageName')),
                  subtitle: Text(_info!.packageName ?? ''),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history_edu_outlined),
                title: Text(strings('about.licensesTitle')),
                subtitle: Text(strings('about.licensesSubtitle')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  // 内置 LicensePage 不走 showLicensePage（其路由吃不到局部
                  // 主题），改自建路由 + Theme 包装，让 AppBar/背景对齐品牌配色
                  final licenseTheme = theme.copyWith(
                    appBarTheme: theme.appBarTheme.copyWith(
                      backgroundColor: theme.scaffoldBackgroundColor,
                      foregroundColor: theme.colorScheme.onSurface,
                      elevation: 0,
                      scrolledUnderElevation: 1,
                      centerTitle: true,
                    ),
                  );
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Theme(
                        data: licenseTheme,
                        child: LicensePage(
                          applicationName: strings('about.appName'),
                          applicationVersion: version == null
                              ? null
                              : 'v$version',
                          applicationLegalese: '© 2026 interset-wq · MIT',
                          applicationIcon: Padding(
                            padding: const EdgeInsets.all(8),
                            child: SvgPicture.asset(
                              'design/icons/icon_page_transparent.svg',
                              width: 48,
                              height: 48,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: Text(strings('about.licenseTitle')),
                subtitle: const Text('MIT'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(Uri.parse(_licenseUrl)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.code_outlined),
                title: Text(strings('about.homepageTitle')),
                subtitle: const Text('GitHub · interset-wq/pullread'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(Uri.parse(_repoUrl)),
              ),
              ListTile(
                key: const ValueKey('about-update-check'),
                contentPadding: EdgeInsets.zero,
                leading: _checkingUpdate
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.system_update_alt_outlined),
                title: Text(strings('about.updateTitle')),
                subtitle: Text(
                  _checkingUpdate
                      ? strings('about.updateChecking')
                      : strings('about.updateSubtitle'),
                ),
                trailing: _checkingUpdate
                    ? null
                    : const Icon(Icons.refresh, size: 20),
                onTap: _checkingUpdate ? null : _checkForUpdates,
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  strings('about.tagline'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
