part of 'web_reader_page.dart';

extension _WebReaderPageReadAloud on _WebReaderPageState {
  bool get _readAloudActive =>
      _readAloudSession != null &&
      _readAloud.sessionId == _readAloudSession &&
      _readAloud.isActive;

  String get _readAloudPath =>
      _bookMode ? _activePath : widget.note.relativePath;

  String _readAloudTitle() {
    if (_bookMode) {
      if (_chapterTitle.isNotEmpty) return _chapterTitle;
      if (_title.isNotEmpty) return _title;
      return _activeFileName;
    }
    return _title.isNotEmpty ? _title : widget.note.fileName;
  }

  void _saveReadAloudPosition(String path, int index) {
    if (path.isEmpty || index < 0) return;
    try {
      RepoMeta.saveReadAloudPosition(widget.repoRoot, path, index);
    } on Object {
      // Metadata failures must not interrupt narration.
    }
  }

  void _clearReadAloudPosition(String path) {
    if (path.isEmpty) return;
    try {
      RepoMeta.clearReadAloudPosition(widget.repoRoot, path);
    } on Object {
      // Silent: metadata is best-effort.
    }
  }

  Future<Object?> _runJsResult(String script) async {
    final web = _web;
    if (web == null) return null;
    try {
      return await web.runJavaScriptReturningResult(script);
    } on Object {
      return null;
    }
  }

  Future<void> _toggleReadAloud() async {
    if (_readAloudActive) {
      await _stopReadAloud();
      return;
    }
    if (_readAloud.isActive) await _readAloud.stop();
    await _startReadAloud();
  }

  Future<void> _startReadAloud({
    bool fromStart = false,
    bool fromBookContinuation = false,
  }) async {
    if (_readAloudStarting) return;
    if (_web == null || _loading || _error != null) return;
    _readAloudStarting = true;
    try {
      final raw = await _runJsResult(
        'JSON.stringify(window.reader && window.reader.speechSegments '
        '? window.reader.speechSegments() : [])',
      );
      final segments = decodeReadAloudSegments(raw);
      if (!mounted) return;
      if (segments.isEmpty) {
        if (fromBookContinuation && _bookMode) {
          await _continueReadAloudChapter(_activePath);
        } else {
          _hint(context.s('reader.readAloudEmpty'));
        }
        return;
      }
      final path = _readAloudPath;
      var startIndex = 0;
      if (!fromStart) {
        final saved = RepoMeta.readReadAloudPosition(widget.repoRoot, path);
        if (saved != null && saved >= 0 && saved < segments.length) {
          startIndex = saved;
        }
      }
      final strings = context.strings;
      final rate = AppPrefs.instance?.readAloudRate ?? 1.0;
      final title = _readAloudTitle();
      final language = detectReadAloudLanguage(
        segments,
        uiLanguageCode: strings.locale.languageCode,
      );
      final errorSeen = _readAloud.errorSerial;
      final completionSeen = _readAloud.completionSerial;
      final session = await _readAloud.start(
        segments: segments,
        startIndex: startIndex,
        rate: rate,
        language: language,
        title: title,
        notificationTitle: strings(
          'reader.readAloudNotificationTitle',
          args: {'title': title},
        ),
        pausedLabel: strings('reader.readAloudPaused'),
        pauseLabel: strings('reader.readAloudPause'),
        resumeLabel: strings('reader.readAloudResume'),
        stopLabel: strings('reader.readAloudStop'),
        channelName: strings('reader.readAloudChannelName'),
      );
      if (!mounted) {
        unawaited(_readAloud.stop());
        return;
      }
      _readAloudSession = session;
      _readAloudSeenIndex = -1;
      _readAloudErrorSeen = errorSeen;
      _readAloudCompletionSeen = completionSeen;
      _chrome.show();
      _onReadAloudChanged();
    } on Object catch (error, stack) {
      AppLog.instance.error(
        'reader',
        'read aloud failed to start',
        error: error,
        stackTrace: stack,
      );
      if (mounted) _hint(context.s('reader.readAloudFailed'));
    } finally {
      _readAloudStarting = false;
    }
  }

  Future<void> _stopReadAloud() async {
    final session = _readAloudSession;
    if (session == null || _readAloud.sessionId != session) {
      _readAloudSession = null;
      _readAloudSeenIndex = -1;
      return;
    }
    _saveReadAloudPosition(_readAloudPath, _readAloud.index);
    _readAloudSession = null;
    _readAloudSeenIndex = -1;
    unawaited(
      _evaluate('window.reader && window.reader.clearSpeechHighlight()'),
    );
    await _readAloud.stop();
    if (mounted) _updateUi(() {});
  }

