import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_error_messages.dart';
import '../../ai/ai_types.dart';
import '../../i18n/app_strings.dart';
import 'adaptive_sheet.dart';
import '../markdown_preview.dart';

/// Opens the streaming AI result sheet.
///
/// The sheet keeps conversation turns only in memory for this sheet; closing
/// or stopping it cancels the in-flight request and discards the conversation
/// unless the user explicitly copies it or saves it as an annotation.
Future<void> showAiResultSheet(
  BuildContext context, {
  required AiTask task,
  required String preview,
  required AiProviderConfig config,
  required String apiKey,
  required List<AiChatMessage> messages,
  Future<void> Function(String result)? onSave,
  String? saveLabel,
  bool allowFollowUp = true,
  AiProvider? client,
}) {
  return showAdaptiveReaderSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AiResultSheet(
      task: task,
      preview: preview,
      config: config,
      apiKey: apiKey,
      messages: messages,
      onSave: onSave,
      saveLabel: saveLabel,
      allowFollowUp: allowFollowUp,
      client: client,
    ),
  );
}

class _AiTurn {
  const _AiTurn({required this.user, required this.assistant});

  /// Null for the initial request, whose user prompt is already in the
  /// sheet's base [AiResultSheet.messages].
  final String? user;
  final String assistant;
}

class AiResultSheet extends StatefulWidget {
  const AiResultSheet({
    required this.task,
    required this.preview,
    required this.config,
    required this.apiKey,
    required this.messages,
    this.onSave,
    this.saveLabel,
    this.allowFollowUp = true,
    this.client,
    super.key,
  });

  final AiTask task;
  final String preview;
  final AiProviderConfig config;
  final String apiKey;
  final List<AiChatMessage> messages;
  final Future<void> Function(String result)? onSave;
  final String? saveLabel;
  final bool allowFollowUp;
  final AiProvider? client;

  @override
  State<AiResultSheet> createState() => _AiResultSheetState();
}

class _AiResultSheetState extends State<AiResultSheet> {
  final String _sessionId = newAiSessionId();
  final StringBuffer _buffer = StringBuffer();
  final List<_AiTurn> _history = [];
  final TextEditingController _followUpController = TextEditingController();
  final ScrollController _scroll = ScrollController();
  StreamSubscription<String>? _subscription;
  AiCancellation? _cancellation;
  Timer? _copiedTimer;
  String? _error;
  String? _currentPrompt;
  bool _streaming = false;
  bool _stopped = false;
  bool _copied = false;
  bool _followBottom = true;
  bool _followScheduled = false;
  bool _userScrolling = false;

