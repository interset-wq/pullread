import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Regression: markdown-it-task-lists 2.1.0 with `labelAfter: true` duplicates
/// multi-line checklist items and dumps raw Markdown into the label; the old
/// `li { display: flex }` rule also turned inline content into table-like
/// columns.
void main() {
  test('task lists keep parsed inline content without labelAfter', () {
    final script = File('assets/reader/reader.js').readAsStringSync();
    final match = RegExp(r'md\.use\(window\.markdownitTaskLists[^;]*\);')
        .firstMatch(script);
    expect(match, isNotNull);
    final call = match!.group(0)!;
    expect(call, contains('enabled: false'));
    expect(call, isNot(contains('labelAfter')));
    expect(call, isNot(contains('label: true')));
  });

  test('task list CSS keeps inline flow and hangs the checkbox', () {
    final css = File('assets/reader/reader.css').readAsStringSync();
    final start = css.indexOf('/* 任务列表（markdown-it-task-lists 产物）');
    expect(start, greaterThanOrEqualTo(0));
    final section = css.substring(start, css.indexOf('/* 脚注 */', start));
    expect(section, isNot(contains('display: flex')));
    expect(section, contains('position: absolute'));
    expect(
      RegExp(r'li\.task-list-item\s*>\s*input\[type="checkbox"\]')
          .hasMatch(section),
      isTrue,
    );
  });
}
