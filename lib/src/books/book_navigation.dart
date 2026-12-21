/// Back-navigation history for book reading (Pages mode).
///
/// It records just chapter paths; a bounded stack prevents memory growth in
/// very long reading sessions while preserving the most recent context.
class BookChapterHistory {
  BookChapterHistory({this.maxDepth = 50}) : assert(maxDepth > 0);

  final int maxDepth;
  final List<String> _entries = [];

  List<String> get entries => List<String>.unmodifiable(_entries);

  bool get canGoBack => _entries.isNotEmpty;

  String? get previous => _entries.isEmpty ? null : _entries.last;

  /// Records leaving [currentPath] before navigating to another chapter.
  /// Consecutive duplicates are ignored.
  void recordDeparture(String currentPath) {
    final path = currentPath.trim();
    if (path.isEmpty) return;
    if (_entries.isNotEmpty && _entries.last == path) return;
    _entries.add(path);
    while (_entries.length > maxDepth) {
      _entries.removeAt(0);
    }
  }

  /// Pops and returns the previous chapter path, if any.
  String? goBack() {
    if (_entries.isEmpty) return null;
    return _entries.removeLast();
  }

  void clear() => _entries.clear();
}

enum BookBackAction { previous, home, exit }

class BookBackDecision {
  const BookBackDecision(this.action, [this.path]);

  final BookBackAction action;
  final String? path;
}

/// Decides what Android/system back should do in book mode.
///
/// History wins so back retraces the chapters the reader actually visited;
/// otherwise a non-home chapter returns to the book home context before a
/// second back exits the reader.
BookBackDecision resolveBookBack({
  required String currentPath,
  required String? homePath,
  required BookChapterHistory history,
}) {
  if (history.canGoBack) {
    return BookBackDecision(BookBackAction.previous, history.goBack());
  }
  final home = (homePath ?? '').trim();
  if (home.isNotEmpty && home != currentPath) {
    return BookBackDecision(BookBackAction.home, home);
  }
  return const BookBackDecision(BookBackAction.exit);
}
