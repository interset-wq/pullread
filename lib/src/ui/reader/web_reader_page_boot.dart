part of 'web_reader_page.dart';

extension _WebReaderPageBoot on _WebReaderPageState {
  Future<void> _boot() async {
    final generation = ++_bootGeneration;
    if (_bookMode) {
      await _bootBook(generation);
      return;
    }
    _readyTimer?.cancel();
    _closeOldServer();
    _server = null;
    _activePath = widget.note.relativePath;
    _chapterPagingOverride = RepoMeta.readChapterPagingOverride(
      widget.repoRoot,
      _activePath,
    );
    _chapterTitle = '';
    _currentIndex = -1;
    final controller = ReaderController(
      note: widget.note,
      repoRoot: widget.repoRoot,
      strings: context.strings,
    );
    try {
      final markdown = await controller.load(normalizeHtml: false);
      if (!mounted || generation != _bootGeneration) return;
      _rawMarkdown = markdown;
      final (savedFraction, savedHeading) = RepoMeta.readProgressInfo(
        widget.repoRoot,
        widget.note.relativePath,
      );
      // 书签携带的比例优先于续读进度；有比例时不再按标题槽位恢复。
      final fromBookmark = widget.initialFraction != null;
      final fraction = fromBookmark
          ? widget.initialFraction!.clamp(0.0, 1.0)
          : savedFraction;
      final heading = fromBookmark ? -1 : (savedHeading ?? -1);
      _fraction = fraction;
      _heading = heading;
      final strings = context.strings;
      final server = await LocalReaderServer.start(
        repoRoot: widget.repoRoot,
        noteRelativePath: widget.note.relativePath,
        markdown: markdown,
        title: controller.displayTitle,
        meta: controller.metadata,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted || generation != _bootGeneration) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final typography = _resolvedTypography();
      final uri = server.documentUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: _effectiveFontSize().round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        fraction: fraction,
        heading: heading,
        anchor: widget.initialAnchor,
        fontFamily: typography.fontFamily,
        textAlign: typography.align,
        paragraphSpacing: typography.paragraphSpacing,
        paragraphIndent: typography.paragraphIndent,
      );
      _title = controller.displayTitle;
      await _attachWeb(server, uri, generation);
    } on Object catch (e) {
      if (!mounted || generation != _bootGeneration) return;
      _updateUi(() {
        _loading = false;
        _error = context.s('reader.openWebFailed', args: {'message': e});
      });
    }
  }

  Future<void> _bootBook(int generation) async {
    _readyTimer?.cancel();
    _closeOldServer();
    _server = null;
    final site = widget.book!;
    final page = site.pageForPath(_activePath) ?? site.initialPage;
    _activePath = page.path;
    _currentIndex = site.pages.indexOf(page);
    _chapterTitle = page.title;
    _title = page.title;
    _bookInitialReady = false;
    _manualScroll = false;
    _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
    _rawMarkdown = null;
    final (savedFraction, savedHeading) = RepoMeta.readProgressInfo(
      widget.repoRoot,
      page.path,
    );
    _fraction = savedFraction;
    _heading = savedHeading ?? -1;
    final strings = context.strings;
    try {
      final server = await LocalReaderServer.startBook(
        repoRoot: widget.repoRoot,
        site: site,
        obsidianCompat: AppPrefs.instance?.obsidianCompat ?? false,
        ui: webReaderUiLabels(strings),
        lang: webReaderLangTag(strings),
      );
      if (!mounted || generation != _bootGeneration) {
        await server.close();
        return;
      }
      final theme = Theme.of(context);
      final typography = _resolvedTypography();
      final uri = server.bookUri(
        dark: theme.brightness == Brightness.dark,
        fontSize: _effectiveFontSize().round(),
        lineHeight: AppPrefs.instance?.lineHeight ?? 1.75,
        pageMargin: AppPrefs.instance?.pageMargin ?? 16,
        route: page.route,
        fraction: _fraction,
        heading: _heading,
        anchor: widget.initialAnchor,
        fontFamily: typography.fontFamily,
        textAlign: typography.align,
        paragraphSpacing: typography.paragraphSpacing,
        paragraphIndent: typography.paragraphIndent,
      );
      await _attachWeb(server, uri, generation);
    } on Object catch (e) {
      if (!mounted || generation != _bootGeneration) return;
      _updateUi(() {
        _loading = false;
        _error = context.s('reader.pagesOpenFailed', args: {'message': e});
      });
    }
  }

  bool _isCurrentBoot(int generation) =>
      mounted && generation == _bootGeneration;

  /// 仅当页面仍持有该服务时关闭并清空，避免 dispose/重试后的重复关闭。
  Future<void> _releaseServer(LocalReaderServer server) async {
    if (!identical(_server, server)) return;
    _server = null;
    await server.close();
  }

  Future<void> _attachWeb(
    LocalReaderServer server,
    Uri uri,
    int generation,
  ) async {
    // 提前接管服务：即使配置 WebView 期间页面销毁/重试，dispose 也能关掉。
    _server = server;
    try {
      final theme = Theme.of(context);
      final web = WebViewController();
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      await web.setBackgroundColor(_readerPageBackground(theme));
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      final bridge = _attachReaderBridge(web);
      await web.addJavaScriptChannel(
        bridge.channelName,
        onMessageReceived: (message) => bridge.handleMessage(message.message),
      );
      if (!_isCurrentBoot(generation)) {
        _releaseReaderBridge();
        await _releaseServer(server);
        return;
      }
      _originPrefix = '${server.origin}/';
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            // 不允许页面自行离开本地文档；正文里的链接统一走 JS 桥。
            if (request.isMainFrame &&
                _originPrefix.isNotEmpty &&
                !request.url.startsWith(_originPrefix)) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (_) {
            unawaited(_sendChromeInsets());
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && _isCurrentBoot(generation)) {
              final message = error.description;
              _updateUi(() {
                _loading = false;
                _error = context.s(
                  'reader.pageLoadFailed',
                  args: {'message': message},
                );
              });
            }
          },
        ),
      );
      if (!_isCurrentBoot(generation)) {
        await _releaseServer(server);
        return;
      }
      _web = web;
      _readyTimer?.cancel();
      _readyTimer = Timer(const Duration(seconds: 20), () {
        if (mounted && _loading) {
          _updateUi(() {
            _loading = false;
            _error = context.s('reader.pageLoadTimeout');
          });
        }
      });
      _updateUi(() {
        _loading = true;
        _error = null;
      });
      await web.loadRequest(uri);
    } on Object {
      await _releaseServer(server);
      rethrow;
    }
  }

  Future<void> _retry() async {
    if (_retryInFlight) return;
    _retryInFlight = true;
    try {
      await _stopReadAloud();
      if (!mounted) return;
      _readAloudNextChapter = false;
      _closeOldServer();
      _server = null;
      _web = null;
      _chrome.reset();
      _showFooterAtBottom = false;
      _bootStarted = true;
      _chapterHistory.clear();
      _pendingBookJump = null;
      _allowBookPop = false;
      _suppressHistoryPush = false;
      _updateUi(() {
        _loading = true;
        _error = null;
        _toc = const [];
      });
      await _boot();
    } finally {
      _retryInFlight = false;
    }
  }
}
