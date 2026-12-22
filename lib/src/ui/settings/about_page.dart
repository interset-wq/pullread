import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../i18n/app_strings.dart';
import 'settings_components.dart';

const String kReleaseUrl = 'https://github.com/interset-wq/pullread/releases';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static const _channel = MethodChannel('app_icon');
  static const _repoUrl = 'https://github.com/interset-wq/pullread';
  static const _licenseUrl = '$_repoUrl/blob/main/LICENSE';

  Map<Object?, Object?>? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await _channel
          .invokeMethod<Map<Object?, Object?>>('getInfo')
          .timeout(const Duration(seconds: 3));
      if (mounted && info != null) setState(() => _info = info);
    } on Object {
      // 通道不可用时仅显示静态信息
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      // 无浏览器等情况下静默忽略
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final version = _info == null
        ? null
        : '${_info!['versionName']}+${_info!['versionCode']}';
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
                  subtitle: Text('${_info!['packageName']}'),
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
              // 「获取最新版本」只对 Android 有意义：Releases 目前只发布 APK，
              // iOS 用户应该按项目文档自行签名 CI 的未签名 IPA。
              if (Platform.isAndroid)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.system_update_outlined),
                  title: Text(strings('about.latestTitle')),
                  subtitle: Text(strings('about.latestSubtitle')),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => _open(Uri.parse(kReleaseUrl)),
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
