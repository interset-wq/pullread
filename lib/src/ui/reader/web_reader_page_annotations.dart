part of 'web_reader_page.dart';

extension _WebReaderPageAnnotations on _WebReaderPageState {
  int get _noteAnnotationCount =>
      AnnotationStore.readForPath(widget.repoRoot, _activePath).length;

  Future<void> _sendAnnotations({String? scrollTo}) async {
    final path = _activePath;
    final payload = jsonEncode([
      for (final annotation in AnnotationStore.readForPath(
        widget.repoRoot,
        path,
      ))
        annotation.toJson(),
    ]);
    await _evaluate(
      'window.reader && window.reader.setAnnotations('
      '$payload, ${jsonEncode(path)})',
    );
    if (scrollTo != null && scrollTo.isNotEmpty) {
      await _evaluate(
        'window.reader && window.reader.scrollToAnnotation('
        '${jsonEncode(scrollTo)})',
      );
    }
  }

  /// 首屏 ready 后同步批注并定位到全局批注页指定的那条高亮。
  void _applyReadyAnnotations() {
    final scrollTo = _pendingInitialAnnotationId;
    _pendingInitialAnnotationId = null;
    unawaited(_sendAnnotations(scrollTo: scrollTo));
  }

  Future<void> _sendSelectionMenuMode() async {
    await _evaluate(
      'window.reader && window.reader.setSelectionMenuMode('
      '${jsonEncode(selectionMenuModeForPlatform())})',
    );
  }

  /// Native Android ActionMode item -> run against the live WebView selection.
  Future<void> _onNativeSelectionAction(String action) async {
    await _evaluate(
      'window.reader && window.reader.applySelectionAction('
      '${jsonEncode(action)})',
    );
    await _selectionMenu?.finishNativeMenu();
  }

  Future<void> _onSelectionAction(Map<dynamic, dynamic> data) async {
    final strings = context.s;
    final action = data['action'];
    final raw = data['selection'];
    if (action is! String || raw is! Map) return;
    final rawQuote = raw['quote'];
    if (rawQuote is! String || rawQuote.trim().isEmpty) return;
    final quote = rawQuote;
    switch (action) {
      case 'explain':
        await _runAiExplain(raw, quote);
      case 'highlight':
        _saveNewAnnotation(
          raw,
          quote: quote,
          note: '',
          color: AnnotationColor.yellow,
        );
        _hint(strings('reader.highlightAdded'));
      case 'annotate':
        final result = await showAnnotationEditorSheet(
          context,
          quote: quote.trim(),
        );
        if (!mounted || result == null) return;
        _saveNewAnnotation(
          raw,
          quote: quote,
          note: result.note,
          color: result.color,
        );
        _hint(strings('reader.annotationAdded'));
      case 'translate':
        final choice = await showTranslateSelectionSheet(
          context,
          quote: quote.trim(),
        );
        if (!mounted || choice == null) return;
        if (choice == TranslateAction.copy) {
          _hint(strings('reader.excerptCopied'));
          return;
        }
        final uri = Uri.https('translate.google.com', '/', {
          'sl': 'auto',
          'tl': 'zh-CN',
          'op': 'translate',
          'text': quote,
        });
        await _launchExternal(uri);
    }
  }

  void _saveNewAnnotation(
    Map<dynamic, dynamic> raw, {
    required String quote,
    required String note,
    required AnnotationColor color,
  }) {
    final now = DateTime.now();
    final heading = raw['heading'];
    final headingIndex = raw['headingIndex'];
    final fraction = raw['fraction'];
    final annotation = Annotation(
      id: Annotation.newId(now),
      relativePath: _activePath,
      quote: quote,
      prefix: raw['prefix'] is String ? raw['prefix'] as String : '',
      suffix: raw['suffix'] is String ? raw['suffix'] as String : '',
      blockPath: _annotationIntList(raw['blockPath']),
      startOffset: _annotationInt(raw['startOffset']),
      endOffset: _annotationInt(raw['endOffset']),
      endBlockPath: _annotationIntList(raw['endBlockPath']),
      endBlockOffset: _annotationInt(raw['endBlockOffset']),
      heading: heading is String && heading.trim().isNotEmpty
          ? heading.trim()
          : null,
      headingIndex: headingIndex is num && headingIndex >= 0
          ? headingIndex.toInt()
          : null,
      fraction: fraction is num
          ? fraction.clamp(0.0, 1.0).toDouble()
          : _fraction.clamp(0.0, 1.0),
      note: note,
      color: color,
      createdAt: now,
      updatedAt: now,
    );
    AnnotationStore.add(widget.repoRoot, annotation);
    unawaited(_sendAnnotations());
    if (mounted) _updateUi(() {});
  }