  Future<void> _toggleReadAloudPlayback() async {
    if (!_readAloudActive) return;
    if (_readAloud.isPlaying) {
      _saveReadAloudPosition(_readAloudPath, _readAloud.index);
      await _readAloud.pause();
    } else if (_readAloud.isPaused) {
      await _readAloud.resume();
    }
  }

  Future<void> _restartReadAloud() async {
    if (!_readAloudActive) return;
    try {
      await _readAloud.restart();
      _readAloudSeenIndex = 0;
      _saveReadAloudPosition(_readAloudPath, 0);
      unawaited(
        _evaluate('window.reader && window.reader.focusSpeechSegment(0)'),
      );
      if (mounted) _updateUi(() {});
    } on Object catch (error, stack) {
      AppLog.instance.error(
        'reader',
        'read aloud restart failed',
        error: error,
        stackTrace: stack,
      );
      if (mounted) _hint(context.s('reader.readAloudFailed'));
    }
  }

  Future<void> _changeReadAloudRate(double rate) async {
    final prefs = AppPrefs.instance;
    if (prefs != null) unawaited(prefs.setReadAloudRate(rate));
    await _readAloud.setRate(rate);
    if (mounted) _updateUi(() {});
  }

  void _onReadAloudChanged() {
    if (!mounted) return;
    final session = _readAloudSession;
    if (session == null) return;
    if (_readAloud.sessionId != session) {
      _readAloudSession = null;
      _readAloudSeenIndex = -1;
      _updateUi(() {});
      return;
    }
    if (_readAloud.errorSerial != _readAloudErrorSeen) {
      _readAloudErrorSeen = _readAloud.errorSerial;
      _readAloudSession = null;
      _readAloudSeenIndex = -1;
      unawaited(
        _evaluate('window.reader && window.reader.clearSpeechHighlight()'),
      );
      _hint(context.s('reader.readAloudFailed'));
      _updateUi(() {});
      return;
    }
    if (_readAloud.state == ReadAloudState.stopped) {
      if (_readAloud.completionSerial != _readAloudCompletionSeen) {
        _readAloudCompletionSeen = _readAloud.completionSerial;
        final finishedPath = _readAloudPath;
        _clearReadAloudPosition(finishedPath);
        _readAloudSession = null;
        _readAloudSeenIndex = -1;
        unawaited(
          _evaluate('window.reader && window.reader.clearSpeechHighlight()'),
        );
        _updateUi(() {});
        if (_bookMode) {
          unawaited(_continueReadAloudChapter(finishedPath));
        } else {
          _hint(context.s('reader.readAloudFinished'));
        }
        return;
      }
      // Stopped from the notification/control center: keep the current
      // paragraph as the resume point and dismiss the in-app bar.
      _saveReadAloudPosition(_readAloudPath, _readAloud.index);
      _readAloudSession = null;
      _readAloudSeenIndex = -1;
      unawaited(
        _evaluate('window.reader && window.reader.clearSpeechHighlight()'),
      );
      _updateUi(() {});
      return;
    }
    if (_readAloud.index != _readAloudSeenIndex) {
      _readAloudSeenIndex = _readAloud.index;
      _saveReadAloudPosition(_readAloudPath, _readAloud.index);
      unawaited(
        _evaluate(
          'window.reader && window.reader.focusSpeechSegment('
          '${_readAloud.index})',
        ),
      );
    }
    _updateUi(() {});
  }

  /// Continues narration into the next readable chapter in book Pages mode.
  Future<void> _continueReadAloudChapter(String finishedPath) async {
    final site = _site;
    if (site == null || !mounted) return;
    final current = site.pages.indexWhere((page) => page.path == finishedPath);
    if (current < 0) {
      _hint(context.s('reader.readAloudFinished'));
      return;
    }
    for (var i = current + 1; i < site.pages.length; i++) {
      final page = site.pages[i];
      final absolute = p.joinAll([widget.repoRoot, ...page.path.split('/')]);
      if (!File(absolute).existsSync()) continue;
      _readAloudNextChapter = true;
      _loadBookPath(page.path);
      return;
    }
    _hint(context.s('reader.readAloudFinished'));
  }

  Widget? _buildBottomArea() {
    final footer = (_chrome.visible || _showFooterAtBottom)
        ? _buildFooterNav()
        : null;
    final ttsActive = _readAloudActive;
    if (!ttsActive && footer == null) return null;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ttsActive)
            ReadAloudBar(
              state: _readAloud.state,
              index: _readAloud.index,
              total: _readAloud.segmentCount,
              rate: _readAloud.rate,
              title: _readAloudTitle(),
              onTogglePlay: () => unawaited(_toggleReadAloudPlayback()),
              onStop: () => unawaited(_stopReadAloud()),
              onRestart: () => unawaited(_restartReadAloud()),
              onRateChanged: (rate) => unawaited(_changeReadAloudRate(rate)),
            ),
          ?footer,
        ],
      ),
    );
  }
}
