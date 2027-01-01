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
    final width = MediaQuery.sizeOf(context).width;
    final selected = width >= 720
        ? await _showTocSidePanel()
        : await _showTocBottomSheet();
    if (selected != null) {
      await _evaluate(
        'window.reader && window.reader.scrollToId(${jsonEncode(selected)})',
      );
    }
  }

  Future<String?> _showTocBottomSheet() {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final strings = sheetContext.strings;
        final height = MediaQuery.sizeOf(sheetContext).height * 0.72;
        final controller = ScrollController(
          initialScrollOffset: _tocInitialOffset(height - 72),
        );
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) => SafeArea(
            child: SizedBox(
              height: height,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings(
                              'reader.tocTitle',
                              args: {'count': _toc.length},
                            ),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: strings(
                            'settings.reading.tocNumbering.title',
                          ),
                          onPressed: () => setSheetState(() {
                            _showTocNumbering = !_showTocNumbering;
                          }),
                          icon: Icon(
                            _showTocNumbering
                                ? Icons.format_list_numbered
                                : Icons.format_list_bulleted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _buildTocList(strings, controller: controller),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<String?> _showTocSidePanel() {
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final theme = Theme.of(dialogContext);
        final strings = dialogContext.strings;
        final controller = ScrollController(
          initialScrollOffset: _tocInitialOffset(
            MediaQuery.sizeOf(dialogContext).height - 120,
          ),
        );
        return StatefulBuilder(
          builder: (dialogContext, setSheetState) => Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: theme.colorScheme.surface,
              child: SafeArea(
                child: SizedBox(
                  width: 360,
                  height: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 4, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                strings(
                                  'reader.tocTitle',
                                  args: {'count': _toc.length},
                                ),
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: strings(
                                'settings.reading.tocNumbering.title',
                              ),
                              onPressed: () => setSheetState(() {
                                _showTocNumbering = !_showTocNumbering;
                              }),
                              icon: Icon(
                                _showTocNumbering
                                    ? Icons.format_list_numbered
                                    : Icons.format_list_bulleted,
                              ),
                            ),
                            IconButton(
                              tooltip: MaterialLocalizations.of(dialogContext)
                                  .closeButtonTooltip,
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: _buildTocList(strings, controller: controller),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  double _tocInitialOffset(double viewportHeight) {
    if (_heading <= 0 || _toc.isEmpty) return 0;
    final index = _heading.clamp(0, _toc.length - 1);
    const itemExtent = 44.0;
    final target = index * itemExtent - (viewportHeight / 2) + (itemExtent / 2);
    final maxOffset = _toc.length * itemExtent - viewportHeight;
    final max = maxOffset < 0 ? 0.0 : maxOffset;
    return target.clamp(0.0, max);
  }

  Widget _buildTocList(AppStrings strings, {ScrollController? controller}) {
    return ListView.builder(
      controller: controller,
      itemCount: _toc.length,
      itemBuilder: (context, index) {
        final item = _toc[index];
        final indent = (item.level - 1).clamp(0, 5) * 14.0;
        final selected = index == _heading;
        final label = item.text.isEmpty
            ? strings('reader.untitledHeading')
            : item.text;
        final display = _showTocNumbering ? '${index + 1}. $label' : label;
        return ListTile(
          dense: true,
          selected: selected,
          selectedTileColor: Theme.of(context).colorScheme.secondaryContainer
              .withAlpha(90),
          contentPadding: EdgeInsets.only(left: 20 + indent, right: 16),
          title: Text(
            display,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: item.level <= 2 || selected
                  ? FontWeight.w600
                  : FontWeight.w400,
              fontSize: item.level <= 2 ? null : 13.5,
            ),
          ),
          onTap: () => Navigator.pop(context, item.id),
        );
      },
    );
  }

  Future<void> _exportPdf() async {
    final strings = context.s;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final server = _server;
    if (server == null) {
      messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.empty'))));
      return;
    }
    final controller = PdfExportTaskController.instance;
    if (controller.isExporting) {
      messenger?.showSnackBar(SnackBar(content: Text(strings('pdf.busy'))));
      return;
    }
    final title = _bookMode
        ? (_site?.title ?? _title)
        : (_title.isEmpty ? widget.note.fileName : _title);
    final lease = server.retain();
    await launchBackgroundPdfExport(
      context: context,
      url: server.printUri(book: _bookMode).toString(),
      title: title,
      shareSubject: strings('pdf.shareSubject', args: {'title': title}),
      shareText: _bookMode
          ? strings('pdf.bookShareText', args: {'count': _site?.pageCount ?? 0})
          : strings('pdf.noteShareText'),
      cleanup: lease.release,
    );
  }

  Future<void> _shareCurrentFile() async {
    final strings = context.strings;
    try {
      final path = _absolutePath;
      await FileShare.shareFile(path: path, fileName: p.basename(path));
    } on Object catch (e) {
      AppLog.instance.warn(
        'share',
        'sharing reader file failed',
        details: '$e',
      );
      if (!mounted) return;
      _hint(fileShareErrorMessage(e, strings));
    }
  }

  void _onMenu(String value) {
    switch (value) {
      case 'bookSearch':
        unawaited(_evaluate('window.reader && window.reader.openSearch()'));
      case 'pageToc':
        unawaited(_showToc());
      case 'summarize':
        unawaited(_runAiSummarize());
      case 'readAloud':
        unawaited(_toggleReadAloud());
      case 'appearance':
        unawaited(_showAppearanceSheet());
      case 'chapterPaging':
        _toggleChapterPaging();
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
      case 'bookmark':
        _addBookmark();
      case 'bookmarks':
        unawaited(_showBookmarksSheet());
      case 'annotations':
        unawaited(_showNoteAnnotationsSheet());
      case 'copy':
        unawaited(_copyWithChoice());
      case 'share':
        unawaited(_shareCurrentFile());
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
        tile('bookSearch', Icons.manage_search, strings('reader.bookSearch')),
        tile(
          'pageToc',
          Icons.toc,
          strings('reader.pageToc'),
          detail: '${_toc.length}',
        ),
      ],
      if (_aiEnabled)
        tile('summarize', Icons.auto_awesome_outlined, strings('ai.summarize')),
      tile(
        'readAloud',
        Icons.record_voice_over_outlined,
        strings('reader.readAloud'),
      ),
      tile(
        'appearance',
        Icons.brightness_6_outlined,
        strings('reader.appearance'),
        detail: '${AppPrefs.instance?.readingFontSize.round() ?? 16} dp',
      ),
      if (!_bookMode)
        tile(
          'chapterPaging',
          _chapterPagingEnabled
              ? Icons.check_box
              : Icons.check_box_outline_blank,
          strings('reader.chapterPagingMenu'),
          detail: strings(
            _chapterPagingEnabled
                ? 'reader.chapterPagingOn'
                : 'reader.chapterPagingOff',
          ),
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
      tile('share', Icons.ios_share, strings('share.file')),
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
      tile('raw', Icons.code, strings('reader.rawSource')),
      if (_bookMode)
        tile(
          'precacheImages',
          Icons.download_for_offline_outlined,
          strings('reader.preCacheImages'),
        ),
      tile('reload', Icons.refresh, strings('reader.reload')),
    ];
  }
}
