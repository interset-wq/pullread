import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/books/book_cover_style.dart';

void main() {
  test('generated cover style is deterministic and theme aware', () {
    final light = generatedBookCoverStyle('Python 入门');
    final again = generatedBookCoverStyle('  Python 入门  ');
    final dark = generatedBookCoverStyle('Python 入门', dark: true);
    final other = generatedBookCoverStyle('Machine Learning');

    expect(light.base, again.base);
    expect(light.second, again.second);
    expect(light.accent, again.accent);
    expect(light.initial, 'P');
    expect(light.base, isNot(dark.base));
    expect(light.second, isNot(dark.second));
    expect(other.base, isNot(light.base));
    expect(light.base, isNot(light.second));

    final json = light.toJson();
    for (final key in ['base', 'second', 'accent']) {
      expect(
        json[key],
        matches(RegExp(r'^#[0-9a-f]{6}$')),
        reason: 'expected CSS hex for $key',
      );
    }
    expect(json['initial'], 'P');
  });

  test('empty titles fall back to a question-mark cover', () {
    final style = generatedBookCoverStyle('   ');
    expect(style.initial, '?');
    expect(style.base, isA<Color>());
  });
}
