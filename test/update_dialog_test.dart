import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pullread/src/ui/settings/about_page.dart';
import 'package:pullread/src/ui/update/update_check.dart';
import 'package:pullread/src/ui/update/update_dialog.dart';
import 'package:pullread/src/update/app_update_installer.dart';
import 'package:pullread/src/update/app_update_service.dart';
import 'package:pullread/src/update/app_version.dart';

class _FakeInstaller implements UpdateInstaller {
  _FakeInstaller({this.canInstall = true});

  bool canInstall;
  UpdateInstallLaunch installResult = UpdateInstallLaunch.started;
  int openSettingsCalls = 0;
  final List<String> installPaths = [];

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> openInstallSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<UpdateInstallLaunch> installApk(String path) async {
    installPaths.add(path);
    return installResult;
  }
}

class _FakeUpdateService extends AppUpdateService {
  _FakeUpdateService({required this.file, this.failDownload = false})
    : super(currentVersion: '3.2.0');

  final File file;
  final bool failDownload;
  int downloadCalls = 0;

  @override
  Future<File> downloadApk(
    AppRelease release, {
    Directory? directory,
    void Function(int received, int? total)? onProgress,
  }) async {
    downloadCalls++;
    if (failDownload) {
      throw const UpdateDownloadException('network down');
    }
    onProgress?.call(3, 6);
    onProgress?.call(6, 6);
    return file;
  }
}

AppRelease _release({String version = '3.3.0', bool withApk = true}) {
  final parsed = AppVersion.tryParse(version)!;
  return AppRelease(
    tagName: 'v$version',
    version: parsed,
    releaseUri: Uri.parse(
      'https://github.com/interset-wq/pullread/releases/tag/v$version',
    ),
    notes: '### Added\n- In-app update checks',
    apkUri: withApk ? Uri.parse('https://example.test/app-release.apk') : null,
    apkSize: 6,
  );
}

Map<String, Object?> _releaseJson({
  String tag = 'v3.3.0',
  bool includeApk = true,
}) => {
  'tag_name': tag,
  'html_url': 'https://github.com/interset-wq/pullread/releases/tag/$tag',
  'body': '### Added\n- In-app update checks',
  'draft': false,
  'prerelease': false,
  'assets': [
    if (includeApk)
      {
        'name': 'app-release.apk',
        'browser_download_url': 'https://example.test/app-release.apk',
        'size': 6,
      },
  ],
};

