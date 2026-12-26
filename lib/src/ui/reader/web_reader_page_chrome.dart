part of 'web_reader_page.dart';

extension _WebReaderPageChrome on _WebReaderPageState {
  Future<void> _showReaderTypographySheet() async {
    await showReaderTypographySheet(
      context,
      repoRoot: widget.repoRoot,
      bookKey: _bookTypographyKey,
      onChanged: _sendAppearance,
    );
    if (mounted) _updateUi(() {});
  }

  void _toggleFind() {
    if (_findOpen) {
      _closeFind();
      return;
    }
    _chrome.show();
    _updateUi(() => _findOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  void _closeFind() {
    _findDebounce?.cancel();
    _findController.clear();
    unawaited(_evaluate('window.reader && window.reader.clearFind()'));
    _updateUi(() {
      _findOpen = false;
      _findTotal = 0;
      _findIndex = 0;
    });
  }

  String _findCall(String query) =>
      'window.reader && window.reader.find(${jsonEncode(query)}, '
      '{wholeWord: $_findWholeWord})';

  void _onFindChanged(String value) {
    _findDebounce?.cancel();
    _findDebounce = Timer(const Duration(milliseconds: 220), () {
      final query = value.trim();
      if (query.isEmpty) {
        unawaited(_evaluate('window.reader && window.reader.clearFind()'));
        if (mounted) {
          _updateUi(() {
            _findTotal = 0;
            _findIndex = 0;
          });
        }
        return;
      }
      unawaited(_evaluate(_findCall(query)));
    });
  }

  void _toggleFindWholeWord() {
    _updateUi(() => _findWholeWord = !_findWholeWord);
    final query = _findController.text.trim();
    if (query.isNotEmpty) {
      _findDebounce?.cancel();
      unawaited(_evaluate(_findCall(query)));
    }
  }

  void _toggleFindWrap() {
    _updateUi(() => _findWrap = !_findWrap);
  }

  void _findNext(int direction) {
    unawaited(
      _evaluate(
        'window.reader && window.reader.findNext($direction, $_findWrap)',
      ),
    );
  }

  Future<void> _showToc() async {
    final strings = context.s;
    if (_toc.isEmpty) {
      _hint(strings('reader.noHeadings'));
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final sheetStrings = sheetContext.s;
        final height = MediaQuery.sizeOf(sheetContext).height * 0.72;
        return SafeArea(
          child: SizedBox(
            height: height,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    sheetStrings(
                      'reader.tocTitle',
                      args: {'count': _toc.length},
                    ),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _toc.length,
                    itemBuilder: (context, index) {
                      final item = _toc[index];
                      final indent = (item.level - 1).clamp(0, 5) * 14.0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.only(
                          left: 20 + indent,
                          right: 16,
                        ),
                        title: Text(
                          item.text.isEmpty
                              ? sheetStrings('reader.untitledHeading')
                              : item.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: item.level <= 2
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: item.level <= 2 ? null : 13.5,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, item.id),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(selected)})',
      );
    }
  }

  Future<void> _exportPdf() async {
    final strings = context.s;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final server = _server;
    if (server == null) {
      messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.empty'))));
      return;
    }
    final title = _bookMode
        ? (_site?.title ?? _title)
        : (_title.isEmpty ? widget.note.fileName : _title);
    try {
      final file = await runPdfExportTask<File>(
        context,
        label: strings('pdf.exporting'),
        task: () => PdfExporter.exportUrl(
          url: server.printUri(book: _bookMode).toString(),
          title: title,
        ),
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject: strings('pdf.shareSubject', args: {'title': title}),
          text: _bookMode
              ? strings(
                  'pdf.bookShareText',
                  args: {'count': _site?.pageCount ?? 0},
                )
              : strings('pdf.noteShareText'),
        ),
      );
    } on Object catch (e, st) {
      AppLog.instance.error(
        'reader',
        'pdf export failed',
        error: e,
        stackTrace: st,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(strings('pdf.failed', args: {'error': e}))),
      );
    }
  }

