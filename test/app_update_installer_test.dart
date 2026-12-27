import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/update/app_update_installer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('pullread/updater');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('maps native update installer responses', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'canInstall' => true,
        'openInstallSettings' => true,
        'installApk' => 'started',
        _ => null,
      };
    });
    const installer = MethodChannelUpdateInstaller();

    expect(await installer.canRequestPackageInstalls(), isTrue);
    expect(await installer.openInstallSettings(), isTrue);
    expect(
      await installer.installApk('/cache/updates/PullRead-v3.3.0.apk'),
      UpdateInstallLaunch.started,
    );
    expect(calls.map((c) => c.method), [
      'canInstall',
      'openInstallSettings',
      'installApk',
    ]);
    expect(calls.last.arguments, {
      'path': '/cache/updates/PullRead-v3.3.0.apk',
    });
  });

  test('maps permission_required and failed install results', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'installApk') return 'permission_required';
      return false;
    });
    const installer = MethodChannelUpdateInstaller();
    expect(await installer.canRequestPackageInstalls(), isFalse);
    expect(await installer.openInstallSettings(), isFalse);
    expect(
      await installer.installApk('/cache/updates/update.apk'),
      UpdateInstallLaunch.permissionRequired,
    );

    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'failed', message: 'no installer');
    });
    expect(await installer.canRequestPackageInstalls(), isFalse);
    expect(await installer.openInstallSettings(), isFalse);
    expect(
      await installer.installApk('/cache/updates/update.apk'),
      UpdateInstallLaunch.failed,
    );
  });

  test('falls back safely when the native channel is unavailable', () async {
    messenger.setMockMethodCallHandler(channel, null);
    const installer = MethodChannelUpdateInstaller();
    expect(await installer.canRequestPackageInstalls(), isFalse);
    expect(await installer.openInstallSettings(), isFalse);
    expect(
      await installer.installApk('/cache/updates/update.apk'),
      UpdateInstallLaunch.failed,
    );
  });
}
