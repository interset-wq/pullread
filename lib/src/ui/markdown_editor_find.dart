part of 'markdown_editor.dart';

/// 查找替换：源码编辑器的匹配计算、跳转、替换与命中高亮。
extension _MarkdownEditorFind on _MarkdownEditorPageState {
  // ---- 查找替换 ---------------------------------------------------------

  void _openFind({bool focusReplace = false}) {
    if (_preview) _setStateInPart(() => _preview = false);
    if (!_findOpen) {
      // 有选中文本且不是多行时，把它作为初始查找词（常见编辑器行为）。
      if (_findQuery.isEmpty) {
        final sel = _controller.selection;
        if (sel.isValid && !sel.isCollapsed) {
          final selected = sel.textInside(_controller.text);
          if (selected.isNotEmpty && !selected.contains('\n')) {
            _findController.text = selected;
            _findQuery = selected;
          }
        }
      }
      _setStateInPart(() => _findOpen = true);
      _recomputeMatches(selectMatch: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (focusReplace ? _replaceFocus : _findFocus).requestFocus();
    });
  }

  void _closeFind() {
    if (!_findOpen) return;
    _setStateInPart(() {
      _findOpen = false;
      _findQuery = '';
      _matches = const [];
      _matchIndex = -1;
    });
    _findController.clear();
    _replaceController.clear();
    _controller.setFindHighlights(const [], -1);
    _editorFocus.requestFocus();
  }

  void _onFindChanged(String query) {
    _findQuery = query;
    _recomputeMatches(selectMatch: true, anchor: _currentMatchStart());
  }

  void _onCaseSensitiveChanged() {
    _setStateInPart(() => _caseSensitive = !_caseSensitive);
    _recomputeMatches(selectMatch: true, anchor: _currentMatchStart());
  }

  void _onWholeWordChanged() {
    _setStateInPart(() => _findWholeWord = !_findWholeWord);
    _recomputeMatches(selectMatch: true, anchor: _currentMatchStart());
  }

  int? _currentMatchStart() {
    if (_matchIndex >= 0 && _matchIndex < _matches.length) {
      return _matches[_matchIndex].start;
    }
    final sel = _controller.selection;
    return sel.isValid ? sel.baseOffset : null;
  }

  /// 按当前查找词重算匹配；[anchor] 为空时从源码选区/光标位置向后找，
  /// 找不到则回绕到第一处。[selectMatch] 会把当前命中设为源码选区。
  void _recomputeMatches({
    int? anchor,
    bool selectMatch = false,
    bool focusEditor = false,
  }) {
    final matches = findEditorMatches(
      _controller.text,
      _findQuery,
      caseSensitive: _caseSensitive,
      wholeWord: _findWholeWord,
    );
    var index = -1;
    if (matches.isNotEmpty) {
      final base =
          anchor ??
          (_controller.selection.isValid
              ? _controller.selection.baseOffset
              : 0);
      index = matches.indexWhere((m) => m.start >= base);
      if (index < 0) index = 0;
      if (selectMatch) {
        final match = matches[index];
        _controller.selection = TextSelection(
          baseOffset: match.start,
          extentOffset: match.end,
        );
      }
    }
    _setStateInPart(() {
      _matches = matches;
      _matchIndex = index;
    });
    _controller.setFindHighlights(matches, index);
    if (focusEditor) _editorFocus.requestFocus();
  }

  void _gotoMatch(int index, {bool focusEditor = true}) {
    if (index < 0 || index >= _matches.length) return;
    final match = _matches[index];
    _controller.selection = TextSelection(
      baseOffset: match.start,
      extentOffset: match.end,
    );
    _controller.setFindHighlights(_matches, index);
    _setStateInPart(() => _matchIndex = index);
    if (focusEditor) _editorFocus.requestFocus();
  }

  void _findNext() {
    if (_matches.isEmpty) return;
    final next = _matchIndex < 0 ? 0 : (_matchIndex + 1) % _matches.length;
    _gotoMatch(next);
  }

  void _findPrev() {
    if (_matches.isEmpty) return;
    final prev = _matchIndex < 0
        ? _matches.length - 1
        : (_matchIndex - 1 + _matches.length) % _matches.length;
    _gotoMatch(prev);
  }

  void _replaceCurrent() {
    if (_matches.isEmpty) return;
    var index = _matchIndex;
    if (index < 0 || index >= _matches.length) index = 0;
    final match = _matches[index];
    final text = _controller.text;
    if (match.end > text.length) return;
    final replacement = _replaceController.text;
    final newText = text.replaceRange(match.start, match.end, replacement);
    final caret = match.start + replacement.length;
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: caret),
    );
    _recomputeMatches(anchor: caret, selectMatch: true);
  }

  void _replaceAll() {
    if (_findQuery.isEmpty) return;
    final oldText = _controller.text;
    final matches = findEditorMatches(
      oldText,
      _findQuery,
      caseSensitive: _caseSensitive,
      wholeWord: _findWholeWord,
    );
    if (matches.isEmpty) return;
    final replacement = _replaceController.text;
    final caret = _controller.selection.isValid
        ? _controller.selection.baseOffset.clamp(0, oldText.length)
        : 0;
    final buffer = StringBuffer();
    var last = 0;
    for (final match in matches) {
      buffer
        ..write(oldText.substring(last, match.start))
        ..write(replacement);
      last = match.end;
    }
    buffer.write(oldText.substring(last));
    final newText = buffer.toString();
    // 保持光标大致位置（长度变化后夹到新文本长度）。
    final newCaret = caret.clamp(0, newText.length);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCaret),
    );
    _recomputeMatches(anchor: newCaret, selectMatch: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.s('code.replacedCount', args: {'count': matches.length}),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }
}

/// 查找编辑器里的全部非重叠命中（空查找词返回空）。
List<TextRange> findEditorMatches(
  String text,
  String query, {
  bool caseSensitive = false,
  bool wholeWord = false,
}) {
  if (query.isEmpty) return const [];
  final regex = RegExp(RegExp.escape(query), caseSensitive: caseSensitive);
  final checkStart = wholeWord && _isEditorWordChar(query[0]);
  final checkEnd = wholeWord && _isEditorWordChar(query[query.length - 1]);
  final out = <TextRange>[];
  for (final match in regex.allMatches(text)) {
    if (checkStart &&
        match.start > 0 &&
        _isEditorWordChar(text[match.start - 1])) {
      continue;
    }
    if (checkEnd &&
        match.end < text.length &&
        _isEditorWordChar(text[match.end])) {
      continue;
    }
    out.add(TextRange(start: match.start, end: match.end));
  }
  return out;
}

bool _isEditorWordChar(String ch) => RegExp(r'[A-Za-z0-9_]').hasMatch(ch);
