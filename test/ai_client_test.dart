import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_types.dart';

Future<void> _writeSse(
  HttpResponse response,
  List<Map<String, Object?>> events,
) async {
  response.headers.contentType = ContentType('text', 'event-stream');
  for (final event in events) {
    response.write('data: ${jsonEncode(event)}\n\n');
  }
  response.write('data: [DONE]\n\n');
  await response.flush();
}

Map<String, Object?> _chunk(String content) => {
  'choices': [
    {
      'delta': {'content': content},
    },
  ],
};

void main() {
  test('streams OpenAI-compatible SSE chunks with auth and payload', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, Object?>>[];
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      requests.add({
        'path': request.uri.path,
        'auth': request.headers.value('authorization'),
        'accept': request.headers.value('accept'),
        'body': body,
      });
      await _writeSse(request.response, [_chunk('Hel'), _chunk('lo')]);
      await request.response.close();
    });

    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(seconds: 3),
      idleTimeout: const Duration(seconds: 3),
    );
    final config = AiProviderConfig(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      model: 'demo-model',
      allowInsecureHttp: true,
    );
    final chunks = await client
        .streamChat(
          config: config,
          apiKey: 'sk-secret-key',
          messages: const [
            AiChatMessage(role: 'system', content: 'system'),
            AiChatMessage(role: 'user', content: 'question'),
          ],
        )
        .toList();

    expect(chunks.join(), 'Hello');
    expect(requests, hasLength(1));
    expect(requests.single['path'], '/v1/chat/completions');
    expect(requests.single['auth'], 'Bearer sk-secret-key');
    expect(requests.single['accept'], 'text/event-stream');
    final body = requests.single['body'] as Map;
    expect(body['model'], 'demo-model');
    expect(body['stream'], isTrue);
    expect(body['messages'], [
      {'role': 'system', 'content': 'system'},
      {'role': 'user', 'content': 'question'},
    ]);
  });

  test(
    'cancellation closes the stream without emitting later chunks',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final release = Completer<void>();
      final firstSent = Completer<void>();
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        request.response.bufferOutput = false;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write('data: ${jsonEncode(_chunk('first'))}\n\n');
        await request.response.flush();
        if (!firstSent.isCompleted) firstSent.complete();
        await release.future;
        try {
          request.response.write('data: ${jsonEncode(_chunk('second'))}\n\n');
          await request.response.close();
        } on Object {
          // The client closed the connection after cancellation.
        }
      });

      final client = OpenAiCompatibleClient(
        connectTimeout: const Duration(seconds: 3),
        idleTimeout: const Duration(seconds: 3),
      );
      final cancellation = AiCancellation();
      final chunks = <String>[];
      final done = Completer<void>();
      final subscription = client
          .streamChat(
            config: AiProviderConfig(
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
              model: 'demo',
              allowInsecureHttp: true,
            ),
            apiKey: 'sk-test',
            messages: const [AiChatMessage(role: 'user', content: 'hi')],
            cancellation: cancellation,
          )
          .listen((chunk) {
            chunks.add(chunk);
            cancellation.cancel();
          }, onDone: done.complete);
      await firstSent.future;
      await done.future.timeout(const Duration(seconds: 3));
      await subscription.cancel();
      release.complete();

      expect(chunks, ['first']);
    },
  );

  test('idle timeout maps to a timeout error', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final release = Completer<void>();
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write(': keepalive\n\n');
      await request.response.flush();
      await release.future;
      try {
        await request.response.close();
      } on Object {
        // Closed by client.
      }
    });

    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(seconds: 2),
      idleTimeout: const Duration(milliseconds: 80),
      maxRetries: 0,
      retryDelay: Duration.zero,
    );
    final error = await client
        .streamChat(
          config: AiProviderConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'demo',
            allowInsecureHttp: true,
          ),
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList()
        .then<Object?>((_) => null, onError: (Object error) => error);
    release.complete();

    expect(error, isA<AiException>());
    expect((error as AiException).kind, AiErrorKind.timeout);
  });

  test('connect timeout maps to a timeout error', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final release = Completer<void>();
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      await release.future;
      try {
        request.response.statusCode = 200;
        await request.response.close();
      } on Object {
        // Closed by client.
      }
    });

    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(milliseconds: 80),
      idleTimeout: const Duration(seconds: 2),
      maxRetries: 0,
    );
    final error = await client
        .streamChat(
          config: AiProviderConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'demo',
            allowInsecureHttp: true,
          ),
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList()
        .then<Object?>((_) => null, onError: (Object error) => error);
    release.complete();

    expect(error, isA<AiException>());
    expect((error as AiException).kind, AiErrorKind.timeout);
  });

  test('retries transient server errors before content is emitted', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var attempts = 0;
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      attempts++;
      if (attempts == 1) {
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
      await _writeSse(request.response, [_chunk('recovered')]);
      await request.response.close();
    });

    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(seconds: 2),
      idleTimeout: const Duration(seconds: 2),
      maxRetries: 1,
      retryDelay: Duration.zero,
    );
    final chunks = await client
        .streamChat(
          config: AiProviderConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'demo',
            allowInsecureHttp: true,
          ),
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList();

    expect(attempts, 2);
    expect(chunks.join(), 'recovered');
  });

  test('does not retry after content has already streamed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var attempts = 0;
    final release = Completer<void>();
    server.listen((request) async {
      attempts++;
      await utf8.decoder.bind(request).join();
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write('data: ${jsonEncode(_chunk('partial'))}\n\n');
      await request.response.flush();
      await release.future;
      try {
        await request.response.close();
      } on Object {
        // Closed by client.
      }
    });

    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(seconds: 2),
      idleTimeout: const Duration(milliseconds: 80),
      maxRetries: 2,
      retryDelay: Duration.zero,
    );
    final chunks = <String>[];
    Object? streamError;
    await client
        .streamChat(
          config: AiProviderConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            model: 'demo',
            allowInsecureHttp: true,
          ),
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .handleError((Object error) {
          streamError = error;
        })
        .forEach(chunks.add);
    release.complete();

    expect((streamError as AiException).kind, AiErrorKind.timeout);
    expect(chunks, ['partial']);
    expect(attempts, 1);
  });

  test(
    'maps HTTP status codes to localized error kinds and retries only 429',
    () async {
      final cases = <int, AiErrorKind>{
        400: AiErrorKind.badRequest,
        401: AiErrorKind.unauthorized,
        403: AiErrorKind.unauthorized,
        429: AiErrorKind.rateLimited,
        500: AiErrorKind.server,
      };
      for (final entry in cases.entries) {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var attempts = 0;
        server.listen((request) async {
          attempts++;
          await utf8.decoder.bind(request).join();
          request.response.statusCode = entry.key;
          request.response.write('{"error":{"message":"provider detail"}}');
          await request.response.close();
        });
        final client = OpenAiCompatibleClient(
          connectTimeout: const Duration(seconds: 2),
          idleTimeout: const Duration(seconds: 2),
          maxRetries: 1,
          retryDelay: Duration.zero,
        );
        final error = await client
            .streamChat(
              config: AiProviderConfig(
                baseUrl: 'http://127.0.0.1:${server.port}/v1',
                model: 'demo',
                allowInsecureHttp: true,
              ),
              apiKey: 'sk-test',
              messages: const [AiChatMessage(role: 'user', content: 'hi')],
            )
            .toList()
            .then<Object?>((_) => null, onError: (Object error) => error);
        expect(error, isA<AiException>(), reason: 'status ${entry.key}');
        expect((error as AiException).kind, entry.value);
        expect(error.toString(), isNot(contains('provider detail')));
        expect(
          attempts,
          entry.key == 429 || entry.key >= 500 ? 2 : 1,
          reason: 'status ${entry.key} retry policy',
        );
      }
    },
  );

  test('invalid JSON and empty responses map to typed errors', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      await utf8.decoder.bind(request).join();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      if (requests == 1) {
        request.response.write('data: {not-json}\n\n');
      } else {
        request.response.write('data: [DONE]\n\n');
      }
      await request.response.close();
    });
    final config = AiProviderConfig(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      model: 'demo',
      allowInsecureHttp: true,
    );
    final client = OpenAiCompatibleClient(
      connectTimeout: const Duration(seconds: 2),
      idleTimeout: const Duration(seconds: 2),
      maxRetries: 0,
    );
    final malformed = await client
        .streamChat(
          config: config,
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList()
        .then<Object?>((_) => null, onError: (Object error) => error);
    expect((malformed as AiException).kind, AiErrorKind.invalidResponse);

    final empty = await client
        .streamChat(
          config: config,
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList()
        .then<Object?>((_) => null, onError: (Object error) => error);
    expect((empty as AiException).kind, AiErrorKind.empty);
  });

  test(
    'testConnection sends a non-streaming request and maps failures',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      Map<String, Object?>? lastBody;
      var fail = false;
      server.listen((request) async {
        lastBody = Map<String, Object?>.from(
          jsonDecode(await utf8.decoder.bind(request).join()) as Map,
        );
        request.response.headers.contentType = ContentType.json;
        if (fail) {
          request.response.statusCode = 401;
          request.response.write('{"error":"unauthorized"}');
        } else {
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'role': 'assistant', 'content': 'OK'},
                },
              ],
            }),
          );
        }
        await request.response.close();
      });
      final client = OpenAiCompatibleClient(
        connectTimeout: const Duration(seconds: 2),
        idleTimeout: const Duration(seconds: 2),
      );
      final config = AiProviderConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'demo',
        allowInsecureHttp: true,
      );
      await client.testConnection(config: config, apiKey: 'sk-test');
      expect(lastBody?['stream'], isFalse);
      expect(lastBody?['model'], 'demo');
      expect(lastBody?['messages'], isA<List>());

      fail = true;
      final error = await client
          .testConnection(config: config, apiKey: 'sk-test')
          .then<Object?>((_) => null, onError: (Object error) => error);
      expect((error as AiException).kind, AiErrorKind.unauthorized);
    },
  );

  test('rejects plain HTTP unless explicitly opted in', () async {
    final client = OpenAiCompatibleClient();
    final error = await client
        .streamChat(
          config: const AiProviderConfig(
            baseUrl: 'http://example.com/v1',
            model: 'demo',
          ),
          apiKey: 'sk-test',
          messages: const [AiChatMessage(role: 'user', content: 'hi')],
        )
        .toList()
        .then<Object?>((_) => null, onError: (Object error) => error);
    expect((error as AiException).kind, AiErrorKind.insecureHttp);
  });
}
