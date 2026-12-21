import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book_navigation.dart';

void main() {
  group('BookChapterHistory', () {
    test(
      'records departures, ignores duplicates and pops in reverse order',
      () {
        final history = BookChapterHistory();
        expect(history.canGoBack, isFalse);
        expect(history.goBack(), isNull);

        history.recordDeparture('one.md');
        history.recordDeparture('one.md');
        history.recordDeparture('');
        history.recordDeparture('two.md');
        expect(history.entries, ['one.md', 'two.md']);
        expect(history.previous, 'two.md');

        expect(history.goBack(), 'two.md');
        expect(history.goBack(), 'one.md');
        expect(history.canGoBack, isFalse);
      },
    );

    test('bounds history depth and supports clear', () {
      final history = BookChapterHistory(maxDepth: 3);
      for (var i = 0; i < 6; i++) {
        history.recordDeparture('ch$i.md');
      }
      expect(history.entries, ['ch3.md', 'ch4.md', 'ch5.md']);
      history.clear();
      expect(history.canGoBack, isFalse);
    });
  });

  group('resolveBookBack', () {
    test('returns to previous chapter when history exists', () {
      final history = BookChapterHistory()
        ..recordDeparture('intro.md')
        ..recordDeparture('ch1.md');
      final decision = resolveBookBack(
        currentPath: 'ch2.md',
        homePath: 'README.md',
        history: history,
      );
      expect(decision.action, BookBackAction.previous);
      expect(decision.path, 'ch1.md');
      expect(history.previous, 'intro.md');
    });

    test('returns home before exiting when history is empty', () {
      final history = BookChapterHistory();
      final toHome = resolveBookBack(
        currentPath: 'ch3.md',
        homePath: 'README.md',
        history: history,
      );
      expect(toHome.action, BookBackAction.home);
      expect(toHome.path, 'README.md');

      final atHome = resolveBookBack(
        currentPath: 'README.md',
        homePath: 'README.md',
        history: history,
      );
      expect(atHome.action, BookBackAction.exit);
      expect(atHome.path, isNull);
    });

    test('exits directly when there is no home path', () {
      final decision = resolveBookBack(
        currentPath: 'ch1.md',
        homePath: null,
        history: BookChapterHistory(),
      );
      expect(decision.action, BookBackAction.exit);
    });
  });
}
