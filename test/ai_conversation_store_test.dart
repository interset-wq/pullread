import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pullread/src/ai/ai_conversation.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pullread-lumi-store-');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('persists conversations under app support and reloads sorted', () async {
    final store = AiConversationStore(baseDirectory: () async => temp);
    final first = AiConversation(
      id: 'chat-1',
      title: 'First',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 2),
      messages: [
        AiConversationMessage(
          role: 'user',
          content: 'Hello',
          createdAt: DateTime(2026, 1, 1),
        ),
        AiConversationMessage(
          role: 'assistant',
          content: '<pullread_source>safe</pullread_source>',
          createdAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    final second = AiConversation(
      id: 'chat-2',
      title: 'Second',
      createdAt: DateTime(2026, 1, 3),
      updatedAt: DateTime(2026, 1, 3),
      messages: [
        AiConversationMessage(
          role: 'user',
          content: 'Later',
          createdAt: DateTime(2026, 1, 3),
        ),
      ],
    );

    await store.save([first, second]);
    final file = File(
      p.join(temp.path, 'ai', 'assistant', 'conversations.json'),
    );
    expect(file.existsSync(), isTrue);
    final decoded = jsonDecode(file.readAsStringSync()) as Map;
    expect(decoded['version'], AiConversationStore.schemaVersion);

    final reloaded = await store.load();
    expect(reloaded.map((c) => c.id), ['chat-2', 'chat-1']);
    expect(reloaded.last.messages, hasLength(2));
    expect(reloaded.last.messages.first.content, 'Hello');
    expect(reloaded.last.updatedAt, DateTime(2026, 1, 2));

    // The transcript lives outside `.meta` and never uses metadata paths.
    expect(file.path.contains('${p.separator}.meta'), isFalse);
  });

  test('skips corrupt entries and recovers from broken files', () async {
    final store = AiConversationStore(baseDirectory: () async => temp);
    final file = File(
      p.join(temp.path, 'ai', 'assistant', 'conversations.json'),
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'version': 1,
        'conversations': [
          {'id': '', 'title': 'bad'},
          {
            'id': 'ok',
            'title': '',
            'createdAt': '2026-02-01T10:00:00.000',
            'updatedAt': 'not-a-date',
            'messages': [
              {'role': 'system', 'content': 'ignored'},
              {
                'role': 'user',
                'content': 'What can Lumi do?',
                'createdAt': '2026-02-01T10:00:00.000',
              },
              {'role': 'assistant', 'content': '   '},
            ],
          },
        ],
      }),
    );
    final loaded = await store.load();
    expect(loaded, hasLength(1));
    expect(loaded.single.id, 'ok');
    expect(loaded.single.title, 'What can Lumi do?');
    expect(loaded.single.messages, hasLength(1));
    expect(loaded.single.messages.single.role, 'user');

    file.writeAsStringSync('{not json');
    expect(await store.load(), isEmpty);
  });

  test('bounds message count and content size before saving', () async {
    final store = AiConversationStore(baseDirectory: () async => temp);
    final messages = [
      for (var i = 0; i < AiConversationStore.maxMessages + 5; i++)
        AiConversationMessage(
          role: i.isEven ? 'user' : 'assistant',
          content: 'message $i',
          createdAt: DateTime(2026, 1, 1),
        ),
      AiConversationMessage(
        role: 'assistant',
        content: 'x' * (AiConversationStore.maxMessageChars + 100),
        createdAt: DateTime(2026, 1, 1),
      ),
    ];
    await store.save([
      AiConversation(
        id: 'big',
        title: 'Big',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        messages: messages,
      ),
    ]);
    final loaded = await store.load();
    expect(loaded.single.messages, hasLength(AiConversationStore.maxMessages));
    expect(
      loaded.single.messages.last.content.length,
      AiConversationStore.maxMessageChars,
    );
  });

  test('builds concise titles and unique ids', () {
    expect(aiConversationTitle('   '), 'New conversation');
    expect(aiConversationTitle('Hello\n  world'), 'Hello world');
    expect(aiConversationTitle('a' * 100, maxChars: 10), 'aaaaaaaaaa…');
    final ids = {for (var i = 0; i < 20; i++) newAiConversationId()};
    expect(ids, hasLength(20));
  });
}
