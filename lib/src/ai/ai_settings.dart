import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_permissions.dart';
import 'ai_types.dart';

/// Non-secret AI provider settings.
///
/// AI is disabled by default. These keys are intentionally not part of
/// [AppPrefs] or the backup allowlist in `MetaBackup`, so AI configuration and
/// usage never leak into `.meta` exports or backups. The API key lives in
/// `AiSecretStore` (platform secure storage).
class AiSettings extends ChangeNotifier {
  AiSettings._(
    this._enabled,
    this._baseUrl,
    this._model,
    this._allowInsecureHttp,
    this._allowMetaWrite,
    this._allowLocalWrite,
    this._allowDiagnostics,
  );

  static const enabledKey = 'pullread.ai.enabled';
  static const baseUrlKey = 'pullread.ai.baseUrl';
  static const modelKey = 'pullread.ai.model';
  static const allowInsecureHttpKey = 'pullread.ai.allowInsecureHttp';
  static const allowMetaWriteKey = 'pullread.ai.allowMetaWrite';
  static const allowLocalWriteKey = 'pullread.ai.allowLocalWrite';
  static const allowDiagnosticsKey = 'pullread.ai.allowDiagnostics';

  static const storageKeys = <String>{
    enabledKey,
    baseUrlKey,
    modelKey,
    allowInsecureHttpKey,
    allowMetaWriteKey,
    allowLocalWriteKey,
    allowDiagnosticsKey,
  };

  static const defaultBaseUrl = 'https://api.openai.com/v1';
  static const defaultModel = 'gpt-4o-mini';

  static AiSettings? _instance;
  static AiSettings? get instance => _instance;

  /// Test-only reset so [load] reads preferences again.
  @visibleForTesting
  static void resetForTest() {
    _instance = null;
  }

  bool _enabled;
  String _baseUrl;
  String _model;
  bool _allowInsecureHttp;
  bool _allowMetaWrite;
  bool _allowLocalWrite;
  bool _allowDiagnostics;

  bool get enabled => _enabled;
  String get baseUrl => _baseUrl;
  String get model => _model;
  bool get allowInsecureHttp => _allowInsecureHttp;
  bool get allowMetaWrite => _allowMetaWrite;
  bool get allowLocalWrite => _allowLocalWrite;
  bool get allowDiagnostics => _allowDiagnostics;

  AiPermissions get permissions => AiPermissions(
    metaWrite: _allowMetaWrite,
    localWrite: _allowLocalWrite,
    diagnosticsRead: _allowDiagnostics,
  );

  AiProviderConfig get config => AiProviderConfig(
    baseUrl: _baseUrl,
    model: _model,
    allowInsecureHttp: _allowInsecureHttp,
  );

  AiException? validate({String? apiKey}) =>
      validateAiConfig(config, apiKey: apiKey);

  static Future<AiSettings> load() async {
    if (_instance != null) return _instance!;
    var enabled = false;
    var baseUrl = defaultBaseUrl;
    var model = defaultModel;
    var allowInsecureHttp = false;
    var allowMetaWrite = false;
    var allowLocalWrite = false;
    var allowDiagnostics = false;
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      enabled = sp.getBool(enabledKey) ?? false;
      final storedBase = sp.getString(baseUrlKey);
      if (storedBase != null) baseUrl = storedBase.trim();
      final storedModel = sp.getString(modelKey);
      if (storedModel != null) model = storedModel.trim();
      allowInsecureHttp = sp.getBool(allowInsecureHttpKey) ?? false;
      allowMetaWrite = sp.getBool(allowMetaWriteKey) ?? false;
      allowLocalWrite = sp.getBool(allowLocalWriteKey) ?? false;
      allowDiagnostics = sp.getBool(allowDiagnosticsKey) ?? false;
    } on Object {
      // Missing/corrupt preferences keep the safe defaults (disabled).
    }
    return _instance = AiSettings._(
      enabled,
      baseUrl,
      model,
      allowInsecureHttp,
      allowMetaWrite,
      allowLocalWrite,
      allowDiagnostics,
    );
  }

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    _enabled = value;
    notifyListeners();
    await _writeBool(enabledKey, value);
  }

  Future<void> setBaseUrl(String value) async {
    final trimmed = value.trim();
    if (trimmed == _baseUrl) return;
    _baseUrl = trimmed;
    notifyListeners();
    await _writeString(baseUrlKey, trimmed);
  }

  Future<void> setModel(String value) async {
    final trimmed = value.trim();
    if (trimmed == _model) return;
    _model = trimmed;
    notifyListeners();
    await _writeString(modelKey, trimmed);
  }

  Future<void> setAllowInsecureHttp(bool value) async {
    if (value == _allowInsecureHttp) return;
    _allowInsecureHttp = value;
    notifyListeners();
    await _writeBool(allowInsecureHttpKey, value);
  }

  Future<void> setAllowMetaWrite(bool value) async {
    if (value == _allowMetaWrite) return;
    _allowMetaWrite = value;
    notifyListeners();
    await _writeBool(allowMetaWriteKey, value);
  }

  Future<void> setAllowLocalWrite(bool value) async {
    if (value == _allowLocalWrite) return;
    _allowLocalWrite = value;
    notifyListeners();
    await _writeBool(allowLocalWriteKey, value);
  }

  Future<void> setAllowDiagnostics(bool value) async {
    if (value == _allowDiagnostics) return;
    _allowDiagnostics = value;
    notifyListeners();
    await _writeBool(allowDiagnosticsKey, value);
  }

  Future<void> _writeBool(String key, bool value) async {
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setBool(key, value);
    } on Object {
      // Keep the in-memory value for the current session.
    }
  }

  Future<void> _writeString(String key, String value) async {
    try {
      final sp = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
      );
      await sp.setString(key, value);
    } on Object {
      // Keep the in-memory value for the current session.
    }
  }
}
