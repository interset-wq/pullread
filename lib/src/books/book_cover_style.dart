import 'package:flutter/painting.dart';

/// Deterministic generated cover palette shared by the Flutter cover widget
/// and the PDF print page so exported covers match the bookshelf.
class GeneratedBookCoverStyle {
  const GeneratedBookCoverStyle({
    required this.base,
    required this.second,
    required this.accent,
    required this.initial,
  });

  final Color base;
  final Color second;
  final Color accent;
  final String initial;

  Map<String, Object?> toJson() => {
    'base': colorToCssHex(base),
    'second': colorToCssHex(second),
    'accent': colorToCssHex(accent),
    'initial': initial,
  };
}

GeneratedBookCoverStyle generatedBookCoverStyle(
  String title, {
  bool dark = false,
}) {
  final cleanTitle = title.trim().isEmpty ? '?' : title.trim();
  final seed = cleanTitle.runes.fold<int>(
    0,
    (acc, rune) => (acc * 31 + rune) & 0x7fffffff,
  );
  final hue = (seed % 360).toDouble();
  final base = HSLColor.fromAHSL(
    1,
    hue,
    dark ? 0.38 : 0.46,
    dark ? 0.30 : 0.42,
  ).toColor();
  final second = HSLColor.fromAHSL(
    1,
    (hue + 38) % 360,
    dark ? 0.42 : 0.50,
    dark ? 0.20 : 0.32,
  ).toColor();
  final accent = HSLColor.fromAHSL(
    1,
    (hue + 170) % 360,
    0.45,
    dark ? 0.72 : 0.86,
  ).toColor();
  final initial = String.fromCharCode(cleanTitle.runes.first).toUpperCase();
  return GeneratedBookCoverStyle(
    base: base,
    second: second,
    accent: accent,
    initial: initial,
  );
}

String colorToCssHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
