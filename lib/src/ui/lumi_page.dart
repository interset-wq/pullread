import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../ai/ai_agent.dart';
import '../ai/ai_agent_tools.dart';
import '../ai/ai_client.dart';
import '../ai/ai_conversation.dart';
import '../ai/ai_error_messages.dart';
import '../ai/ai_secret_store.dart';
import '../ai/ai_settings.dart';
import '../ai/ai_types.dart';
import '../i18n/app_strings.dart';
import 'markdown_preview.dart';
import 'settings/ai_settings_page.dart';

/// Lumi: PullRead's persistent, permission-gated AI assistant.
class LumiPage extends StatefulWidget {
  const LumiPage({
    this.settings,
    this.client,
    this.tools,
    this.store,
    this.documentBaseDirectory,
    this.initialDraft,
    super.key,
  });

  final AiSettings? settings;
  final AiProvider? client;
  final AiAgentToolExecutor? tools;
  final AiConversationStore? store;

  /// Optional prompt text prefilled in the composer, e.g. when opening Lumi
  /// from a bookshelf action.
  final String? initialDraft;

  /// Test hook forwarded to the default toolbox.
  final Future<Directory> Function()? documentBaseDirectory;

  @override
  State<LumiPage> createState() => _LumiPageState();
}

class _LumiPageState extends State<LumiPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final AiConversationSaveQueue _saveQueue = AiConversationSaveQueue();

  late final AiConversationStore _store;
  AiSettings? _settings;
  List<AiConversation> _conversations = const [];
  String? _activeId;
  String? _apiKey;
  bool _accessLoaded = false;
  bool _loadingConversations = true;

  bool _streaming = false;
  String _streamingText = '';
  String? _error;
  bool _stopped = false;
  bool _limitReached = false;
  List<AiAgentToolEvent> _toolEvents = const [];
  AiCancellation? _cancellation;
  int _runId = 0;
  bool _followBottom = true;
  bool _followScheduled = false;
  bool _userScrolling = false;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft?.trim() ?? '';
    if (draft.isNotEmpty) {
      _input.text = draft;
      _input.selection = TextSelection.collapsed(offset: draft.length);
    }
    _store = widget.store ?? AiConversationStore();
    final injected = widget.settings;
    if (injected != null) {
      _bind(injected);
    } else {
      final existing = AiSettings.instance;
      if (existing != null) {
        _bind(existing);
      } else {
        unawaited(_loadSettings());
      }
    }
    unawaited(_loadConversations());
  }

  Future<void> _loadSettings() async {
    final loaded = await AiSettings.load();
    if (!mounted) return;
    setState(() => _bind(loaded));
  }

  void _bind(AiSettings settings) {
    final previous = _settings;
    if (identical(previous, settings)) return;
    if (previous != null) {
      previous.removeListener(_onSettingsChanged);
    }
    _settings = settings;
    settings.addListener(_onSettingsChanged);
    unawaited(_refreshAccess());
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    setState(() {});
    unawaited(_refreshAccess());
  }

  Future<void> _refreshAccess() async {
    final key = await AiSecretStore.read();
    if (!mounted) return;
    setState(() {
      _apiKey = key;
      _accessLoaded = true;
    });
  }

  Future<void> _loadConversations() async {
    final loaded = await _store.load();
    if (!mounted) return;
    setState(() {
      _conversations = loaded;
      _loadingConversations = false;
    });
  }

  @override
  void dispose() {
    _cancelCurrent();
    _settings?.removeListener(_onSettingsChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  AiConversation? get _active {
    final id = _activeId;
    if (id == null) return null;
    for (final conversation in _conversations) {
      if (conversation.id == id) return conversation;
    }
    return null;
  }

  void _upsertConversation(AiConversation conversation) {
    final index = _conversations.indexWhere((c) => c.id == conversation.id);
    if (index >= 0) {
      _conversations = [
        ..._conversations.sublist(0, index),
        conversation,
        ..._conversations.sublist(index + 1),
      ];
    } else {
      _conversations = [conversation, ..._conversations];
    }
    _activeId = conversation.id;
  }

  void _persistConversations() {
    final snapshot = [..._conversations];
    unawaited(_saveQueue.add(() => _store.save(snapshot)));
  }

  void _cancelCurrent() {
    _cancellation?.cancel();
    _cancellation = null;
  }

  void _stop() {
    final cancellation = _cancellation;
    cancellation?.cancel();
    if (!mounted) return;
    setState(() {
      _streaming = false;
      _stopped = true;
    });
  }

  void _newChat() {
    if (_streaming) return;
    setState(() {
      _activeId = null;
      _error = null;
      _stopped = false;
      _limitReached = false;
      _streamingText = '';
      _toolEvents = const [];
    });
  }

  void _openConversation(String id) {
    if (_streaming) return;
    setState(() {
      _activeId = id;
      _error = null;
      _stopped = false;
      _limitReached = false;
      _streamingText = '';
      _toolEvents = const [];
    });
    _scrollToBottom();
  }

  Future<void> _deleteConversation(String id) async {
    if (_streaming) return;
    final remaining = [
      for (final item in _conversations)
        if (item.id != id) item,
    ];
    setState(() {
      _conversations = remaining;
      if (_activeId == id) {
        _activeId = null;
        _error = null;
        _stopped = false;
        _limitReached = false;
        _toolEvents = const [];
      }
    });
    _persistConversations();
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

  void _scrollToBottom() {
    _followBottom = true;
    _scheduleFollowBottom();
  }

  Future<void> _send([String? overrideText]) async {
    if (_streaming) return;
    final settings = _settings;
    if (settings == null) return;
    final prompt = (overrideText ?? _input.text).trim();
    if (prompt.isEmpty) return;
    final apiKey = await AiSecretStore.read();
    if (!mounted) return;
    setState(() => _apiKey = apiKey);
    final validation = settings.validate(apiKey: apiKey ?? '');
    if (!settings.enabled) {
      _showIssue(context.s('ai.disabled'));
      return;
    }
    if (validation != null) {
      _showIssue(aiErrorMessage(context.strings, validation));
      return;
    }
    final history = [...?_active?.messages];
    final now = DateTime.now();
    var conversation = _active;
    if (conversation == null) {
      conversation = AiConversation(
        id: newAiConversationId(),
        title: aiConversationTitle(prompt),
        createdAt: now,
        updatedAt: now,
      );
      _upsertConversation(conversation);
    }
    final userMessage = AiConversationMessage(
      role: 'user',
      content: prompt,
      createdAt: now,
    );
    final updated = conversation.copyWith(
      title: conversation.messages.isEmpty
          ? aiConversationTitle(prompt)
          : conversation.title,
      messages: [...conversation.messages, userMessage],
      updatedAt: now,
    );
    final cancellation = AiCancellation();
    final strings = context.strings;
    final runId = ++_runId;
    setState(() {
      _upsertConversation(updated);
      _input.clear();
      _streaming = true;
      _streamingText = '';
      _toolEvents = const [];
      _error = null;
      _stopped = false;
      _limitReached = false;
      _cancellation = cancellation;
    });
    _persistConversations();
    _scrollToBottom();

    final runner = AiAgentRunner(
      client: widget.client ?? OpenAiCompatibleClient(),
      tools:
          widget.tools ??
          AiAgentToolBox(documentsDirectory: widget.documentBaseDirectory),
    );
    AiAgentRunResult? result;
    String? errorText;
    try {
      result = await runner.run(
        config: settings.config,
        apiKey: apiKey!,
        history: history,
        userMessage: prompt,
        permissions: settings.permissions,
        cancellation: cancellation,
        sessionId: newAiSessionId(),
        onDelta: (visible) {
          if (!mounted || cancellation.isCancelled) return;
          if (visible == _streamingText) return;
          setState(() => _streamingText = visible);
        },
        onTool: (event) {
          if (!mounted) return;
          setState(() {
            _streamingText = '';
            _toolEvents = [..._toolEvents, event];
          });
        },
      );
    } on Object catch (error) {
      if (!cancellation.isCancelled) {
        errorText = aiErrorMessage(strings, error);
      }
    }
    if (!mounted || _runId != runId) return;
    if (_cancellation == cancellation) _cancellation = null;
    final answer = (result?.text ?? '').trim();
    setState(() {
      _streaming = false;
      _streamingText = '';
      _stopped = result?.stopped ?? cancellation.isCancelled;
      _limitReached = result?.limitReached ?? false;
      _error = errorText;
      if (answer.isNotEmpty) {
        final current = _active;
        if (current != null) {
          _upsertConversation(
            current.copyWith(
              messages: [
                ...current.messages,
                AiConversationMessage(
                  role: 'assistant',
                  content: answer,
                  createdAt: DateTime.now(),
                ),
              ],
              updatedAt: DateTime.now(),
            ),
          );
        }
      }
    });
    _persistConversations();
    _scrollToBottom();
  }

  Future<void> _retryLast() async {
    if (_streaming) return;
    final active = _active;
    if (active == null || active.messages.isEmpty) return;
    if (!active.messages.last.isUser) return;
    final prompt = active.messages.last.content;
    final remaining = active.messages.sublist(0, active.messages.length - 1);
    setState(() {
      _upsertConversation(
        active.copyWith(messages: remaining, updatedAt: DateTime.now()),
      );
      _error = null;
      _stopped = false;
      _limitReached = false;
    });
    _persistConversations();
    await _send(prompt);
  }

  void _showIssue(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
    );
    if (!mounted) return;
    unawaited(_refreshAccess());
  }

  Future<void> _openHistory() async {
    if (_streaming) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _LumiHistorySheet(
        conversations: [..._conversations],
        activeId: _activeId,
        onDelete: _deleteConversation,
      ),
    );
    if (!mounted || selected == null) return;
    _openConversation(selected);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final strings = context.strings;
    final enabled = settings?.enabled ?? false;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(strings('lumi.title')),
        actions: [
          IconButton(
            key: const ValueKey('lumi-new-chat'),
            tooltip: strings('lumi.newChat'),
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _streaming ? null : _newChat,
          ),
          IconButton(
            key: const ValueKey('lumi-history'),
            tooltip: strings('lumi.history'),
            icon: const Icon(Icons.history),
            onPressed: _streaming ? null : _openHistory,
          ),
          IconButton(
            key: const ValueKey('lumi-settings'),
            tooltip: strings('lumi.settings'),
            icon: const Icon(Icons.tune),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: settings == null || _loadingConversations
            ? const Center(child: CircularProgressIndicator())
            : !enabled
            ? _statusBody(
                icon: Icons.auto_awesome_outlined,
                title: strings('lumi.disabledTitle'),
                body: strings('lumi.disabledBody'),
                actionLabel: strings('lumi.openSettings'),
                key: const ValueKey('lumi-disabled'),
              )
            : !_accessLoaded
            ? const Center(child: CircularProgressIndicator())
            : _buildChat(context, settings),
      ),
    );
  }

  Widget _statusBody({
    required IconData icon,
    required String title,
    required String body,
    required String actionLabel,
    Key? key,
  }) {
    final theme = Theme.of(context);
    return Center(
      key: key,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 44, color: theme.colorScheme.primary),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(onPressed: _openSettings, child: Text(actionLabel)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChat(BuildContext context, AiSettings settings) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final validation = settings.validate(apiKey: _apiKey ?? '');
    if (validation != null) {
      return _statusBody(
        icon: Icons.key_outlined,
        title: strings('lumi.configureTitle'),
        body: aiErrorMessage(strings, validation),
        actionLabel: strings('lumi.openSettings'),
        key: const ValueKey('lumi-configure'),
      );
    }
    final active = _active;
    final messages = active?.messages ?? const <AiConversationMessage>[];
    final showEmpty = messages.isEmpty && !_streaming;
    final lastIsUser = messages.isNotEmpty && messages.last.isUser;
    final showRetry =
        !_streaming &&
        lastIsUser &&
        (_error != null || _stopped || _limitReached);
    final showStreamingBubble =
        _streaming ||
        _streamingText.trim().isNotEmpty ||
        _toolEvents.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onScrollMetrics,
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  _onScrollActivity(notification);
                  return false;
                },
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    if (showEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Column(
                          children: [
                            Icon(
                              Icons.auto_awesome,
                              size: 40,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              strings('lumi.emptyTitle'),
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              strings('lumi.emptyBody'),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    for (var i = 0; i < messages.length; i++)
                      _messageBubble(
                        theme,
                        messages[i],
                        renderMarkdown: messages.length - i <= 12,
                      ),
                    if (showStreamingBubble) ...[
                      for (final event in _toolEvents)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: event.ok
                                    ? theme.colorScheme.secondaryContainer
                                    : theme.colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    event.ok
                                        ? Icons.build_circle_outlined
                                        : Icons.error_outline,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      strings(
                                        event.ok
                                            ? 'lumi.toolOk'
                                            : 'lumi.toolFailed',
                                        args: {'name': event.name},
                                      ),
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (_streamingText.trim().isNotEmpty)
                        _assistantBubble(
                          theme,
                          _streamingText.trim(),
                          streaming: true,
                        )
                      else if (_streaming)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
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
                                strings('lumi.thinking'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer.withAlpha(
                              140,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _error!,
                            key: const ValueKey('lumi-error'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                    if (!_streaming && _stopped && _error == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          strings('lumi.stopped'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (!_streaming && _limitReached)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          strings('lumi.limitReached'),
                          key: const ValueKey('lumi-limit'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (showRetry)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const ValueKey('lumi-retry'),
                            onPressed: _retryLast,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text(strings('lumi.retry')),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            10,
            12,
            8 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('lumi-input'),
                      controller: _input,
                      enabled: !_streaming,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: strings('lumi.inputHint'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_streaming)
                    IconButton.filled(
                      key: const ValueKey('lumi-stop'),
                      tooltip: strings('lumi.stop'),
                      onPressed: _stop,
                      icon: const Icon(Icons.stop_rounded, size: 20),
                    )
                  else
                    IconButton.filled(
                      key: const ValueKey('lumi-send'),
                      tooltip: strings('lumi.send'),
                      onPressed: _send,
                      icon: const Icon(Icons.send_rounded, size: 18),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                strings('lumi.disclaimer'),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _messageBubble(
    ThemeData theme,
    AiConversationMessage message, {
    bool renderMarkdown = true,
  }) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6, left: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            message.content,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
        ),
      );
    }
    return _assistantBubble(
      theme,
      message.content,
      renderMarkdown: renderMarkdown,
    );
  }

  Widget _assistantBubble(
    ThemeData theme,
    String text, {
    bool streaming = false,
    bool renderMarkdown = true,
  }) {
    final fallback = SelectableText(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
    );
    final Widget child = renderMarkdown && !streaming
        ? MarkdownSnippet(markdown: text, fallback: fallback)
        : fallback;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4, right: 12),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }
}

class _LumiHistorySheet extends StatefulWidget {
  const _LumiHistorySheet({
    required this.conversations,
    required this.activeId,
    required this.onDelete,
  });

  final List<AiConversation> conversations;
  final String? activeId;
  final Future<void> Function(String id) onDelete;

  @override
  State<_LumiHistorySheet> createState() => _LumiHistorySheetState();
}

class _LumiHistorySheetState extends State<_LumiHistorySheet> {
  late List<AiConversation> _items = [...widget.conversations];

  Future<void> _confirmDelete(AiConversation conversation) async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings('lumi.deleteTitle')),
        content: Text(
          strings('lumi.deleteBody', args: {'title': conversation.title}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings('lumi.cancel')),
          ),
          FilledButton(
            key: const ValueKey('lumi-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings('lumi.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.onDelete(conversation.id);
    if (!mounted) return;
    setState(() {
      _items = [
        for (final item in _items)
          if (item.id != conversation.id) item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.strings;
    final height = MediaQuery.sizeOf(context).height * 0.68;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings('lumi.historyTitle'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: strings('common.close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _items.isEmpty
                  ? Center(
                      child: Text(
                        strings('lumi.historyEmpty'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        final localizations = MaterialLocalizations.of(context);
                        final subtitle =
                            '${localizations.formatShortDate(item.updatedAt.toLocal())}'
                            ' · ${strings('lumi.messages', args: {'count': item.messages.length})}';
                        return ListTile(
                          key: ValueKey('lumi-conversation-${item.id}'),
                          selected: item.id == widget.activeId,
                          leading: const Icon(Icons.chat_bubble_outline),
                          title: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(subtitle),
                          onTap: () => Navigator.of(context).pop(item.id),
                          trailing: IconButton(
                            tooltip: strings('lumi.historyDelete'),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _confirmDelete(item),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
