import 'package:flutter_test/flutter_test.dart';

import '../tool/check_file_sizes.dart' as guard;

void main() {
  test('line counting matches editor logical lines', () {
    expect(guard.countDartLines(''), 0);
    expect(guard.countDartLines('a'), 1);
    expect(guard.countDartLines('a\n'), 1);
    expect(guard.countDartLines('a\nb\n'), 2);
    expect(guard.countDartLines('a\r\nb\r\n'), 2);
  });

  test('files at the limit pass and oversized files fail', () {
    final issues = guard.checkDartFileSizes(
      {'lib/ok.dart': 1500, 'lib/big.dart': 1501, 'lib/allowlisted.dart': 2000},
      allowlist: {'lib/allowlisted.dart': 2000},
    );
    expect(issues, hasLength(1));
    expect(issues.single, contains('lib/big.dart'));
  });

  test('allowlist is a one-way ratchet', () {
    final grew = guard.checkDartFileSizes(
      {'lib/old.dart': 2001},
      allowlist: {'lib/old.dart': 2000},
    );
    expect(grew.single, contains('grew'));

    final shrank = guard.checkDartFileSizes(
      {'lib/old.dart': 1999},
      allowlist: {'lib/old.dart': 2000},
    );
    expect(shrank.single, contains('ratchet'));

    final nowSmall = guard.checkDartFileSizes(
      {'lib/old.dart': 1500},
      allowlist: {'lib/old.dart': 2000},
    );
    expect(nowSmall.single, contains('remove its allowlist entry'));

    final missing = guard.checkDartFileSizes(
      {'lib/other.dart': 10},
      allowlist: {'lib/old.dart': 2000},
    );
    expect(missing.single, contains('not found'));
  });
}