  void _onMenu(String value) {
    switch (value) {
      case 'bookToc':
        unawaited(_evaluate('window.reader && window.reader.toggleSidebar()'));
      case 'bookSearch':
        unawaited(_evaluate('window.reader && window.reader.openSearch()'));
      case 'pageToc':
        unawaited(_showToc());
      case 'readAloud':
        unawaited(_toggleReadAloud());
      case 'appearance':
        unawaited(_showAppearanceSheet());
      case 'precacheImages':
        unawaited(_precacheBookImages());
      case 'find':
        _toggleFind();
      case 'star':
        _toggleStar();
      case 'queue':
        _toggleQueue();
      case 'collections':
        unawaited(_showCollectionPicker());
      case 'raw':
        _openRawSource();
      case 'font':
        unawaited(_showFontSheet());
      case 'typography':
        unawaited(_showReaderTypographySheet());
      case 'bookmark':
        _addBookmark();
      case 'bookmarks':
        unawaited(_showBookmarksSheet());
      case 'annotations':
        unawaited(_showNoteAnnotationsSheet());
      case 'copy':
        unawaited(_copyWithChoice());
      case 'pdf':
        unawaited(_exportPdf());
      case 'edit':
        unawaited(_openEditor());
      case 'reload':
        _reload();
      case 'top':
        _scrollToTop();
      case 'dir':
        _openRepoDir();
      case 'close':
        Navigator.pop(context);
    }
  }

  List<PopupMenuEntry<String>> _menuItems(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final detailStyle = TextStyle(
      fontSize: 12.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    PopupMenuItem<String> header(String text) => PopupMenuItem<String>(
      enabled: false,
      height: 32,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.5,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    PopupMenuItem<String> tile(
      String value,
      IconData icon,
      String label, {
      String? detail,
    }) => PopupMenuItem<String>(
      value: value,
      height: 48,
      child: Row(
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          if (detail != null) Text(detail, style: detailStyle),
        ],
      ),
    );
    final bookmarkCount = _bookMode
        ? _bookBookmarkCount
        : _noteBookmarks.length;
    final annotationCount = _bookMode
        ? _bookAnnotationCount
        : _noteAnnotationCount;
    return [
      header(strings('reader.sectionReading')),
      if (_bookMode) ...[
        tile(
          'bookToc',
          Icons.library_books_outlined,
          strings('reader.bookToc'),
        ),
        tile('bookSearch', Icons.manage_search, strings('reader.bookSearch')),
      ],
      tile(
        'readAloud',
        Icons.record_voice_over_outlined,
        strings('reader.readAloud'),
      ),
      tile(
        'pageToc',
        Icons.toc,
        strings('reader.pageToc'),
        detail: '${_toc.length}',
      ),
      tile(
        'appearance',
        Icons.brightness_6_outlined,
        strings('reader.appearance'),
      ),
      tile('find', Icons.search, strings('reader.find')),
      tile(
        'star',
        _starred ? Icons.star_rounded : Icons.star_outline_rounded,
        _starred ? strings('reader.unstar') : strings('reader.star'),
      ),
      tile(
        'queue',
        _queued ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded,
        _queued
            ? strings('reader.removeFromQueue')
            : strings('reader.addToQueue'),
      ),
      tile(
        'collections',
        Icons.collections_bookmark_outlined,
        strings('reader.addToCollection'),
      ),
      tile('raw', Icons.code, strings('reader.rawSource')),
      tile(
        'font',
        Icons.format_size,
        strings('reader.fontSize'),
        detail: '${AppPrefs.instance?.readingFontSize.round() ?? 16} dp',
      ),
      tile(
        'typography',
        Icons.text_format,
        strings('reader.typography'),
        detail: strings(
          ReaderFontFamily.labelKey(_resolvedTypography().fontFamily),
        ),
      ),
      header(strings('reader.sectionNavigation')),
      tile('top', Icons.vertical_align_top, strings('reader.top')),
      tile('dir', Icons.folder_outlined, strings('reader.openFolder')),
      header(strings('reader.sectionBookmarks')),
      tile(
        'bookmark',
        Icons.bookmark_add_outlined,
        strings('reader.addBookmark'),
      ),
      tile(
        'bookmarks',
        Icons.bookmark_outline,
        strings('reader.bookmarkList'),
        detail: '$bookmarkCount',
      ),
      header(strings('reader.sectionAnnotations')),
      tile(
        'annotations',
        Icons.highlight_alt,
        _bookMode
            ? strings('reader.annotations')
            : strings('reader.noteAnnotations'),
        detail: '$annotationCount',
      ),
      header(strings('reader.sectionExport')),
      tile(
        'pdf',
        Icons.picture_as_pdf_outlined,
        strings('reader.exportPdf'),
        detail: 'PDF',
      ),
      tile(
        'copy',
        Icons.copy_outlined,
        strings('reader.copyFull'),
        detail: 'MD / Text',
      ),
      if (_isLocalMirrorMd)
        tile('edit', Icons.edit_outlined, strings('reader.edit')),
      header(strings('reader.sectionRendering')),
      if (_bookMode)
        tile(
          'precacheImages',
          Icons.download_for_offline_outlined,
          strings('reader.preCacheImages'),
        ),
      tile('reload', Icons.refresh, strings('reader.reload')),
      tile('close', Icons.arrow_back, strings('reader.back')),
    ];
  }
}
