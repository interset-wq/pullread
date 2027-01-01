import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:git2dart/git2dart.dart';
import 'package:git2dart_binaries/git2dart_binaries.dart' show AndroidSSLHelper;
import 'package:path_provider/path_provider.dart';

import 'src/ai/ai_settings.dart';
import 'src/backup/meta_backup.dart';
import 'src/diagnostics/app_log.dart';
import 'src/i18n/app_locale.dart';
import 'src/i18n/app_strings.dart';
import 'src/theme/app_prefs.dart';
import 'src/ui/brand_splash.dart';
import 'src/ui/home_page.dart';
import 'src/ui/pdf_export_task.dart';
import 'src/ui/tap_feedback.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _installErrorLogging();
  AppLog.instance.info(
    'app',
    'PullRead started · ${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion} · Dart '
        '${Platform.version.split(' ').first}',
  );
  _registerBundledLicenses();
  // 立刻 runApp：libgit2 / CA 证书初始化要几百毫秒到数秒，放在 runApp 之前
  // 会让 Flutter 的 SurfaceView 先挂上一块黑屏（与深色/浅色模式无关）。
  // 重量级初始化挪到 _bootstrap，期间显示品牌闪屏页。
  runApp(const ReaderApp());
}

void _installErrorLogging() {
  FlutterError.onError = (details) {
    AppLog.instance.error(
      'flutter',
      details.exceptionAsString(),
      stackTrace: details.stack,
    );
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    AppLog.instance.error(
      'isolate',
      'Uncaught asynchronous exception',
      error: error,
      stackTrace: stackTrace,
    );
    return false;
  };
}

/// 把不经过 pub 分发、但会随应用打包的许可证注册到 Flutter 的许可证页。
///
/// pub 包的 LICENSE 由 Flutter 构建时自动收集进 NOTICES；这里的 libgit2、
/// libssh2（git2dart_binaries 提供）与 JetBrains Mono 字体不在其中，需要手动登记，
/// 否则「关于 → 开源许可证」会漏掉原生库和字体。
void _registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'libgit2',
    ], await rootBundle.loadString('LICENSES/libgit2-COPYING.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'libssh2',
    ], await rootBundle.loadString('LICENSES/libssh2-BSD-3-Clause.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'JetBrains Mono',
    ], await rootBundle.loadString('LICENSES/JetBrainsMono-OFL.txt'));
  });
  // Offline web-reader runtime bundled under assets/reader/vendor/:
  // markdown-reader-kit and its embedded third-party libraries.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'markdown-reader-kit',
    ], await rootBundle.loadString('LICENSES/markdown-reader-kit-MIT.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'markdown-it',
    ], await rootBundle.loadString('LICENSES/markdown-it-MIT.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'markdown-it-footnote',
    ], await rootBundle.loadString('LICENSES/markdown-it-footnote-MIT.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    final apache = await rootBundle.loadString(
      'LICENSES/dompurify-Apache-2.0.txt',
    );
    final mpl = await rootBundle.loadString('LICENSES/dompurify-MPL-2.0.txt');
    yield LicenseEntryWithLineBreaks(const ['DOMPurify'], '$apache\n\n$mpl');
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'highlight.js',
    ], await rootBundle.loadString('LICENSES/highlight.js-BSD-3-Clause.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'KaTeX',
    ], await rootBundle.loadString('LICENSES/katex-MIT.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    final mit = await rootBundle.loadString('LICENSES/mermaid-MIT.txt');
    final notices = await rootBundle.loadString(
      'LICENSES/mermaid-THIRD_PARTY_NOTICES.txt',
    );
    yield LicenseEntryWithLineBreaks(const ['Mermaid'], '$mit\n\n$notices');
  });
  LicenseRegistry.addLicense(() async* {
    final entries = <String>[
      'argparse: LICENSES/argparse-PSF-2.0.txt',
      'entities: LICENSES/entities-BSD-2-Clause.txt',
      'linkify-it: LICENSES/linkify-it-MIT.txt',
      'mdurl: LICENSES/mdurl-MIT.txt',
      'punycode.js: LICENSES/punycode.js-MIT.txt',
      'uc.micro: LICENSES/uc.micro-MIT.txt',
    ];
    final buffer = StringBuffer();
    for (final entry in entries) {
      final split = entry.indexOf(': ');
      final name = entry.substring(0, split);
      final path = entry.substring(split + 2);
      buffer.writeln('== $name ==');
      buffer.writeln(await rootBundle.loadString(path));
    }
    yield LicenseEntryWithLineBreaks(const [
      'markdown-reader-kit transitive dependencies',
    ], buffer.toString());
  });
  // Offline document previewer runtime under assets/reader/viewer/.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'pdf.js',
    ], await rootBundle.loadString('LICENSES/pdfjs-dist-Apache-2.0.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    final cMaps = await rootBundle.loadString(
      'LICENSES/pdfjs-cmaps-BSD-3-Clause.txt',
    );
    final foxit = await rootBundle.loadString(
      'LICENSES/pdfjs-standard-fonts-Foxit-BSD-3-Clause.txt',
    );
    final liberation = await rootBundle.loadString(
      'LICENSES/pdfjs-standard-fonts-Liberation-OFL.txt',
    );
    yield LicenseEntryWithLineBreaks(const [
      'PDF.js CMaps and standard fonts',
    ], '$cMaps\n\n$foxit\n\n$liberation');
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'JSZip',
    ], await rootBundle.loadString('LICENSES/jszip-MIT.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'docx-preview',
    ], await rootBundle.loadString('LICENSES/docx-preview-Apache-2.0.txt'));
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'SheetJS xlsx',
    ], await rootBundle.loadString('LICENSES/xlsx-Apache-2.0.txt'));
  });
}

