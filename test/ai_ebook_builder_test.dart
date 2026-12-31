import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/ai/ai_client.dart';
import 'package:pullread/src/ai/ai_secret_store.dart';
import 'package:pullread/src/ai/ai_settings.dart';
import 'package:pullread/src/ai/ai_types.dart';
import 'package:pullread/src/books/book_outline.dart';
import 'package:pullread/src/books/user_books.dart';
import 'package:pullread/src/git/git_credentials.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/notes/note_index.dart';
import 'package:pullread/src/notes/note_scanner.dart';
import 'package:pullread/src/ui/books/ai_ebook_builder_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ScriptedProvider implements AiProvider {
  _ScriptedProvider(this.replies);

  final List<String> replies;
  final List<List<AiChatMessage>> requests = [];
  final List<AiCancellation?> cancellations = [];

  @override
  Stream<String> streamChat({
    required AiProviderConfig config,
    required String apiKey,
    required List<AiChatMessage> messages,
    AiCancellation? cancellation,
    String? sessionId,
  }) {
    final index = requests.length;
    requests.add(List<AiChatMessage>.unmodifiable(messages));
    cancellations.add(cancellation);
    final reply = replies[index < replies.length ? index : replies.length - 1];
    if (reply.length < 8) return Stream<String>.value(reply);
    return Stream<String>.fromIterable([
      reply.substring(0, 4),
      reply.substring(4, 8),
      reply.substring(8),
    ]);
  }

  @override
  Future<void> testConnection({
    required AiProviderConfig config,
    required String apiKey,
    String? sessionId,
  }) async {}

  @override
  Future<List<AiModelInfo>> listModels({
    required AiProviderConfig config,
    required String apiKey,
  }) async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory parent;
  late Directory repo;
  late _ScriptedProvider provider;
  late UserBook? created;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AiSettings.enabledKey: true,
      AiSettings.baseUrlKey: 'https://api.example.com/v1',
      AiSettings.modelKey: 'demo-model',
    });
    AiSettings.resetForTest();
    AiSecretStore.setBackendForTest(MemoryCredentialBackend());
    await AiSecretStore.write('sk-test-key');
    parent = Directory.systemTemp.createTempSync('pullread-ai-builder-');
    repo = Directory('${parent.path}${Platform.pathSeparator}repo')
      ..createSync();
    final note = File('${repo.path}${Platform.pathSeparator}guide.md')
      ..writeAsStringSync('Repository launch guide with unique source text.');
    await NoteIndexCache.write(repo.path, [
      NoteFile(
        relativePath: 'guide.md',
        absolutePath: note.path,
        modified: DateTime(2026),
        sizeBytes: note.lengthSync(),
      ),
    ]);
    provider = _ScriptedProvider([
      '[{"title":"Getting started","summary":"Launch"},'
          '{"title":"Next steps","summary":"Go further"}]',
      '## Launch\n\nStart with the guide.',
      '## Go further\n\nContinue reading.',
    ]);
    created = null;
  });

  tearDown(() async {
    AiSecretStore.setBackendForTest(null);
    AiSettings.resetForTest();
    try {
      if (parent.existsSync()) parent.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup on platforms with delayed handles.
    }
  });

  Future<void> openBuilder(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  created = await Navigator.push<UserBook>(
                    context,
                    MaterialPageRoute<UserBook>(
                      builder: (_) => AiEbookBuilderPage(
                        sources: [repo],
                        initialSource: repo,
                        client: provider,
                      ),
                    ),
                  );
                },
                child: const Text('open builder'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open builder'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'generates outline and chapters, selects notes and saves a book',
    (tester) async {
      await openBuilder(tester);
      expect(find.text('Build an ebook with AI'), findsOneWidget);
      expect(
        find.text('No notes selected; the ebook will use your topic only.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('ai-ebook-title')),
        'Contributor Guide',
      );
      await tester.enterText(
        find.byKey(const ValueKey('ai-ebook-topic')),
        'Write a practical contributor onboarding guide.',
      );

      await tester.tap(find.text('Choose notes'));
      await tester.pumpAndSettle();
      expect(find.text('Select source notes'), findsOneWidget);
      await tester.tap(find.text('guide.md'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ai-ebook-generate')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      expect(created, isNotNull);
      expect(created!.title, 'Contributor Guide');
      expect(created!.rootPath, startsWith('ai-books/'));
      expect(created!.chapters, hasLength(2));
      expect(created!.chapters[0].title, 'Getting started');
      expect(created!.chapters[0].content, contains('Start with the guide.'));
      expect(created!.chapters[1].content, contains('Continue reading.'));

      expect(provider.requests, hasLength(3));
      expect(
        provider.requests[0].last.content,
        contains('Repository launch guide with unique source text.'),
      );
      expect(provider.requests[1].last.content, contains('Chapter plan:'));
      expect(provider.requests[2].last.content, contains('Already written'));

      final stored = UserBookStore.read(repo.path);
      expect(stored, hasLength(1));
      expect(stored.single.description, contains('contributor onboarding'));
      expect(stored.single.chapters.every((c) => c.isGenerated), isTrue);
      final outline = BookOutlineReader.read(
        repo.path,
        stored.single.rootPath,
        const <NoteFile>[],
      );
      expect(outline!.chapters, hasLength(2));
      expect(outline.chapters.first.content, contains('Launch'));
      expect(
        File('${repo.path}${Platform.pathSeparator}guide.md')
            .readAsStringSync(),
        'Repository launch guide with unique source text.',
      );
    },
  );
}
