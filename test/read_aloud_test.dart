import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/reader/read_aloud.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:pullread/src/ui/reader/read_aloud_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> nativeCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
    ReadAloudController.instance.resetForTest();
    nativeCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(ReadAloudController.channel, (
      call,
    ) async {
      nativeCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    ReadAloudController.instance.resetForTest();
    messenger.setMockMethodCallHandler(ReadAloudController.channel, null);
  });

  Future<void> sendNative(String method, [Object? arguments]) async {
    await messenger.handlePlatformMessage(
      ReadAloudController.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }

  Future<int> startSession(
    ReadAloudController controller, {
    int startIndex = 0,
  }) {
    return controller.start(
      segments: const ['First paragraph.', 'Second paragraph.'],
      startIndex: startIndex,
      rate: 1.0,
      language: 'en-US',
      title: 'Chapter One',
      notificationTitle: 'Reading aloud · Chapter One',
      pausedLabel: 'Paused',
      pauseLabel: 'Pause reading',
      resumeLabel: 'Resume reading',
      stopLabel: 'Stop reading',
      channelName: 'Read aloud',
    );
  }

  group('decodeReadAloudSegments', () {
    test('accepts iOS raw JSON and Android quoted JSON strings', () {
      expect(decodeReadAloudSegments(jsonEncode(['a', 'b'])), ['a', 'b']);
      expect(decodeReadAloudSegments(jsonEncode(jsonEncode(['a', ' b ']))), [
        'a',
        'b',
      ]);
      expect(decodeReadAloudSegments(['a', '']), ['a']);
      expect(decodeReadAloudSegments('null'), isEmpty);
      expect(decodeReadAloudSegments('not json'), isEmpty);
    });
  });

  test('rate clamps and language detection prefers CJK document text', () {
    expect(normalizeReadAloudRate(0.1), 0.5);
    expect(normalizeReadAloudRate(9), 2.0);
    expect(
      detectReadAloudLanguage(const ['这是一段中文正文'], uiLanguageCode: 'en'),
      'zh-CN',
    );
    expect(
      detectReadAloudLanguage(const ['Plain English'], uiLanguageCode: 'zh'),
      'zh-CN',
    );
    expect(
      detectReadAloudLanguage(const ['Plain English'], uiLanguageCode: 'en'),
      'en-US',
    );
  });

  test(
    'controller forwards commands and tracks native progress/state',
    () async {
      final controller = ReadAloudController.instance;
      final session = await startSession(controller, startIndex: 1);
      expect(session, 1);
      expect(controller.state, ReadAloudState.playing);
      expect(controller.index, 1);
      expect(controller.segmentCount, 2);
      final startArgs = nativeCalls.single.arguments as Map;
      expect(nativeCalls.single.method, 'start');
      expect(startArgs['segments'], ['First paragraph.', 'Second paragraph.']);
      expect(startArgs['startIndex'], 1);
      expect(startArgs['language'], 'en-US');
      expect(startArgs['notificationTitle'], 'Reading aloud · Chapter One');

      await sendNative('onProgress', {'index': 0});
      expect(controller.index, 0);
      await sendNative('onState', {'state': 'paused'});
      expect(controller.state, ReadAloudState.paused);
      await controller.resume();
      expect(nativeCalls.last.method, 'resume');
      expect(controller.state, ReadAloudState.playing);

      await controller.pause();
      expect(nativeCalls.last.method, 'pause');
      expect(controller.state, ReadAloudState.paused);

      await controller.setRate(1.5);
      expect(nativeCalls.last.method, 'setRate');
      expect((nativeCalls.last.arguments as Map)['rate'], 1.5);
      expect(controller.rate, 1.5);

      await controller.restart();
      expect(nativeCalls.last.method, 'start');
      expect((nativeCalls.last.arguments as Map)['startIndex'], 0);
      expect(controller.index, 0);
      expect(controller.state, ReadAloudState.playing);

      await sendNative('onState', {'state': 'completed'});
      expect(controller.state, ReadAloudState.stopped);
      expect(controller.completionSerial, 1);
    },
  );

  test(
    'controller surfaces native errors and rejects start failures',
    () async {
      final controller = ReadAloudController.instance;
      await startSession(controller);
      await sendNative('onError', {'message': 'engine failed'});
      expect(controller.state, ReadAloudState.stopped);
      expect(controller.errorSerial, 1);
      expect(controller.lastError, 'engine failed');

      controller.resetForTest();
      messenger.setMockMethodCallHandler(ReadAloudController.channel, (
        call,
      ) async {
        throw PlatformException(code: 'failed', message: 'no engine');
      });
      await expectLater(
        startSession(controller),
        throwsA(isA<ReadAloudException>()),
      );
      expect(controller.state, ReadAloudState.stopped);
      expect(controller.segmentCount, 0);
    },
  );

  test('read-aloud positions are stored in .meta and cleared on finish', () {
    final root = Directory.systemTemp.createTempSync('pullread-tts-meta-');
    addTearDown(() {
      try {
        root.deleteSync(recursive: true);
      } on Object {
        // Ignore Windows handle-lock errors.
      }
    });
    final repo = Directory('${root.path}${Platform.pathSeparator}notes')
      ..createSync();
    expect(RepoMeta.readReadAloudPosition(repo.path, 'a.md'), isNull);
    RepoMeta.saveReadAloudPosition(repo.path, r'a\b.md', 7);
    expect(RepoMeta.readReadAloudPosition(repo.path, 'a/b.md'), 7);
    RepoMeta.clearReadAloudPosition(repo.path, 'a/b.md');
    expect(RepoMeta.readReadAloudPosition(repo.path, 'a/b.md'), isNull);
  });

  test('AppPrefs persists and clamps the read-aloud rate', () async {
    final prefs = await AppPrefs.load();
    expect(prefs.readAloudRate, 1.0);
    await prefs.setReadAloudRate(1.25);
    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.readAloudRate, 1.25);
    await reloaded.setReadAloudRate(99);
    expect(reloaded.readAloudRate, 2.0);
    expect(AppPrefs.kBackupPreferenceKeys, contains('readAloudRate'));
  });

  test('reader frontend exposes speech segments and highlight hooks', () {
    final script = File('assets/reader/reader.js').readAsStringSync();
    expect(script, contains('function collectSpeechSegments'));
    expect(script, contains('function splitSpeechChunks'));
    expect(script, contains('function focusSpeechSegment'));
    expect(script, contains('function clearSpeechHighlight'));
    expect(script, contains('speechSegments: collectSpeechSegments'));
    expect(script, contains('.code-copy-wrap, .mermaid-diagram'));
    final css = File('assets/reader/reader.css').readAsStringSync();
    expect(css, contains('.tts-active'));
  });

  testWidgets('ReadAloudBar shows progress and invokes playback callbacks', (
    tester,
  ) async {
    var toggled = 0;
    var stopped = 0;
    var restarted = 0;
    double? selectedRate;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ReadAloudBar(
            state: ReadAloudState.playing,
            index: 1,
            total: 5,
            rate: 1.0,
            title: 'Chapter One',
            onTogglePlay: () => toggled++,
            onStop: () => stopped++,
            onRestart: () => restarted++,
            onRateChanged: (value) => selectedRate = value,
          ),
        ),
      ),
    );

    expect(find.text('Chapter One'), findsOneWidget);
    expect(find.text('2 / 5'), findsOneWidget);
    expect(find.byTooltip('Pause reading'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('read-aloud-toggle')));
    await tester.tap(find.byKey(const ValueKey('read-aloud-stop')));
    await tester.tap(find.byKey(const ValueKey('read-aloud-restart')));
    expect(toggled, 1);
    expect(stopped, 1);
    expect(restarted, 1);

    await tester.tap(find.byKey(const ValueKey('read-aloud-speed')));
    await tester.pumpAndSettle();
    expect(find.text('1.5×'), findsOneWidget);
    await tester.tap(find.text('1.5×'));
    await tester.pumpAndSettle();
    expect(selectedRate, 1.5);
  });
}
