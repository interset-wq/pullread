import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ui/reader/local_reader_server.dart';

Future<String> _fetchNote(LocalReaderServer server, String path) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse('${server.origin}$path'));
    final response = await request.close();
    return await utf8.decoder.bind(response).join();
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('retained server keeps serving after the reader page closes', () async {
    final server = await LocalReaderServer.start(
      repoRoot: Directory.systemTemp.path,
      noteRelativePath: 'demo.md',
      markdown: '# Hello\n\nbody\n',
      title: 'Demo',
    );
    final lease = server.retain();

    await server.close();
    final body = await _fetchNote(server, '/api/note');
    expect(body, contains('Hello'));

    await lease.release();
    await expectLater(
      _fetchNote(server, '/api/note'),
      throwsA(isA<HttpException>()),
    );
    // Releasing a lease twice is harmless.
    await lease.release();
  });
}
