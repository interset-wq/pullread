import 'dart:io';

import 'package:flutter/material.dart';

import '../repo_image.dart';

/// Book cover with a consistent 2:3 presentation.
///
/// Uses the shipped cover image when the repository provides one, otherwise
/// renders a deterministic generative cover derived from the title (gradient
/// palette + title typography) that respects the active light/dark theme.
class BookCover extends StatelessWidget {
  const BookCover({
    required this.title,
    required this.repoRoot,
    this.coverPath,
    this.author = '',
    this.width,
    this.height,
    this.borderRadius = 12,
    this.showShadow = true,
    super.key,
  });

  final String title;
  final String repoRoot;
  final String? coverPath;
  final String author;
  final double? width;
  final double? height;
  final double borderRadius;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(borderRadius);
    final Widget content;
    final File? coverFile = coverPath == null || coverPath!.trim().isEmpty
        ? null
        : resolveRepoFile(coverPath!, repoRoot);
    if (coverFile != null && coverFile.existsSync()) {
      content = buildRepoImage(
        coverPath!,
        baseDir: repoRoot,
        fit: BoxFit.cover,
        maxWidth: 480,
      );
    } else {
      content = ExcludeSemantics(
        child: _GenerativeCover(
          title: title,
          author: author,
          dark: theme.brightness == Brightness.dark,
        ),
      );
    }
    final cover = ClipRRect(
      borderRadius: radius,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withAlpha(120),
            width: 0.6,
          ),
        ),
        child: SizedBox.expand(child: content),
      ),
    );
    final decorated = showShadow
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(
                    theme.brightness == Brightness.dark ? 90 : 34,
                  ),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: cover,
          )
        : cover;
    if (width == null && height == null) return decorated;
    return SizedBox(width: width, height: height, child: decorated);
  }
}

class _GenerativeCover extends StatelessWidget {
  const _GenerativeCover({
    required this.title,
    required this.author,
    required this.dark,
  });

  final String title;
  final String author;
  final bool dark;

  @override
  Widget build(BuildContext context) {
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 120.0;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : width * 1.5;
        final padding = (width * 0.11).clamp(7.0, 16.0).toDouble();
        final titleSize = (width * 0.135).clamp(8.5, 22.0).toDouble();
        final titleLineHeight = titleSize * 1.2;
        final showAuthor =
            author.trim().isNotEmpty && height >= 86 && width >= 60;
        final authorSize = (width * 0.075).clamp(8.0, 11.5).toDouble();
        final accentSpace = 2.5 + 4;
        final authorSpace = showAuthor ? authorSize + 5 : 0.0;
        final titleSpace = height - padding * 2 - accentSpace - authorSpace;
        final maxLines = (titleSpace / titleLineHeight).floor().clamp(1, 4);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [base, second],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: -width * 0.14,
                top: -width * 0.14,
                child: Container(
                  width: width * 0.62,
                  height: width * 0.62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withAlpha(18),
                  ),
                ),
              ),
              Positioned(
                right: width * 0.08,
                bottom: width * 0.02,
                child: Text(
                  initial,
                  style: TextStyle(
                    fontSize: width * 0.58,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: Colors.white.withAlpha(28),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: width * 0.22,
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          cleanTitle,
                          maxLines: maxLines,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: titleSize,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            shadows: const [
                              Shadow(
                                color: Color(0x55000000),
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (showAuthor) ...[
                      const SizedBox(height: 5),
                      Text(
                        author.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withAlpha(200),
                          fontSize: authorSize,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
