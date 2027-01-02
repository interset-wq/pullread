import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../diagnostics/app_log.dart';
import 'ai_types.dart';

/// Converts a first user prompt into a concise conversation title.
String aiConversationTitle(String prompt, {int maxChars = 48}) {
  final collapsed = prompt.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.isEmpty) return 'New conversation';
  if (collapsed.length <= maxChars) return collapsed;
  return '${collapsed.substring(0, maxChars).trimRight()}…';
}

/// One persisted chat message. Only user/assistant turns are stored; tool
/// call scaffolding stays ephemeral inside a single agent run.
@immutable
class AiConversationMessage {
  const AiConversationMessage({
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String role;
  final String content;
  final DateTime createdAt;

  bool get isUser => role == 'user';

  AiChatMessage toChatMessage() => AiChatMessage(role: role, content: content);

  Map<String, Object?> toJson() => {
    'role': role,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
  };

  static AiConversationMessage? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final role = raw['role'];
    final content = raw['content'];
    if ((role != 'user' && role != 'assistant') ||
        content is! String ||
        content.trim().isEmpty) {
      return null;
    }
    final createdAt =
        DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return AiConversationMessage(
      role: role as String,
      content: content,
      createdAt: createdAt,
    );
  }
}

/// A local conversation shown in Lumi's history.
@immutable
class AiConversation {
  const AiConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messages = const [],
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<AiConversationMessage> messages;

  AiConversation copyWith({
    String? title,
    DateTime? updatedAt,
    List<AiConversationMessage>? messages,
  }) {
    return AiConversation(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'messages': [for (final message in messages) message.toJson()],
  };

  static AiConversation? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.trim().isEmpty) return null;
    final createdAt =
        DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final updatedAt =
        DateTime.tryParse(raw['updatedAt'] as String? ?? '') ?? createdAt;
    final rawTitle = raw['title'];
    final rawMessages = raw['messages'];
    final messages = <AiConversationMessage>[];
    if (rawMessages is List) {
      for (final entry in rawMessages) {
        final message = AiConversationMessage.tryFromJson(entry);
        if (message != null) messages.add(message);
      }
    }
    if (messages.length > AiConversationStore.maxMessages) {
      messages.removeRange(
        0,
        messages.length - AiConversationStore.maxMessages,
      );
    }
    final fallbackTitle = messages.isEmpty
        ? 'New conversation'
        : aiConversationTitle(
            messages
                .firstWhere(
                  (message) => message.isUser,
                  orElse: () => messages.first,
                )
                .content,
          );
    final title = rawTitle is String && rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : fallbackTitle;
    return AiConversation(
      id: id,
      title: title,
      createdAt: createdAt,
      updatedAt: updatedAt,
      messages: messages,
    );
  }
}

/// Local conversation persistence for Lumi.
///
/// Stored under app-private support storage (`ai/assistant/conversations.json`)
/// rather than `.meta`, so chat transcripts containing repository excerpts are
/// never included in metadata backups or exports.
class AiConversationStore {
  const AiConversationStore({this.baseDirectory});

  final Future<Directory> Function()? baseDirectory;

  static const int schemaVersion = 1;
  static const int maxConversations = 30;
  static const int maxMessages = 200;
  static const int maxMessageChars = 50000;

  Future<Directory> _directory() async {
    final base = baseDirectory != null
        ? await baseDirectory!()
        : await getApplicationSupportDirectory();
    return Directory(p.join(base.path, 'ai', 'assistant'));
  }

  Future<File> _file() async {
    final dir = await _directory();
    return File(p.join(dir.path, 'conversations.json'));
  }

  Future<List<AiConversation>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString());
      final rawList = decoded is Map ? decoded['conversations'] : decoded;
      if (rawList is! List) return const [];
      final conversations = <AiConversation>[];
      final seen = <String>{};
      for (final entry in rawList) {
        final conversation = AiConversation.tryFromJson(entry);
        if (conversation == null) continue;
        if (!seen.add(conversation.id)) continue;
        conversations.add(conversation);
      }
      conversations.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      if (conversations.length > maxConversations) {
        conversations.removeRange(maxConversations, conversations.length);
      }
      return conversations;
    } on Object catch (error) {
      AppLog.instance.warn(
        'ai',
        'failed to read assistant conversations',
        details: '$error',
      );
      return const [];
    }
  }

  Future<void> save(List<AiConversation> conversations) async {
    final sorted = [...conversations]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final bounded = sorted.take(maxConversations).map((conversation) {
      var messages = conversation.messages;
      if (messages.length > maxMessages) {
        messages = messages.sublist(messages.length - maxMessages);
      }
      messages = [
        for (final message in messages)
          AiConversationMessage(
            role: message.role,
            content: message.content.length > maxMessageChars
                ? message.content.substring(0, maxMessageChars)
                : message.content,
            createdAt: message.createdAt,
          ),
      ];
      return conversation.copyWith(messages: messages);
    }).toList();
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'version': schemaVersion,
          'conversations': [for (final item in bounded) item.toJson()],
        }),
        flush: true,
      );
      try {
        await temp.rename(file.path);
      } on Object {
        await file.writeAsString(await temp.readAsString(), flush: true);
        try {
          if (await temp.exists()) await temp.delete();
        } on Object {
          // Best-effort temporary cleanup.
        }
      }
    } on Object catch (error) {
      AppLog.instance.warn(
        'ai',
        'failed to persist assistant conversations',
        details: '$error',
      );
    }
  }
}

/// Generates a local conversation id without revealing any content.
String newAiConversationId() {
  final random = Random.secure();
  final hex = List.generate(
    12,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'chat-${DateTime.now().microsecondsSinceEpoch}-$hex';
}

/// Small helper used by the assistant page to serialize store writes.
class AiConversationSaveQueue {
  Future<void> _tail = Future<void>.value();

  Future<void> add(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }
}
