import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/backup/meta_backup.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/git/sync_policy.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/home_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late Directory repo;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('sync-policy-');
    final repos = Directory('${docs.path}${Platform.pathSeparator}repos')
      ..createSync();
    repo = Directory('${repos.path}${Platform.pathSeparator}notes')
      ..createSync();
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  tearDown(() {
    try {
      if (docs.existsSync()) docs.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup on platforms with delayed handles.
    }
  });

  group('SyncFrequency', () {
    test('parses persisted values and falls back to launch', () {
      expect(SyncFrequency.parse('launch'), SyncFrequency.launch);
      expect(SyncFrequency.parse('15m'), SyncFrequency.every15Minutes);
      expect(SyncFrequency.parse('hourly'), SyncFrequency.hourly);
      expect(SyncFrequency.parse('6h'), SyncFrequency.every6Hours);
      expect(SyncFrequency.parse('daily'), SyncFrequency.daily);
      expect(SyncFrequency.parse('nope'), SyncFrequency.launch);
      expect(SyncFrequency.parse(null), SyncFrequency.launch);
    });

    test('interval policies throttle resumes while launch only is skipped', () {
      final now = DateTime(2026, 12, 26, 10);
      expect(
        isAutoSyncDue(
          frequency: SyncFrequency.launch,
          lastAttemptAt: null,
          now: now,
        ),
        isFalse,
      );
      expect(
        isAutoSyncDue(
          frequency: SyncFrequency.hourly,
          lastAttemptAt: null,
          now: now,
        ),
        isTrue,
      );
      expect(
        isAutoSyncDue(
          frequency: SyncFrequency.hourly,
          lastAttemptAt: now.subtract(const Duration(minutes: 59)),
          now: now,
        ),
        isFalse,
      );
      expect(
        isAutoSyncDue(
          frequency: SyncFrequency.hourly,
          lastAttemptAt: now.subtract(const Duration(hours: 1)),
          now: now,
        ),
        isTrue,
      );
      expect(
        isAutoSyncDue(
          frequency: SyncFrequency.every15Minutes,
          lastAttemptAt: now.add(const Duration(minutes: 5)),
          now: now,
        ),
        isTrue,
        reason: 'clock moved backwards should not stall sync',
      );
    });
  });

  test('sync frequency and last attempt persist in AppPrefs', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.syncFrequency, SyncFrequency.launch);
    expect(prefs.lastAutoSyncAt, isNull);
    expect(prefs.silentPull, isFalse);

    await prefs.setSilentPull(true);
    await prefs.setSyncFrequency(SyncFrequency.every6Hours);
    final attempt = DateTime(2026, 12, 26, 9, 30);
    await prefs.markAutoSyncAttempt(attempt);

    final backup = await MetaBackup.readBackupSettings();
    expect(backup['silentPull'], isTrue);
    expect(backup['syncFrequency'], '6h');
    expect(backup.containsKey('lastAutoSyncAt'), isFalse);

    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.silentPull, isTrue);
    expect(reloaded.syncFrequency, SyncFrequency.every6Hours);
    expect(reloaded.lastAutoSyncAt, attempt);

    await reloaded.reloadFromPreferences();
    expect(reloaded.syncFrequency, SyncFrequency.every6Hours);
    expect(reloaded.lastAutoSyncAt, attempt);
  });

  test('invalid persisted sync frequency falls back to launch', () async {
    SharedPreferences.setMockInitialValues({
      'silentPull': true,
      'syncFrequency': 'weekly',
    });
    AppPrefs.resetForTest();
    final prefs = await AppPrefs.load();
    expect(prefs.syncFrequency, SyncFrequency.launch);
  });

  test('sync failures persist, truncate and clear on success', () {
    final at = DateTime.utc(2026, 12, 26, 10);
    RepoMeta.recordSyncFailure(
      repo.path,
      message: 'x' * 400,
      diverged: true,
      at: at,
    );
    final issue = RepoMeta.readSyncIssue(repo.path);
    expect(issue, isNotNull);
    expect(issue!.message.length, 300);
    expect(issue.message.endsWith('…'), isTrue);
    expect(issue.diverged, isTrue);
    expect(issue.at, at);
    expect(RepoMeta.read(repo.path)!.syncIssue!.diverged, isTrue);

    RepoMeta.touchSynced(repo.path);
    expect(RepoMeta.readSyncIssue(repo.path), isNull);
    expect(RepoMeta.read(repo.path)!.syncIssue, isNull);

    RepoMeta.recordSyncFailure(repo.path, message: 'offline', diverged: false);
    expect(RepoMeta.readSyncIssue(repo.path)!.message, 'offline');
    RepoMeta.clearSyncIssue(repo.path);
    expect(RepoMeta.readSyncIssue(repo.path), isNull);

    // Empty messages are ignored rather than overwriting real diagnostics.
    RepoMeta.recordSyncFailure(repo.path, message: '   ', diverged: false);
    expect(RepoMeta.readSyncIssue(repo.path), isNull);

    RepoMeta.writeClone(repo.path, url: 'https://example.com/a/b.git');
    RepoMeta.recordSyncFailure(repo.path, message: 'diverged', diverged: true);
    RepoMeta.writeClone(repo.path, url: 'https://example.com/a/b.git');
    expect(RepoMeta.readSyncIssue(repo.path), isNull);
  });

  testWidgets('home repository card shows sync issue warnings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeRepoCard(
            name: 'notes',
            pinned: false,
            onTap: _noop,
            actions: const [],
            onAction: _noopAction,
            syncIssue: 'Sync paused: remote history diverged',
            syncIssueConflict: true,
          ),
        ),
      ),
    );
    expect(find.text('Sync paused: remote history diverged'), findsOneWidget);
    expect(find.byIcon(Icons.sync_problem), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeRepoCard(
            name: 'notes',
            pinned: false,
            onTap: _noop,
            actions: const [],
            onAction: _noopAction,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.sync_problem), findsNothing);
    expect(find.byIcon(Icons.error_outline), findsNothing);
  });
}

void _noop() {}

void _noopAction(String _) {}
