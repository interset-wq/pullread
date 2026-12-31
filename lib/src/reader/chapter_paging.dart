/// Pure chapter navigation helpers for the reading footer.
///
/// A "chapter" here is a level-2 (`##`) heading in a single Markdown article.
/// Keeping the mapping in pure functions makes footer behaviour testable
/// without a WebView.
library;

/// Returns indexes into the full heading list for level-2 headings.
List<int> chapterHeadingIndexes(List<int> headingLevels) {
  return [
    for (var i = 0; i < headingLevels.length; i++)
      if (headingLevels[i] == 2) i,
  ];
}

/// Returns the chapter position for a scroll heading index.
///
/// `-1` means the reader is before the first level-2 heading (for example on
/// the document title or intro), and any heading after the last chapter stays
/// on that last chapter.
int currentChapterPosition(List<int> chapterIndexes, int headingIndex) {
  if (chapterIndexes.isEmpty) return -1;
  if (headingIndex < chapterIndexes.first) return -1;
  var position = 0;
  for (var i = 0; i < chapterIndexes.length; i++) {
    if (chapterIndexes[i] <= headingIndex) {
      position = i;
    } else {
      break;
    }
  }
  return position;
}

/// Position of the previous chapter, or null at the start / preamble.
int? previousChapterPosition(int currentPosition) {
  if (currentPosition <= 0) return null;
  return currentPosition - 1;
}

/// Position of the next chapter, or null at the last chapter.
///
/// From the preamble (`-1`) the next chapter is the first `##` section.
int? nextChapterPosition(int chapterCount, int currentPosition) {
  if (chapterCount <= 0) return null;
  if (currentPosition < 0) return 0;
  if (currentPosition >= chapterCount - 1) return null;
  return currentPosition + 1;
}