/// 启动初始化：Android 与 iOS 都必须先初始化 libgit2、再配置 CA 证书路径，
/// 否则 HTTPS 克隆报 "the SSL certificate is invalid"。
///
/// iOS 没有 libgit2 能直接读取的系统证书路径，因此和 Android 一样把
/// `git2dart_binaries` 内置的 `cacert.pem` 解包到应用沙盒。`AndroidSSLHelper`
/// 的命名虽带 Android，实现是纯 Dart（rootBundle + path_provider），iOS 可用。
Future<AppPrefs> _bootstrap() async {
  // Diagnostics I/O must never delay first paint or gate startup failure UI.
  unawaited(AppLog.instance.init());
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      Libgit2.version;
      final certPath = await AndroidSSLHelper.initialize();
      Libgit2.setSSLCertLocations(file: certPath);
    }
    final prefs = await AppPrefs.load();
    await AiSettings.load();
    unawaited(_scheduleAutoBackup(prefs));
    AppLog.instance.info('app', 'Startup initialization complete');
    return prefs;
  } on Object catch (e, st) {
    AppLog.instance.error(
      'startup',
      'Startup initialization failed',
      error: e,
      stackTrace: st,
    );
    rethrow;
  }
}

/// 启动完成后按需生成每周本地备份（不阻塞首屏，失败只记诊断日志）。
Future<void> _scheduleAutoBackup(AppPrefs prefs) async {
  if (!prefs.autoBackupEnabled) return;
  try {
    final docs = await getApplicationDocumentsDirectory();
    final result = await MetaBackup.maybeRunAutoBackup(
      docsRoot: docs.path,
      prefs: prefs,
    );
    if (result != null) {
      AppLog.instance.info(
        'backup',
        'Automatic local backup complete: ${result.fileName} '
            '(${result.metaFileCount} metadata files)',
      );
    }
  } on Object catch (e, st) {
    AppLog.instance.warn(
      'backup',
      'Automatic local backup failed',
      details: '$e\n$st',
    );
  }
}

class ReaderApp extends StatefulWidget {
  const ReaderApp({super.key});

  @override
  State<ReaderApp> createState() => _ReaderAppState();
}

class _ReaderAppState extends State<ReaderApp> {
  late Future<AppPrefs> _prefs;
  Completer<void>? _splashGate;

  @override
  void initState() {
    super.initState();
    _prefs = _startup();
  }

