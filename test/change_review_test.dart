import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pullread/src/git/repo_meta.dart';
import 'package:pullread/src/i18n/app_strings.dart';
import 'package:pullread/src/review/change_review.dart';
import 'package:pullread/src/review/diff_parser.dart';
import 'package:pullread/src/ui/change_review_page.dart';
import 'package:pullread/src/ui/updates_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('diff parser', () {
    test('parses hunks, line numbers and change line kinds', () {
      const patch = '''diff --git a/a.md b/a.md
index 1111111..2222222 100644
--- a/a.md
+++ b/a.md
@@ -1,3 +1,4 @@
 one
-two
+TWO
 three
+four
@@ -10,2 +11,2 @@ section
-old
+new
''';
      final parsed = ParsedDiff.parse(patch);
      expect(parsed.hunkCount, 2);
      expect(parsed.hasHunks, isTrue);
      expect(parsed.hunkStarts, hasLength(2));
      expect(parsed.lines[parsed.hunkStarts[0]].kind, DiffLineKind.hunk);
      expect(
        parsed.lines[parsed.hunkStarts[0]].text,
        contains('@@ -1,3 +1,4 @@'),
      );
      expect(parsed.lines[parsed.hunkStarts[1]].text, contains('section'));

      final removedTwo = parsed.lines.firstWhere(
        (line) => line.kind == DiffLineKind.removed && line.text == 'two',
      );
      expect(removedTwo.oldLine, 2);
      final addedTwo = parsed.lines.firstWhere(
        (line) => line.kind == DiffLineKind.added && line.text == 'TWO',
      );
      expect(addedTwo.newLine, 2);
      final addedFour = parsed.lines.firstWhere(
        (line) => line.kind == DiffLineKind.added && line.text == 'four',
      );
      expect(addedFour.newLine, 4);
      final contextThree = parsed.lines.firstWhere(
        (line) => line.kind == DiffLineKind.context && line.text == 'three',
      );
      expect(contextThree.oldLine, 3);
      expect(contextThree.newLine, 3);
      final secondAdded = parsed.lines.last;
      expect(secondAdded.kind, DiffLineKind.added);
      expect(secondAdded.text, 'new');
      expect(secondAdded.newLine, 11);
    });

    test('empty patch has no hunks or lines', () {
      final parsed = ParsedDiff.parse('');
      expect(parsed.lines, isEmpty);
      expect(parsed.hunkStarts, isEmpty);
      expect(parsed.hasHunks, isFalse);
    });
  });

  group('review metadata', () {
    late Directory root;
    late Directory repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      root = Directory.systemTemp.createTempSync('review-meta-');
      repo = Directory('${root.path}${Platform.pathSeparator}notes')
        ..createSync();
    });

    tearDown(() {
      try {
        if (root.existsSync()) root.deleteSync(recursive: true);
      } on Object {
        // Windows 句柄占用时忽略
      }
    });

    test('persists snapshot stats, diff and reviewed state in .meta', () {
      final at = DateTime.utc(2026, 12, 23, 12);
      RepoMeta.setRecentChanges(
        repo.path,
        const [
          RepoChange(
            path: 'sub/note.md',
            added: false,
            additions: 2,
            deletions: 1,
            diff: '@@ -1,2 +1,3 @@\n-a\n+b\n+c\n',
          ),
          RepoChange(
            path: 'gone.md',
            added: false,
            deleted: true,
            deletions: 3,
          ),
        ],
        fromCommit: 'a' * 40,
        toCommit: 'b' * 40,
        at: at,
      );

      expect(RepoMeta.readRecentChanges(repo.path), {
        'sub/note.md': 'm',
        'gone.md': 'd',
      });
      final review = RepoMeta.readReview(repo.path)!;
      expect(review.createdAt, at);
      expect(review.fromCommit, 'a' * 40);
      expect(review.toCommit, 'b' * 40);
      expect(review.files, hasLength(2));
      expect(review.totalAdditions, 2);
      expect(review.totalDeletions, 4);
      expect(review.reviewed, isEmpty);
      final note = review.fileFor('sub/note.md')!;
      expect(note.kind, ChangeKind.modified);
      expect(note.additions, 2);
      expect(note.deletions, 1);
      expect(note.diff, contains('-a'));
      expect(review.fileFor('gone.md')!.kind, ChangeKind.deleted);

      RepoMeta.clearRecentChange(repo.path, 'sub/note.md');
      expect(
        RepoMeta.readRecentChanges(repo.path).containsKey('sub/note.md'),
        isFalse,
      );
      final afterOne = RepoMeta.readReview(repo.path)!;
      expect(afterOne.isReviewed('sub/note.md'), isTrue);
      expect(afterOne.isReviewed('gone.md'), isFalse);
      expect(afterOne.reviewedCount, 1);
      expect(afterOne.fileFor('sub/note.md')!.diff, contains('+b'));

      RepoMeta.clearRecentChanges(repo.path);
      expect(RepoMeta.readRecentChanges(repo.path), isEmpty);
      final afterAll = RepoMeta.readReview(repo.path)!;
      expect(afterAll.reviewedCount, 2);
    });

    test('ChangeReview JSON survives binary and truncation flags', () {
      final review = ChangeReview(
        createdAt: DateTime.utc(2026, 12, 23),
        files: const [
          RepoChange(
            path: 'img.png',
            added: true,
            binary: true,
            diffTruncated: true,
          ),
        ],
        reviewed: const {'img.png'},
      );
      final parsed = ChangeReview.fromJson(review.toJson())!;
      final file = parsed.files.single;
      expect(file.binary, isTrue);
      expect(file.diffTruncated, isTrue);
      expect(file.added, isTrue);
      expect(parsed.isReviewed('img.png'), isTrue);
    });
  });

  group('review UI', () {
    late Directory root;
    late Directory repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      root = Directory.systemTemp.createTempSync('review-ui-');
      repo = Directory('${root.path}${Platform.pathSeparator}notes')
        ..createSync();
      Directory('${repo.path}${Platform.pathSeparator}sub').createSync();
      File(
        '${repo.path}${Platform.pathSeparator}sub${Platform.pathSeparator}note.md',
      ).writeAsStringSync('# Note\n\nUpdated body.\n');
      RepoMeta.setRecentChanges(repo.path, const [
        RepoChange(
          path: 'sub/note.md',
          added: false,
          additions: 2,
          deletions: 1,
          diff:
              'diff --git a/sub/note.md b/sub/note.md\n'
              '--- a/sub/note.md\n'
              '+++ b/sub/note.md\n'
              '@@ -1,2 +1,3 @@\n'
              ' # Note\n'
              '-old body\n'
              '+new body\n'
              '+extra line\n'
              '@@ -8,1 +9,1 @@\n'
              '-tail old\n'
              '+tail new\n',
        ),
        RepoChange(
          path: 'gone.md',
          added: false,
          deleted: true,
          deletions: 3,
          diff: '@@ -1,3 +0,0 @@\n-removed one\n-removed two\n-removed three\n',
        ),
      ]);
    });

    tearDown(() {
      try {
        if (root.existsSync()) root.deleteSync(recursive: true);
      } on Object {
        // Windows 句柄占用时忽略
      }
    });

    testWidgets('updates inbox shows stats and opens diff review', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: UpdatesPage(sources: [(name: 'notes', root: repo)]),
        ),
      );
      await tester.pump();

      expect(find.text('sub · +2 -1'), findsOneWidget);
      expect(find.text('已删除'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('updates-review-sub/note.md')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('updates-review-sub/note.md')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ChangeReviewPage), findsOneWidget);
      expect(find.text('变更审阅'), findsOneWidget);
      expect(find.text('2 个文件 · +2 -4'), findsOneWidget);
      expect(find.text('+2 -1'), findsOneWidget);
      expect(find.text('第 1/2 处'), findsOneWidget);
      expect(find.text('new body'), findsOneWidget);
      expect(find.text('old body'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('review-next-change')));
      await tester.pumpAndSettle();
      expect(find.text('第 2/2 处'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('review-prev-change')));
      await tester.pumpAndSettle();
      expect(find.text('第 1/2 处'), findsOneWidget);

      await tester.tap(find.text('标记已查看'));
      await tester.pumpAndSettle();
      expect(RepoMeta.readReview(repo.path)!.isReviewed('sub/note.md'), isTrue);
      expect(
        RepoMeta.readRecentChanges(repo.path).containsKey('sub/note.md'),
        isFalse,
      );
      expect(find.text('已查看'), findsOneWidget);

      Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
      await tester.pumpAndSettle();
      expect(find.text('note.md'), findsNothing);
      expect(find.text('gone.md'), findsOneWidget);

      await tester.tap(find.text('gone.md'));
      await tester.pumpAndSettle();
      expect(find.text('此文件已在本次更新中删除。'), findsOneWidget);
      expect(find.text('removed one'), findsOneWidget);
    });

    testWidgets('file navigation switches selected change', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: ChangeReviewPage(
            repoRoot: repo.path,
            repoName: 'notes',
            initialPath: 'sub/note.md',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('sub/note.md'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('review-next-file')));
      await tester.pumpAndSettle();
      expect(find.text('gone.md'), findsWidgets);
      expect(
        find.text('This file was deleted in this update.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('review-prev-file')));
      await tester.pumpAndSettle();
      expect(find.text('sub/note.md'), findsWidgets);
    });
  });
}
