import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/ai/ai_permissions.dart';
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/ai/ai_types.dart';
import 'package:pullread/src/backup/meta_backup.dart';
import 'package:pullread/src/diagnostics/app_log.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryCredentialBackend memory;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppPrefs.resetForTest();
    AiSettings.resetForTest();
    memory = MemoryCredentialBackend();
    AiSecretStore.setBackendForTest(memory);
  });

  tearDown(() {
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(null);
    AppPrefs.resetForTest();
  });

  test(
    'AI is disabled by default and persists non-secret settings only',
    () async {
      final settings = await AiSettings.load();
      expect(settings.enabled, isFalse);
      expect(settings.baseUrl, AiSettings.defaultBaseUrl);
      expect(settings.model, AiSettings.defaultModel);
      expect(settings.allowInsecureHttp, isFalse);
      expect(settings.allowMetaWrite, isFalse);
      expect(settings.allowLocalWrite, isFalse);
      expect(settings.allowDiagnostics, isFalse);
      expect(settings.permissions.any, isFalse);
      expect(settings.validate(apiKey: ''), isNotNull);
      expect(settings.validate(apiKey: '')!.kind, AiErrorKind.missingApiKey);

      await settings.setEnabled(true);
      await settings.setBaseUrl('https://api.example.com/v1/');
      await settings.setModel('demo-model');
      await settings.setAllowInsecureHttp(true);
      await settings.setAllowMetaWrite(true);
      await settings.setAllowLocalWrite(true);
      await settings.setAllowDiagnostics(true);
      await AiSecretStore.write('sk-super-secret');

      expect(memory.values[AiSecretStore.storageKey], 'sk-super-secret');
      final sp = await SharedPreferences.getInstance();
      final keys = sp.getKeys();
      expect(keys, containsAll(AiSettings.storageKeys));
      expect(keys, isNot(contains(AiSecretStore.storageKey)));
      for (final value in sp.getKeys().map(sp.get)) {
        expect('$value', isNot(contains('sk-super-secret')));
      }

      AiSettings.resetForTest();
      final reloaded = await AiSettings.load();
      expect(reloaded.enabled, isTrue);
      expect(reloaded.baseUrl, 'https://api.example.com/v1/');
      expect(reloaded.model, 'demo-model');
      expect(reloaded.allowInsecureHttp, isTrue);
      expect(reloaded.allowMetaWrite, isTrue);
      expect(reloaded.allowLocalWrite, isTrue);
      expect(reloaded.allowDiagnostics, isTrue);
      expect(
        reloaded.permissions,
        const AiPermissions(
          metaWrite: true,
          localWrite: true,
          diagnosticsRead: true,
        ),
      );
      expect(await AiSecretStore.read(), 'sk-super-secret');

      await AiSecretStore.write('   ');
      expect(memory.values.containsKey(AiSecretStore.storageKey), isFalse);
    },
  );

  test('AI keys are excluded from preference backups and exports', () async {
    expect(
      AppPrefs.kBackupPreferenceKeys.intersection(AiSettings.storageKeys),
      isEmpty,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'themeMode': 'dark',
      AiSettings.enabledKey: true,
      AiSettings.baseUrlKey: 'https://api.example.com/v1',
      AiSettings.modelKey: 'demo-model',
      AiSettings.allowInsecureHttpKey: true,
      AiSecretStore.storageKey: 'sk-must-not-leak',
    });

    final backupSettings = await MetaBackup.readBackupSettings();
    expect(backupSettings['themeMode'], 'dark');
    for (final key in backupSettings.keys) {
      expect(key.startsWith('pullread.ai.'), isFalse);
    }

    final docs = Directory.systemTemp.createTempSync('pullread-ai-backup-');
    addTearDown(() {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    });
    final exported = await MetaBackup.exportToFile(docsRoot: docs.path);
    final archive = ZipDecoder().decodeBytes(
      File(exported.path).readAsBytesSync(),
    );
    final settingsBytes = archive.findFile('settings.json')!.readBytes();
    final exportedSettings =
        jsonDecode(utf8.decode(settingsBytes!)) as Map<String, Object?>;
    expect(exportedSettings['themeMode'], 'dark');
    for (final key in exportedSettings.keys) {
      expect(key.startsWith('pullread.ai.'), isFalse, reason: key);
    }
    expect(utf8.decode(settingsBytes), isNot(contains('sk-must-not-leak')));
    expect(p.basename(exported.path), startsWith('pullread-backup-'));
  });

  test('diagnostics redaction masks API keys and Bearer tokens', () {
    const key = 'sk-abcdefghijklmnop';
    final redacted = redactSensitive(
      'AI request failed Authorization: Bearer $key '
      'api_key=other-secret x-api-key: third-secret',
    );
    expect(redacted, isNot(contains(key)));
    expect(redacted, isNot(contains('other-secret')));
    expect(redacted, isNot(contains('third-secret')));
    expect(redacted, contains('api_key=***'));
  });
}