  Future<void> _showAnnotationDetail(String id) async {
    final strings = context.s;
    final annotation = AnnotationStore.findById(widget.repoRoot, id);
    if (annotation == null) {
      _hint(strings('reader.annotationMissing'));
      unawaited(_sendAnnotations());
      return;
    }
    final action = await showAnnotationDetailSheet(
      context,
      annotation: annotation,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case AnnotationDetailAction.copy:
        final note = annotation.note.trim();
        final text = note.isEmpty
            ? annotation.quote
            : '${annotation.quote}\n\n$note';
        await Clipboard.setData(ClipboardData(text: text));
        _hint(strings('reader.annotationCopied'));
      case AnnotationDetailAction.edit:
        final result = await showAnnotationEditorSheet(
          context,
          quote: annotation.quote,
          initialNote: annotation.note,
          initialColor: annotation.color,
          title: strings('reader.editAnnotation'),
        );
        if (!mounted || result == null) return;
        AnnotationStore.update(
          widget.repoRoot,
          annotation.copyWith(
            note: result.note,
            color: result.color,
            updatedAt: DateTime.now(),
          ),
        );
        await _sendAnnotations();
        if (mounted) _updateUi(() {});
      case AnnotationDetailAction.delete:
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(dialogContext.s('reader.deleteAnnotationTitle')),
            content: Text(dialogContext.s('reader.deleteAnnotationBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(dialogContext.s('reader.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(dialogContext.s('reader.delete')),
              ),
            ],
          ),
        );
        if (!mounted || ok != true) return;
        AnnotationStore.remove(widget.repoRoot, annotation.id);
        await _sendAnnotations();
        if (mounted) _updateUi(() {});
        _hint(strings('reader.annotationDeleted'));
    }
  }

  Future<void> _showNoteAnnotationsSheet() async {
    if (_bookMode) {
      await showBookAnnotationsSheet(
        context,
        repoRoot: widget.repoRoot,
        chapterPaths: _bookChapterPaths,
        chapterTitles: _bookChapterTitles,
        onGo: (annotation) => unawaited(_jumpToBookAnnotation(annotation)),
        onChanged: () {
          unawaited(_sendAnnotations());
          if (mounted) _updateUi(() {});
        },
      );
      return;
    }
    final path = _activePath;
    await showNoteAnnotationsSheet(
      context,
      repoRoot: widget.repoRoot,
      noteRelativePath: path,
      onGo: (annotation) => unawaited(_scrollToAnnotation(annotation)),
      onChanged: () {
        unawaited(_sendAnnotations());
        if (mounted) _updateUi(() {});
      },
    );
  }

  Future<void> _scrollToAnnotation(Annotation annotation) async {
    await _sendAnnotations();
    await _evaluate(
      'window.reader && (window.reader.scrollToAnnotation('
      '${jsonEncode(annotation.id)}) || window.reader.scrollToFraction('
      '${annotation.fraction.toStringAsFixed(4)}))',
    );
  }

  void _handleBookmarkExcerpt(Map<dynamic, dynamic> data) {
    final requestId = data['requestId'];
    final excerpt = data['excerpt'];
    if (requestId is! String || excerpt is! String) return;
    final micros = int.tryParse(requestId);
    if (micros == null || excerpt.trim().isEmpty) return;
    Bookmark? target;
    for (final bookmark in RepoMeta.readBookmarks(widget.repoRoot)) {
      if (bookmark.createdAt.microsecondsSinceEpoch == micros) {
        target = bookmark;
        break;
      }
    }
    if (target == null) return;
    final updated = RepoMeta.updateBookmarkExcerpt(
      widget.repoRoot,
      target.relativePath,
      target.createdAt,
      excerpt,
    );
    if (updated && mounted) _updateUi(() {});
  }

  static List<int> _annotationIntList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is num && item >= 0) item.toInt(),
    ];
  }

  static int _annotationInt(Object? raw) =>
      raw is num && raw >= 0 ? raw.toInt() : 0;
}
