part of 'web_reader_page.dart';

extension _WebReaderPageBridge on _WebReaderPageState {
  ReaderBridge _attachReaderBridge(WebViewController web) {
    _releaseReaderBridge();
    final bridge = ReaderBridge(
      evaluate: (script) => web.runJavaScript(script),
    );
    _readerBridge = bridge;
    bridge.events.listen(_onBridgeEvent);
    return bridge;
  }

  void _releaseReaderBridge() {
    final old = _readerBridge;
    _readerBridge = null;
    if (old != null) unawaited(old.dispose());
  }

  void _closeOldServer() {
    _releaseReaderBridge();
    final old = _server;
    if (old != null) unawaited(old.close());
  }

  /// 从正文搜索进入时，等首屏渲染完成后再定位，避免恢复滚动把它冲掉。
  void _applyInitialFindQuery() {
    final query = widget.initialFindQuery?.trim();
    if (query == null || query.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findController.text = query;
      _chrome.show();
      _updateUi(() => _findOpen = true);
      unawaited(_evaluate(_findCall(query)));
    });
  }

  void _onBridgeEvent(ReaderPageEvent event) {
    if (!mounted) return;
    final data = event.data;
    switch (event.type) {
      case 'ready':
        _readyTimer?.cancel();
        unawaited(_sendSelectionMenuMode());
        unawaited(_sendAiEnabled());
        unawaited(_sendChromeInsets());
        final toc = _parseToc(data['toc']);
        if (_bookMode && data['mode'] == 'book') {
          _handleBookReady(data, toc);
          break;
        }
        final title = data['title'];
        _updateUi(() {
          _loading = false;
          _error = null;
          _toc = toc;
          if (title is String && title.trim().isNotEmpty) {
            _title = title.trim();
          }
        });
        _sendAppearance();
        _applyInitialFindQuery();
        _showRestoredHint(_fraction);
        _applyReadyAnnotations();
      case 'pageMarkdown':
        if (!_bookMode) break;
        final path = data['path'];
        final markdown = data['markdown'];
        if (markdown is! String) break;
        if (path is String && path.isNotEmpty && path != _activePath) break;
        _rawMarkdown = markdown;
      case 'toc':
        // 当前版本 ready 已带目录；保留增量消息兼容后续扩展。
        break;
      case 'scroll':
        final fraction = (data['fraction'] as num?)?.toDouble();
        if (fraction == null) break;
        if (_bookMode) {
          final path = data['path'];
          if (path is String && path.isNotEmpty && path != _activePath) break;
        }
        final direction = data['direction'];
        final manual = data['manual'] == true;
        final atBottom = data['atBottom'] == true;
        if (manual) {
          if (direction == 'down') {
            _chrome.handleScrollDirection(1);
          } else if (direction == 'up') {
            _chrome.handleScrollDirection(-1);
          }
          if (direction == 'up') {
            if (_showFooterAtBottom) {
              _updateUi(() => _showFooterAtBottom = false);
            }
          } else if (atBottom && !_chrome.visible && !_showFooterAtBottom) {
            _updateUi(() => _showFooterAtBottom = true);
          }
        }
        _fraction = fraction.clamp(0.0, 1.0);
        final nextHeading = (data['heading'] as num?)?.toInt() ?? -1;
        final headingChanged = nextHeading != _heading;
        _heading = nextHeading;
        if (headingChanged &&
            !_bookMode &&
            (AppPrefs.instance?.readerChapterPaging ?? false)) {
          _updateUi(() {});
        }
        if (manual) {
          _manualScroll = true;
          _saveProgress();
        }
      case 'contentTap':
        _chrome.toggle();
        if (_showFooterAtBottom) {
          _updateUi(() => _showFooterAtBottom = false);
        }
      case 'link':
        final href = data['href'];
        if (href is String) unawaited(_openLink(href));
      case 'findResult':
        if (!mounted) break;
        _updateUi(() {
          _findTotal = (data['total'] as num?)?.toInt() ?? 0;
          _findIndex = (data['index'] as num?)?.toInt() ?? 0;
        });
      case 'copy':
        // WebView 内 navigator.clipboard 在部分系统 WebView 上不可用，
        // 复制按钮统一经桥交给 Flutter 写系统剪贴板。
        final text = data['text'];
        if (text is String && text.isNotEmpty) {
          unawaited(Clipboard.setData(ClipboardData(text: text)));
        }
      case 'selectionAction':
        unawaited(_onSelectionAction(data));
      case 'annotationTap':
        final id = data['id'];
        if (id is String && id.isNotEmpty) {
          unawaited(_showAnnotationDetail(id));
        }
      case 'annotationsAnchored':
        break;
      case 'bookmarkExcerpt':
        _handleBookmarkExcerpt(data);
      case 'imageTap':
        _openImageTap(data);
      case 'error':
        final text = data['message'];
        _updateUi(() {
          _loading = false;
          _error = text is String && text.trim().isNotEmpty
              ? text.trim()
              : context.s('reader.webRenderFailed');
        });
        _chrome.show();
    }
  }

  List<_WebTocEntry> _parseToc(Object? rawToc) {
    final toc = <_WebTocEntry>[];
    if (rawToc is! List) return toc;
    for (final item in rawToc) {
      if (item is! Map) continue;
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      toc.add(
        _WebTocEntry(
          level: (item['level'] as num?)?.toInt() ?? 1,
          text: (item['text'] as String?)?.trim() ?? '',
          id: id,
        ),
      );
    }
    return toc;
  }

  /// Pages 模式章节切换后的状态同步：当前章节、收藏、书级进度与章节内
  /// 保存位置的恢复。正文渲染本身完全在 WebView 内完成。
  void _handleBookReady(Map<dynamic, dynamic> data, List<_WebTocEntry> toc) {
    final site = widget.book!;
    // 离开上一章前把节流窗口里的最后一点进度落盘。
    if (_manualScroll && _activePath.isNotEmpty) {
      _saveProgress(force: true);
    }
    final rawPath = data['path'];
    final requested = rawPath is String && rawPath.isNotEmpty
        ? rawPath
        : _activePath;
    final rawRoute = data['route'];
    final page =
        site.pageForPath(requested) ??
        (rawRoute is String && rawRoute.isNotEmpty
            ? site.pageForRoute(rawRoute)
            : null);
    if (page == null) {
      // Unknown route placeholder: the WebView keeps the previous chapter in
      // the app bar; just clear the loading state.
      _updateUi(() {
        _loading = false;
        _error = null;
      });
      return;
    }
    final changed = page.path != _activePath;
    final rawChapterTitle = data['chapterTitle'];
    final chapterTitle =
        rawChapterTitle is String && rawChapterTitle.trim().isNotEmpty
        ? rawChapterTitle.trim()
        : page.title;
    final rawTitle = data['title'];
    final title = rawTitle is String && rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : chapterTitle;
    final rawIndex = data['index'];
    final index = rawIndex is num ? rawIndex.toInt() : site.pages.indexOf(page);
    final missing = data['missing'] == true;
    final pendingJump = _pendingBookJump;
    final applicableJump = pendingJump != null && pendingJump.path == page.path
        ? pendingJump
        : null;
    if (applicableJump != null) _pendingBookJump = null;
    if (changed && _bookInitialReady && _activePath.isNotEmpty) {
      if (_suppressHistoryPush) {
        _suppressHistoryPush = false;
      } else {
        _chapterHistory.recordDeparture(_activePath);
      }
    }
    if (changed && _readAloudSession != null) {
      unawaited(_stopReadAloud());
    }
    _updateUi(() {
      _loading = false;
      _error = null;
      _chapterMissing = missing;
      _toc = toc;
      _activePath = page.path;
      _currentIndex = index;
      _chapterTitle = chapterTitle;
      _title = title;
      _starred = RepoMeta.isStarred(widget.repoRoot, page.path);
      _queued = RepoMeta.isInReadingQueue(widget.repoRoot, page.path);
      if (changed) {
        _rawMarkdown = null;
        _manualScroll = false;
        _fraction = 0;
        _heading = -1;
        _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
      }
    });
    if (changed) _chrome.reset();
    try {
      // Keep the restored chapter fraction when reopening the initial page so
      // the shelf does not regress to the start of the chapter.
      final overall = site.overallProgress(
        index,
        chapterFraction: changed ? 0 : _fraction,
      );
      RepoMeta.saveBookProgress(
        widget.repoRoot,
        site.rootPath,
        page.path,
        fraction: overall,
      );
    } on Object {
      // 仓库被删除/切走时静默失败，不打断阅读。
    }
    if (applicableJump?.annotationId != null) {
      _pendingInitialAnnotationId = applicableJump!.annotationId;
    }
    _sendAppearance();
    _applyReadyAnnotations();
    unawaited(_evaluate('window.reader && window.reader.requestMarkdown()'));
    if (_readAloudNextChapter) {
      _readAloudNextChapter = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            _startReadAloud(fromStart: true, fromBookContinuation: true),
          );
        }
      });
      return;
    }
    final query = _findController.text.trim();
    final searching = _findOpen && query.isNotEmpty;
    if (searching) {
      unawaited(_evaluate(_findCall(query)));
    }
    if (!_bookInitialReady) {
      // 首章 URL 已携带初始位置，由前端自己恢复。
      _bookInitialReady = true;
      _applyInitialFindQuery();
      return;
    }
    if (applicableJump != null) {
      final fraction = applicableJump.fraction;
      final heading = applicableJump.heading;
      if (applicableJump.annotationId == null && fraction != null) {
        _fraction = fraction.clamp(0.0, 1.0);
        try {
          RepoMeta.saveBookProgress(
            widget.repoRoot,
            site.rootPath,
            page.path,
            fraction: site.overallProgress(
              index < 0 ? 0 : index,
              chapterFraction: _fraction,
            ),
          );
        } on Object {
          // Silent: metadata failures must not break reading.
        }
        if (fraction > 0.001 || (heading ?? -1) >= 0) {
          unawaited(
            _evaluate(
              'window.reader && window.reader.restoreProgress('
              '${fraction.toStringAsFixed(4)}, ${heading ?? -1})',
            ),
          );
        }
      }
      return;
    }
    // 显式锚点、查找或全书搜索落点已确定，不再按章节旧进度跳回去。
    final rawAnchor = data['anchor'];
    final rawSearch = data['search'];
    final jumpSearch = rawSearch is String && rawSearch.trim().isNotEmpty;
    if ((rawAnchor is String && rawAnchor.isNotEmpty) ||
        searching ||
        jumpSearch) {
      return;
    }
    final (fraction, heading) = RepoMeta.readProgressInfo(
      widget.repoRoot,
      page.path,
    );
    if (fraction > 0.001 || (heading ?? -1) >= 0) {
      _fraction = fraction;
      try {
        RepoMeta.saveBookProgress(
          widget.repoRoot,
          site.rootPath,
          page.path,
          fraction: site.overallProgress(
            index < 0 ? 0 : index,
            chapterFraction: fraction,
          ),
        );
      } on Object {
        // Silent: metadata failures must not break reading.
      }
      unawaited(
        _evaluate(
          'window.reader && window.reader.restoreProgress('
          '${fraction.toStringAsFixed(4)}, ${heading ?? -1})',
        ),
      );
    }
  }

  void _sendAppearance() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scale = _systemTextScale(context);
    _lastDark = dark;
    _lastTextScale = scale;
    final prefs = AppPrefs.instance;
    final size = _effectiveFontSize().round();
    final typography = _resolvedTypography();
    unawaited(_evaluate('window.reader && window.reader.setTheme($dark)'));
    unawaited(_evaluate('window.reader && window.reader.setFontSize($size)'));
    unawaited(
      _evaluate(
        'window.reader && window.reader.setLineHeight('
        '${(prefs?.lineHeight ?? 1.75).toStringAsFixed(2)})',
      ),
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.setPageMargin('
        '${(prefs?.pageMargin ?? 16).round()})',
      ),
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.setWideTable('
        '${prefs?.wideTable ?? true})',
      ),
    );
    unawaited(
      _evaluate(
        'window.reader && window.reader.setTypography('
        '${jsonEncode(typography.toJson())})',
      ),
    );
  }

  Future<void> _evaluate(String script) async {
    final web = _web;
    if (web == null) return;
    try {
      await web.runJavaScript(script);
    } on Object {
      // 页面尚未 ready 或已经销毁：下一次消息会补上。
    }
  }

  /// 记录 WebView 内需要避让的顶/底栏高度，并在帧后通知页面更新 CSS
  /// inset。WebView 平台视图尺寸保持不变，因此不会触发系统滚动校正。
  void _syncWebChromeInsets(double top, double bottom) {
    final t = top < 0 ? 0.0 : top;
    final b = bottom < 0 ? 0.0 : bottom;
    if ((t - _webChromeTopInset).abs() < 0.5 &&
        (b - _webChromeBottomInset).abs() < 0.5) {
      return;
    }
    _webChromeTopInset = t;
    _webChromeBottomInset = b;
    if (_chromeInsetsScheduled) return;
    _chromeInsetsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chromeInsetsScheduled = false;
      if (mounted) unawaited(_sendChromeInsets());
    });
  }

  Future<void> _sendChromeInsets() async {
    await _evaluate(
      'window.reader && window.reader.setChromeInsets('
      '${_webChromeTopInset.toStringAsFixed(2)}, '
      '${_webChromeBottomInset.toStringAsFixed(2)})',
    );
  }

  void _saveProgress({bool force = false}) {
    if (!_manualScroll) return;
    final path = _bookMode ? _activePath : widget.note.relativePath;
    if (path.isEmpty) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSave).inMilliseconds < 1200) return;
    _lastSave = now;
    try {
      RepoMeta.saveProgressInfo(
        widget.repoRoot,
        path,
        _fraction,
        _heading >= 0 ? _heading : null,
      );
      if (_bookMode) {
        final site = widget.book!;
        final overall = site.overallProgress(
          _currentIndex < 0 ? 0 : _currentIndex,
          chapterFraction: _fraction,
        );
        RepoMeta.saveBookProgress(
          widget.repoRoot,
          site.rootPath,
          path,
          fraction: overall,
        );
      }
    } on Object {
      // 仓库被删除/切走时静默失败，不打断阅读。
    }
  }
}
