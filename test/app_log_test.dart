import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/diagnostics/app_log.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-log-');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('persists entries and merges logs written before init', () async {
    var tick = 0;
    DateTime clock() =>
        DateTime(2026, 1, 1, 12).add(Duration(milliseconds: tick++));

    final log = AppLog(clock: clock);
    log.info('app', 'before init');
    await log.init(directory: temp);
    log.warn('sync', 'after init');
    await log.flush();

    final reloaded = AppLog(clock: clock);
    await reloaded.init(directory: temp);
    expect(reloaded.entries.map((e) => e.message), [
      'before init',
      'after init',
    ]);
    expect(reloaded.entries.last.level, AppLogLevel.warning);
  });

  test('keeps a bounded ring buffer and survives a reload', () async {
    var tick = 0;
    DateTime clock() =>
        DateTime(2026, 1, 1).add(Duration(milliseconds: tick++));

    final log = AppLog(clock: clock);
    await log.init(directory: temp);
    for (var i = 0; i < AppLog.maxEntries + 5; i++) {
      log.info('ring', 'entry $i');
    }
    await log.flush();
    expect(log.entries, hasLength(AppLog.maxEntries));
    expect(log.entries.first.message, 'entry 5');
    expect(log.entries.last.message, 'entry 504');

    final reloaded = AppLog(clock: clock);
    await reloaded.init(directory: temp);
    expect(reloaded.entries, hasLength(AppLog.maxEntries));
    expect(reloaded.entries.first.message, 'entry 5');
    expect(reloaded.entries.last.message, 'entry 504');

    await reloaded.clear();
    final empty = AppLog(clock: clock);
    await empty.init(directory: temp);
    expect(empty.entries, isEmpty);
  });

  test('redacts credentials and token fields before storing', () async {
    final log = AppLog();
    await log.init(directory: temp);
    log.info(
      'net',
      'clone https://alice:s3cret@github.com/a/b?token=abc123&x=1 '
          'Authorization: Bearer xyz token=qq password: hunter2',
    );
    await log.flush();

    final message = log.entries.single.message;
    expect(message, isNot(contains('s3cret')));
    expect(message, isNot(contains('abc123')));
    expect(message, isNot(contains('xyz')));
    expect(message, isNot(contains('qq')));
    expect(message, isNot(contains('hunter2')));
    expect(message, contains('https://***@github.com/a/b?token=***&x=1'));
  });

  test('error entries retain exception and stack trace details', () async {
    final log = AppLog();
    log.error(
      'sync',
      '拉取失败',
      error: StateError('boom'),
      stackTrace: StackTrace.current,
    );
    final entry = log.entries.single;
    expect(entry.level, AppLogLevel.error);
    expect(entry.details, contains('Bad state: boom'));
    expect(entry.details, contains('app_log_test.dart'));
  });

  test('exports readable text and file, then clears the file', () async {
    var tick = 0;
    DateTime clock() =>
        DateTime(2026, 1, 1, 12, 34, 56).add(Duration(seconds: tick++));
    final log = AppLog(clock: clock);
    await log.init(directory: temp);
    log.info('app', 'hello');
    await log.flush();

    final text = log.exportText();
    expect(text, contains('PullRead diagnostics'));
    expect(text, contains('[INFO] [app] hello'));

    final exported = await log.exportFile(directory: temp);
    expect(exported, isNotNull);
    expect(exported!.existsSync(), isTrue);
    expect(await exported.readAsString(), contains('[INFO] [app] hello'));

    await log.clear();
    await log.flush();
    final persisted = File('${temp.path}/diagnostics.jsonl');
    expect(await persisted.readAsString(), isEmpty);
  });
}
