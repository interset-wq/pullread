import 'package:flutter/services.dart';

enum UpdateInstallLaunch { started, permissionRequired, failed }

/// Installs a downloaded APK through the Android system package installer.
abstract interface class UpdateInstaller {
  Future<bool> canRequestPackageInstalls();

  Future<bool> openInstallSettings();

  Future<UpdateInstallLaunch> installApk(String path);
}

const MethodChannel _updateChannel = MethodChannel('pullread/updater');

class MethodChannelUpdateInstaller implements UpdateInstaller {
  const MethodChannelUpdateInstaller({this.channel = _updateChannel});

  final MethodChannel channel;

  @override
  Future<bool> canRequestPackageInstalls() async {
    try {
      return await channel.invokeMethod<bool>('canInstall') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> openInstallSettings() async {
    try {
      return await channel.invokeMethod<bool>('openInstallSettings') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<UpdateInstallLaunch> installApk(String path) async {
    try {
      final result = await channel.invokeMethod<String>('installApk', {
        'path': path,
      });
      return switch (result) {
        'started' => UpdateInstallLaunch.started,
        'permission_required' => UpdateInstallLaunch.permissionRequired,
        _ => UpdateInstallLaunch.failed,
      };
    } on MissingPluginException {
      return UpdateInstallLaunch.failed;
    } on PlatformException {
      return UpdateInstallLaunch.failed;
    }
  }
}
