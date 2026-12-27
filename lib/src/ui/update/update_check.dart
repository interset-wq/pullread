import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../update/app_update_installer.dart';
import '../../update/app_update_service.dart';
import 'update_dialog.dart';

/// Checks for a newer release when the app starts and prompts when available.
///
/// Launch checks only run on Android/iOS and stay silent on network failures;
/// the manual check in About reports errors explicitly.
Future<void> checkForUpdateOnLaunch(
  BuildContext context, {
  AppUpdateService? service,
  UpdateInstaller? installer,
  bool? isAndroid,
  bool? isIOS,
}) async {
  final android = isAndroid ?? Platform.isAndroid;
  final ios = isIOS ?? (!android && Platform.isIOS);
  if (!android && !ios) return;
  final updater = service ?? AppUpdateService();
  try {
    final result = await updater.check();
    final release = result.release;
    if (release == null || !context.mounted) return;
    await showUpdateAvailableDialog(
      context,
      release: release,
      currentVersion: result.currentVersion.toString(),
      service: updater,
      installer: installer,
      isAndroid: android,
    );
  } on Object {
    // Startup checks are best-effort and never block reading.
  }
}
