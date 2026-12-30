import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_error_messages.dart';
import '../../ai/ai_types.dart';
import '../../i18n/app_strings.dart';

/// Opens the streaming AI result sheet.
///
/// The sheet keeps request history only in memory for this sheet; closing or
/// stopping it cancels the in-flight request and discards the result unless
/// the user explicitly copies it or saves it as an annotation.
Future<void> showAiResultSheet(
  BuildContext context, {
  required AiTask task,
  required String preview,
  required AiProviderConfig config,
  required String apiKey,
  required List<AiChatMessage> messages,
  required Future<void> Function(String result) onSave,
  AiProvider? client,
}) {
  return showModalBottomSheet<void>(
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
      client: client,
    ),
  );
}

class AiResultSheet extends StatefulWidget {
  const AiResultSheet({
    required this.task,
    required this.preview,
    required this.config,
    required this.apiKey,
    required this.messages,
    required this.onSave,
    this.client,
    super.key,
  });

  final AiTask task;
  final String preview;
  final AiProviderConfig config;
  final String apiKey;
  final List<AiChatMessage> messages;
  final Future<void> Function(String result) onSave;
  final AiProvider? client;

  @override
  State<AiResultSheet> createState() => _AiResultSheetState();
}

class _AiResultSheetState extends State<AiResultSheet> {
  final String _sessionId = newAiSessionId();
  final StringBuffer _buffer = StringBuffer();
  StreamSubscription<String>? _subscription;
  AiCancellation? _cancellation;
  Timer? _copiedTimer;
  String? _error;
  bool _streaming = false;
  bool _stopped = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _start(notify: false);
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _cancelCurrent();
    super.dispose();
  }

  void _cancelCurrent() {
    _cancellation?.cancel();
    _cancellation = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _start({bool notify = true}) {
    _cancelCurrent();
    final cancellation = AiCancellation();
    _cancellation = cancellation;
    void reset() {
      _buffer.clear();
      _error = null;
      _stopped = false;
      _copied = false;
      _streaming = true;
    }

    if (notify) {
      setState(reset);
    } else {
      reset();
    }
    final client = widget.client ?? OpenAiCompatibleClient();
    final stream = client.streamChat(
      config: widget.config,
      apiKey: widget.apiKey,
      messages: widget.messages,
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
    Navigator.of(context).pop();
    await widget.onSave(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final text = _buffer.toString();
    final hasText = text.trim().isNotEmpty;
    final title = strings(
      widget.task == AiTask.explain
          ? 'ai.result.explainTitle'
          : 'ai.result.summarizeTitle',
    );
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
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasText)
                        SelectableText(
                          text,
                          key: const ValueKey('ai-result-text'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            height: 1.65,
                          ),
                        )
                      else if (_streaming)
                        Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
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
                            color: theme.colorScheme.errorContainer.withAlpha(
                              140,
                            ),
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
                  FilledButton.icon(
                    key: const ValueKey('ai-save-button'),
                    onPressed: hasText && !_streaming ? _save : null,
                    icon: const Icon(Icons.note_add_outlined, size: 18),
                    label: Text(strings('ai.result.save')),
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