Future<void> _tapUpdateTile(WidgetTester tester) async {
  final tile = find.byKey(const ValueKey('about-update-check'));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _pumpDialog(WidgetTester tester, Widget dialog) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('open-dialog'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open-dialog'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late File apk;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-update-dialog-');
    apk = File('${temp.path}/PullRead-v3.3.0.apk')
      ..writeAsStringSync('apk-bytes');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('app_icon'), (
      call,
    ) async {
      if (call.method == 'getInfo') {
        return {
          'versionName': '3.2.0',
          'versionCode': 52,
          'packageName': 'com.intersetwq.pullread',
        };
      }
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('app_icon'), null);
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  testWidgets('Android dialog downloads and hands the APK to the installer', (
    tester,
  ) async {
    final service = _FakeUpdateService(file: apk);
    final installer = _FakeInstaller();
    await _pumpDialog(
      tester,
      UpdateAvailableDialog(
        release: _release(),
        currentVersion: '3.2.0',
        service: service,
        installer: installer,
        isAndroid: true,
      ),
    );

    expect(find.text('Update available'), findsOneWidget);
    expect(find.textContaining('v3.3.0 is available'), findsOneWidget);
    expect(find.textContaining('In-app update checks'), findsOneWidget);
    expect(find.textContaining('fastest working channel'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Download update'));
    await tester.pumpAndSettle();

    expect(service.downloadCalls, 1);
    expect(installer.installPaths, [apk.path]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets(
    'Android dialog requests unknown-app permission before download',
    (tester) async {
      final service = _FakeUpdateService(file: apk);
      final installer = _FakeInstaller(canInstall: false);
      await _pumpDialog(
        tester,
        UpdateAvailableDialog(
          release: _release(),
          currentVersion: '3.2.0',
          service: service,
          installer: installer,
          isAndroid: true,
        ),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Download update'));
      await tester.pumpAndSettle();

      expect(installer.openSettingsCalls, 1);
      expect(service.downloadCalls, 0);
      expect(installer.installPaths, isEmpty);
      expect(find.textContaining('Install unknown apps'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Open settings'),
        findsOneWidget,
      );

      installer.canInstall = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Open settings'));
      await tester.pumpAndSettle();

      expect(service.downloadCalls, 1);
      expect(installer.installPaths, [apk.path]);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets('Android dialog reports download errors and offers retry', (
    tester,
  ) async {
    final service = _FakeUpdateService(file: apk, failDownload: true);
    final installer = _FakeInstaller();
    await _pumpDialog(
      tester,
      UpdateAvailableDialog(
        release: _release(),
        currentVersion: '3.2.0',
        service: service,
        installer: installer,
        isAndroid: true,
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Download update'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.textContaining('Could not download the update'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
    expect(installer.installPaths, isEmpty);
  });

  testWidgets('non-Android dialog keeps the download-page action', (
    tester,
  ) async {
    final service = _FakeUpdateService(file: apk);
    await _pumpDialog(
      tester,
      UpdateAvailableDialog(
        release: _release(withApk: false),
        currentVersion: '3.2.0',
        service: service,
        isAndroid: false,
      ),
    );
    expect(
      find.widgetWithText(FilledButton, 'Open download page'),
      findsOneWidget,
    );
    expect(find.text('Download update'), findsNothing);
  });

  testWidgets('About page checks manually and shows the update dialog', (
    tester,
  ) async {
    final installer = _FakeInstaller();
    final service = AppUpdateService(
      currentVersion: '3.2.0',
      client: MockClient(
        (_) async => http.Response(jsonEncode(_releaseJson()), 200),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AboutPage(
          updateService: service,
          installer: installer,
          isAndroid: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Check for updates'), findsOneWidget);

    await _tapUpdateTile(tester);

    expect(find.text('Update available'), findsOneWidget);
    expect(find.textContaining('v3.3.0 is available'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Later'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('About page reports up-to-date and check failures', (
    tester,
  ) async {
    final current = AppUpdateService(
      currentVersion: '3.2.0',
      client: MockClient(
        (_) async =>
            http.Response(jsonEncode(_releaseJson(tag: 'v3.2.0')), 200),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: AboutPage(updateService: current, isAndroid: true)),
    );
    await tester.pump();
    await _tapUpdateTile(tester);
    expect(find.textContaining('up to date'), findsOneWidget);

    final failed = AppUpdateService(
      currentVersion: '3.2.0',
      client: MockClient((_) async => http.Response('offline', 503)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AboutPage(
          key: const ValueKey('about-failed'),
          updateService: failed,
          isAndroid: true,
        ),
      ),
    );
    await tester.pump();
    await _tapUpdateTile(tester);
    expect(find.textContaining('Could not check for updates'), findsOneWidget);
  });

  testWidgets('launch check prompts only when a newer release exists', (
    tester,
  ) async {
    final installer = _FakeInstaller();
    var tag = 'v3.3.0';
    final service = AppUpdateService(
      currentVersion: '3.2.0',
      client: MockClient(
        (_) async => http.Response(jsonEncode(_releaseJson(tag: tag)), 200),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => checkForUpdateOnLaunch(
                  context,
                  service: service,
                  installer: installer,
                  isAndroid: true,
                ),
                child: const Text('start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Later'));
    await tester.pumpAndSettle();
    tag = 'v3.2.0';
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
