part of 'web_reader_page.dart';

/// A one-off target to apply once the WebView finishes loading a chapter.
class _BookJump {
  const _BookJump({
    required this.path,
    this.fraction,
    this.heading,
    this.annotationId,
  });

  final String path;
  final double? fraction;
  final int? heading;
  final String? annotationId;
}

extension _WebReaderPageBook on _WebReaderPageState {
  BookSite? get _site => widget.book;

  double get _overallBookProgress {
    final site = _site;
    if (site == null) return 0;
    return site.overallProgress(_currentIndex, chapterFraction: _fraction);
  }

  bool get _canPopBook {
    if (!_bookMode || _allowBookPop) return true;
    final site = _site;
    if (site == null || site.pages.isEmpty) return true;
    if (_chapterHistory.canGoBack) return false;
    return _activePath == site.homeTargetPath;
  }

  Set<String> get _bookChapterPaths => {
    for (final page in _site?.pages ?? const <BookPage>[]) page.path,
  };

  Map<String, String> get _bookChapterTitles => {
    for (final page in _site?.pages ?? const <BookPage>[])
      page.path: page.title,
  };

  int get _bookBookmarkCount => RepoMeta.readBookmarks(widget.repoRoot)
      .where((bookmark) => _bookChapterPaths.contains(bookmark.relativePath))
      .length;

  int get _bookAnnotationCount => AnnotationStore.read(widget.repoRoot)
      .where(
        (annotation) => _bookChapterPaths.contains(annotation.relativePath),
      )
      .length;

  Future<void> _showAppearanceSheet() async {
    await showReaderAppearanceSheet(
      context,
      onChanged: () {
        _sendAppearance();
      },
      onOpenTypography: () => unawaited(_showReaderTypographySheet()),
    );
    if (mounted) _updateUi(() {});
  }

  Future<void> _precacheBookImages() async {
    final prefs = AppPrefs.instance;
    await showImagePrefetchDialog(
      context,
      repoRoot: widget.repoRoot,
      useDefaults: prefs?.ignoreDefaults ?? true,
      customRules: prefs?.ignoreRules ?? const [],
      onlyPaths: _bookChapterPaths,
    );
  }

  void _handleSystemBack(bool didPop) {
    if (didPop || !_bookMode || !mounted) return;
    unawaited(_handleBookBack());
  }

  Future<void> _handleBookBack() async {
    final site = _site;
    if (site == null) return;
    final decision = resolveBookBack(
      currentPath: _activePath,
      homePath: site.homeTargetPath,
      history: _chapterHistory,
    );
    switch (decision.action) {
      case BookBackAction.previous:
        _suppressHistoryPush = true;
        _loadBookPath(decision.path!);
      case BookBackAction.home:
        _suppressHistoryPush = true;
        _chapterHistory.clear();
        _loadBookPath(decision.path!);
      case BookBackAction.exit:
        _allowBookPop = true;
        _updateUi(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(Navigator.of(context).maybePop());
        });
    }
  }

  void _loadBookPath(String path) {
    final page = _site?.pageForPath(path);
    if (page == null) return;
    unawaited(
      _evaluate(
        'window.reader && window.reader.loadRoute('
        '${jsonEncode(page.route)}, "")',
      ),
    );
  }

  Future<void> _jumpToBookmark(Bookmark bookmark) async {
    final target = _site?.pageForPath(bookmark.relativePath);
    if (target == null) {
      _hint(
        context.s(
          'reader.chapterUnavailable',
          args: {'path': bookmark.relativePath},
        ),
      );
      return;
    }
    if (target.path == _activePath) {
      await _evaluate(
        'window.reader && window.reader.scrollToFraction('
        '${bookmark.fraction.toStringAsFixed(4)})',
      );
      return;
    }
    _pendingBookJump = _BookJump(
      path: target.path,
      fraction: bookmark.fraction,
      heading: bookmark.headingIndex,
    );
    _loadBookPath(target.path);
  }

  Future<void> _jumpToBookAnnotation(Annotation annotation) async {
    final target = _site?.pageForPath(annotation.relativePath);
    if (target == null) {
      _hint(
        context.s(
          'reader.chapterUnavailable',
          args: {'path': annotation.relativePath},
        ),
      );
      return;
    }
    if (target.path == _activePath) {
      await _scrollToAnnotation(annotation);
      return;
    }
    _pendingBookJump = _BookJump(
      path: target.path,
      annotationId: annotation.id,
    );
    _loadBookPath(target.path);
  }
}