  @override
  void initState() {
    super.initState();
    _start(notify: false);
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _cancelCurrent();
    _followUpController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _nearBottom {
    if (!_scroll.hasClients) return true;
    final position = _scroll.position;
    return position.maxScrollExtent - position.pixels <= 96;
  }

  void _onScrollActivity(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolling = true;
    } else if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _userScrolling = true;
    }
    if (notification is UserScrollNotification ||
        (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) ||
        notification is ScrollEndNotification) {
      _followBottom = _nearBottom;
    }
    if (notification is ScrollEndNotification) {
      _userScrolling = false;
    }
  }

  bool _onScrollMetrics(ScrollMetricsNotification notification) {
    if (_followBottom && !_userScrolling) _scheduleFollowBottom();
    return false;
  }

  void _scheduleFollowBottom() {
    if (_followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted || !_scroll.hasClients || !_followBottom || _userScrolling) {
        return;
      }
      final position = _scroll.position;
      if (position.maxScrollExtent - position.pixels > 0.5) {
        position.jumpTo(position.maxScrollExtent);
      }
    });
  }

  void _cancelCurrent() {
    _cancellation?.cancel();
    _cancellation = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  List<AiChatMessage> _requestMessages() {
    final out = <AiChatMessage>[...widget.messages];
    for (final turn in _history) {
      if (turn.user != null) {
        out.add(AiChatMessage(role: 'user', content: turn.user!));
      }
      out.add(AiChatMessage(role: 'assistant', content: turn.assistant));
    }
    if (_currentPrompt != null) {
      out.add(AiChatMessage(role: 'user', content: _currentPrompt!));
    }
    return out;
  }

  void _start({bool notify = true}) {
    _cancelCurrent();
    final cancellation = AiCancellation();
    _cancellation = cancellation;
    _followBottom = true;
    void reset() {
      _buffer.clear();
      _error = null;
      _stopped = false;
      _copied = false;
      _streaming = true;
    }

    if (notify) {
      setState(reset);
      _scheduleFollowBottom();
    } else {
      reset();
    }
    final client = widget.client ?? OpenAiCompatibleClient();
    final stream = client.streamChat(
      config: widget.config,
      apiKey: widget.apiKey,
      messages: _requestMessages(),
      cancellation: cancellation,
      sessionId: _sessionId,
    );
    _subscription = stream.listen(
      (chunk) {
        if (!mounted || cancellation.isCancelled) return;
        setState(() => _buffer.write(chunk));
      },
      onError: (Object error) {
        if (!mounted || cancellation.isCancelled) return;
        setState(() {
          _streaming = false;
          _error = aiErrorMessage(context.strings, error);
        });
      },
      onDone: () {
        if (!mounted || cancellation.isCancelled) return;
        if (_buffer.toString().trim().isEmpty) {
          setState(() {
            _streaming = false;
            _error = aiErrorMessage(
              context.strings,
              const AiException(AiErrorKind.empty),
            );
          });
        } else {
          setState(() => _streaming = false);
        }
      },
      cancelOnError: true,
    );
  }

  void _stop() {
    _cancellation?.cancel();
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (!mounted) return;
    setState(() {
      _streaming = false;
      _stopped = true;
    });
  }

  void _sendFollowUp() {
    final prompt = _followUpController.text.trim();
    if (prompt.isEmpty || _streaming) return;
    final answer = _buffer.toString().trim();
    if (answer.isEmpty) return;
    _followBottom = true;
    setState(() {
      _history.add(_AiTurn(user: _currentPrompt, assistant: answer));
      _currentPrompt = prompt;
      _followUpController.clear();
    });
    _start();
  }

  Future<void> _copy() async {
    final text = _buffer.toString().trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _save() async {
    final text = _buffer.toString().trim();
    if (text.isEmpty) return;
    final onSave = widget.onSave;
    if (onSave == null) return;
    Navigator.of(context).pop();
    await onSave(text);
  }

  Widget _userBubble(ThemeData theme, String text) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 6, left: 24),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: SelectableText(
          text,
          style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
        ),
      ),
    );
  }

  Widget _assistantText(
    ThemeData theme,
    String text, {
    Key? key,
    EdgeInsets padding = EdgeInsets.zero,
    bool renderMarkdown = true,
  }) {
    final fallback = SelectableText(
      text,
      key: key,
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
    );
    final Widget child = renderMarkdown
        ? MarkdownSnippet(markdown: text, fallback: fallback)
        : fallback;
    return Padding(padding: padding, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final text = _buffer.toString();
    final hasText = text.trim().isNotEmpty;
    final title = strings(switch (widget.task) {
      AiTask.explain => 'ai.result.explainTitle',
      AiTask.summarize => 'ai.result.summarizeTitle',
      AiTask.generate => 'ai.result.generateTitle',
    });
    final host =
        Uri.tryParse(widget.config.baseUrl.trim())?.host ??
        widget.config.baseUrl.trim();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  IconButton(
                    tooltip: strings('common.close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.preview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                strings(
                  'ai.result.sentTo',
                  args: {'provider': host, 'model': widget.config.model},
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Divider(height: 20),
              Flexible(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onScrollMetrics,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      _onScrollActivity(notification);
                      return false;
                    },
                    child: SingleChildScrollView(
                      controller: _scroll,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _history.length; i++) ...[
                            if (_history[i].user != null)
                              _userBubble(theme, _history[i].user!),
                            _assistantText(
                              theme,
                              _history[i].assistant,
                              key: ValueKey('ai-history-text-$i'),
                              padding: EdgeInsets.only(
                                top: _history[i].user == null ? 0 : 2,
                                bottom: 8,
                              ),
                            ),
                          ],
                          if (_currentPrompt != null)
                            _userBubble(theme, _currentPrompt!),
                          if (hasText)
                            _assistantText(
                              theme,
                              text,
                              key: const ValueKey('ai-result-text'),
                              renderMarkdown: !_streaming,
                            )
                          else if (_streaming)
                            Row(
                              children: [
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  strings('ai.result.thinking'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          if (_stopped)
                            Padding(
                              padding: EdgeInsets.only(top: hasText ? 10 : 0),
                              child: Text(
                                strings('ai.result.stopped'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (_error != null) ...[
                            if (hasText) const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer
                                    .withAlpha(140),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _error!,
                                key: const ValueKey('ai-result-error'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.allowFollowUp) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('ai-followup-field'),
                        controller: _followUpController,
                        enabled: !_streaming && hasText,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendFollowUp(),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: strings('ai.followUpHint'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('ai-followup-send'),
                      tooltip: strings('ai.send'),
                      onPressed: !_streaming && hasText ? _sendFollowUp : null,
                      icon: const Icon(Icons.send_rounded, size: 18),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_streaming)
                    OutlinedButton.icon(
                      key: const ValueKey('ai-stop-button'),
                      onPressed: _stop,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text(strings('ai.result.stop')),
                    )
                  else
                    OutlinedButton.icon(
                      key: const ValueKey('ai-retry-button'),
                      onPressed: _start,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(strings('ai.result.retry')),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('ai-copy-button'),
                    onPressed: hasText && !_streaming ? _copy : null,
                    icon: Icon(
                      _copied ? Icons.check : Icons.copy_outlined,
                      size: 18,
                    ),
                    label: Text(
                      strings(_copied ? 'ai.result.copied' : 'ai.result.copy'),
                    ),
                  ),
                  if (widget.onSave != null)
                    FilledButton.icon(
                      key: const ValueKey('ai-save-button'),
                      onPressed: hasText && !_streaming ? _save : null,
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: Text(
                        widget.saveLabel ?? strings('ai.result.save'),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
