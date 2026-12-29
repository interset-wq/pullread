part of 'web_reader_page.dart';

extension _WebReaderPageAi on _WebReaderPageState {
  bool get _aiEnabled => _aiSettings?.enabled ?? false;

  void _attachAiSettings() {
    final existing = AiSettings.instance;
    if (existing != null) {
      _bindAiSettings(existing);
      return;
    }
    unawaited(_loadAiSettings());
  }

  Future<void> _loadAiSettings() async {
    final loaded = await AiSettings.load();
    if (!mounted) return;
    _bindAiSettings(loaded);
  }

  void _bindAiSettings(AiSettings settings) {
    if (identical(_aiSettings, settings)) return;
    _aiSettings?.removeListener(_onAiSettingsChanged);
    _aiSettings = settings;
    settings.addListener(_onAiSettingsChanged);
    if (mounted) {
      unawaited(_sendAiEnabled());
      _syncSelectionMenu();
    }
  }

  void _onAiSettingsChanged() {
    if (!mounted) return;
    _updateUi(() {});
    unawaited(_sendAiEnabled());
    _syncSelectionMenu();
  }

  void _syncSelectionMenu() {
    if (!mounted || !_dependenciesReady) return;
    final strings = context.strings;
    final selectionMenu = _selectionMenu ??= SelectionMenuChannel(
      _onNativeSelectionAction,
    );
    final selectionMenuEnabled =
        SelectionMenuChannel.usesNativeMenu &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    final explain = _aiEnabled ? strings('ai.explain') : '';
    if (selectionMenuEnabled != _selectionMenuEnabled ||
        strings('reader.highlight') != _selectionMenuHighlight ||
        strings('reader.note') != _selectionMenuNote ||
        explain != _selectionMenuExplain) {
      _selectionMenuEnabled = selectionMenuEnabled;
      _selectionMenuHighlight = strings('reader.highlight');
      _selectionMenuNote = strings('reader.note');
      _selectionMenuExplain = explain;
      unawaited(
        selectionMenu.configure(
          highlightLabel: _selectionMenuHighlight!,
          noteLabel: _selectionMenuNote!,
          explainLabel: explain,
          enabled: selectionMenuEnabled,
        ),
      );
    }
  }

  Future<void> _sendAiEnabled() async {
    await _evaluate(
      'window.reader && window.reader.setAiEnabled(${_aiEnabled ? 'true' : 'false'})',
    );
  }

  Future<({AiProviderConfig config, String apiKey})?> _prepareAi() async {
    if (!mounted) return null;
    final strings = context.strings;
    final settings = _aiSettings ?? await AiSettings.load();
    if (!mounted) return null;
    _bindAiSettings(settings);
    if (!settings.enabled) {
      _showAiIssue(strings('ai.disabled'));
      return null;
    }
    final apiKey = await AiSecretStore.read();
    if (!mounted) return null;
    final validation = settings.validate(apiKey: apiKey ?? '');
    if (validation != null) {
      _showAiIssue(aiErrorMessage(strings, validation));
      return null;
    }
    return (config: settings.config, apiKey: apiKey!);
  }

  void _showAiIssue(String message) {
    if (!mounted) return;
    final strings = context.s;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          persist: false,
          action: SnackBarAction(
            label: strings('ai.openSettings'),
            onPressed: () {
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
              );
            },
          ),
        ),
      );
  }

  Future<void> _runAiExplain(Map<dynamic, dynamic> raw, String quote) async {
    final ready = await _prepareAi();
    if (ready == null || !mounted) return;
    final rawHeading = raw['heading'];
    final rawPrefix = raw['prefix'];
    final rawSuffix = raw['suffix'];
    final prompt = buildAiPrompt(
      task: AiTask.explain,
      title: _title.isEmpty ? _activeFileName : _title,
      heading: rawHeading is String ? rawHeading : null,
      selection: quote,
      prefix: rawPrefix is String ? rawPrefix : '',
      suffix: rawSuffix is String ? rawSuffix : '',
    );
    final strings = context.s;
    await showAiResultSheet(
      context,
      task: AiTask.explain,
      preview: quote.trim(),
      config: ready.config,
      apiKey: ready.apiKey,
      messages: prompt.messages,
      onSave: (result) async {
        if (!mounted) return;
        _saveNewAnnotation(
          raw,
          quote: quote,
          note: result,
          color: AnnotationColor.blue,
        );
        _hint(strings('ai.result.saved'));
      },
    );
  }

  Future<void> _runAiSummarize() async {
    final ready = await _prepareAi();
    if (ready == null || !mounted) return;
    final strings = context.s;
    var content = _rawMarkdown ?? '';
    if (content.trim().isEmpty) {
      try {
        final file = File(_absolutePath);
        if (await file.exists()) content = await file.readAsString();
      } on Object {
        content = '';
      }
    }
    if (!mounted) return;
    if (content.trim().isEmpty) {
      _hint(strings('ai.summaryEmpty'));
      return;
    }
    final site = _site;
    final title = _bookMode
        ? (site?.title ?? _title)
        : (_title.isEmpty ? _activeFileName : _title);
    final heading = _bookMode
        ? (_chapterTitle.isEmpty ? _title : _chapterTitle)
        : null;
    final prompt = buildAiPrompt(
      task: AiTask.summarize,
      title: title,
      heading: heading,
      document: content,
    );
    final preview = heading == null || heading.isEmpty ? title : heading;
    await showAiResultSheet(
      context,
      task: AiTask.summarize,
      preview: preview,
      config: ready.config,
      apiKey: ready.apiKey,
      messages: prompt.messages,
      onSave: (result) async {
        if (!mounted) return;
        _saveAiAnnotation(quote: preview, note: result);
        _hint(strings('ai.result.saved'));
      },
    );
  }

  void _saveAiAnnotation({required String quote, required String note}) {
    final now = DateTime.now();
    final headingIndex = _heading >= 0 && _heading < _toc.length
        ? _heading
        : null;
    final annotation = Annotation(
      id: Annotation.newId(now),
      relativePath: _activePath,
      quote: quote,
      heading: _bookMode
          ? (_chapterTitle.isEmpty ? null : _chapterTitle)
          : null,
      headingIndex: headingIndex,
      fraction: _fraction.clamp(0.0, 1.0),
      note: note,
      color: AnnotationColor.blue,
      createdAt: now,
      updatedAt: now,
    );
    AnnotationStore.add(widget.repoRoot, annotation);
    unawaited(_sendAnnotations());
    if (mounted) _updateUi(() {});
  }
}