  /// Boots preferences and, when animations are enabled, keeps the splash up
  /// until its entrance sequence (logo animation and wordmark reveal) finishes.
  /// Without this gate the fast startup path replaces the animated splash with
  /// HomePage's static placeholder before the Lottie can play a single frame.
  Future<AppPrefs> _startup() async {
    final prefsFuture = _bootstrap();
    final disableAnimations = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (disableAnimations) return prefsFuture;
    final gate = _splashGate = Completer<void>();
    final splashFuture = gate.future.timeout(
      BrandSplash.totalDuration + const Duration(seconds: 1),
      onTimeout: () {},
    );
    final results = await Future.wait<Object?>([
      prefsFuture,
      splashFuture,
    ], eagerError: true);
    return results.first! as AppPrefs;
  }

  void _onSplashCompleted() {
    final gate = _splashGate;
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  @override
  Widget build(BuildContext context) {
    const transitions = PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    );
    const snackbar = SnackBarThemeData(behavior: SnackBarBehavior.floating);
    const card = CardThemeData(elevation: 0, clipBehavior: Clip.antiAlias);
    return FutureBuilder<AppPrefs>(
      future: _prefs,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _StartupError(
            error: snapshot.error!,
            onRetry: () => setState(() {
              _splashGate = null;
              _prefs = _startup();
            }),
          );
        }
        if (!snapshot.hasData) {
          // 与首页首屏共用同一张闪屏：初始化完成后切到 HomePage 时
          // logo 不会跳变，用户只看到一次启动画面。
          return BrandSplash(onCompleted: _onSplashCompleted);
        }
        final prefs = snapshot.data!;
        // 主题切换（App 内菜单）即时生效：随 AppPrefs 重建 MaterialApp
        // 品牌松绿（docs/style.md token），全局种子统一
        const brandPine = Color(0xFF1F6F54);
        return ListenableBuilder(
          listenable: prefs,
          builder: (context, _) => MaterialApp(
            onGenerateTitle: (context) => context.s('app.title'),
            locale: prefs.appLanguage.locale,
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: AppStrings.localizationsDelegates,
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: brandPine),
              // 页面底色统一为纯白（手机应用最常见），M3 种子默认的
              // 灰调 surface 不再使用；深色保持种子默认
              scaffoldBackgroundColor: Colors.white,
              // Header 以 home 为准（docs/style.md 基准）：与屏底
              // 同色、无 tint，滚动后 3dp 阴影明确「浮在内容之上」；
              // 标题全 app 统一 17sp / w600
              appBarTheme: const AppBarTheme(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 3,
                elevation: 0,
                titleTextStyle: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
              useMaterial3: true,
              pageTransitionsTheme: transitions,
              snackBarTheme: snackbar,
              cardTheme: card,
            ),
            darkTheme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: brandPine,
                brightness: Brightness.dark,
              ),
              // 深色 header 保持种子 surface 底，滚动阴影行为与浅色一致；
              // 标题与浅色统一 17sp / w600
              appBarTheme: const AppBarTheme(
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 3,
                elevation: 0,
                titleTextStyle: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              useMaterial3: true,
              pageTransitionsTheme: transitions,
              snackBarTheme: snackbar,
              cardTheme: card,
            ),
            themeMode: prefs.mode,
            builder: (context, child) => TapFeedbackRegion(
              enabled: prefs.tapFeedback,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child ?? const SizedBox.shrink(),
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: PdfExportProgressBanner(),
                  ),
                ],
              ),
            ),
            home: const HomePage(),
          ),
        );
      },
    );
  }
}

/// 初始化失败（libgit2 / CA 证书 / 偏好加载）时的兜底页：
/// 不再无限停在闪屏，给出可读错误与重试入口。
class _StartupError extends StatelessWidget {
  const _StartupError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.forLocale(PlatformDispatcher.instance.locale);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Colors.white,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset(
                  'design/icons/icon_page_transparent.svg',
                  width: 96,
                ),
                const SizedBox(height: 24),
                Text(
                  strings.get('startup.failed'),
                  style: const TextStyle(
                    fontSize: 18,
                    color: Color(0xFF1F2937),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF6B7280),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 20),
                TextButton(
                  onPressed: onRetry,
                  child: Text(strings.get('startup.retry')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
