import 'dart:async';

import 'package:flutter/services.dart';

/// Semantic version of the app or a published release (`major.minor.patch`).
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static final RegExp _pattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:\+[0-9A-Za-z.-]+)?$',
  );

  /// Parses strict three-part versions; optional leading `v` and build
  /// metadata (`+52`) are accepted, pre-release suffixes are not.
  static AppVersion? tryParse(String? raw) {
    if (raw == null) return null;
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;
    return AppVersion(major, minor, patch);
  }

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;

  bool operator <(AppVersion other) => compareTo(other) < 0;

  bool operator >=(AppVersion other) => compareTo(other) >= 0;

  bool operator <=(AppVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      major == other.major &&
      minor == other.minor &&
      patch == other.patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// Version information exposed by the native `app_icon` channel.
class AppVersionInfo {
  const AppVersionInfo({
    required this.versionName,
    this.versionCode,
    this.packageName,
  });

  final String versionName;
  final int? versionCode;
  final String? packageName;

  String get displayVersion =>
      versionCode == null ? versionName : '$versionName+$versionCode';
}

const MethodChannel _versionChannel = MethodChannel('app_icon');

/// Reads the running app's version from Android/iOS. Returns null when the
/// platform channel is unavailable (for example in widget tests or desktop).
Future<AppVersionInfo?> readAppVersionInfo() async {
  try {
    final raw = await _versionChannel
        .invokeMethod<Object?>('getInfo')
        .timeout(const Duration(seconds: 3));
    if (raw is! Map) return null;
    final versionName = raw['versionName'];
    if (versionName is! String || versionName.trim().isEmpty) return null;
    final rawCode = raw['versionCode'];
    final versionCode = rawCode is num
        ? rawCode.toInt()
        : int.tryParse('${rawCode ?? ''}');
    final rawPackage = raw['packageName'];
    return AppVersionInfo(
      versionName: versionName.trim(),
      versionCode: versionCode,
      packageName: rawPackage is String ? rawPackage : null,
    );
  } on Object {
    return null;
  }
}
