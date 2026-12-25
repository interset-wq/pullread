import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/search/saved_search.dart';
import 'package:pullread/src/theme/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPrefs.resetForTest();
  });

  test('saved search serializes and round-trips all fields', () {
    const search = SavedSearch(
      name: 'Flutter 状态',
      query: 'flutter OR riverpod path:docs',
      titleOnly: true,
      sources: ['a', 'local:b'],
    );
    final decoded = SavedSearch.fromJson(search.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.name, search.name);
    expect(decoded.query, search.query);
    expect(decoded.titleOnly, isTrue);
    expect(decoded.sources, ['a', 'local:b']);
    expect(decoded.displayName, search.name);

    const unnamed = SavedSearch(query: 'tag:dart');
    expect(SavedSearch.fromJson(unnamed.toJson())!.displayName, 'tag:dart');
  });

  test('decodeList skips corrupt and duplicate entries', () {
    final list = SavedSearch.decodeList([
      'not json',
      '{"query":""}',
      '{"query":"flutter","sources":["b","a","a"]}',
      '{"query":"flutter","sources":["a","b"],"name":"dup"}',
      '{"name":"other","query":"dart"}',
    ]);
    expect(list, hasLength(2));
    expect(list.first.query, 'flutter');
    expect(list.first.sources, ['a', 'b']);
    expect(list.last.name, 'other');
  });

  test(
    'saveSearch dedupes by target, updates name, trims and caps list',
    () async {
      final prefs = await AppPrefs.load();
      await prefs.saveSearch(
        const SavedSearch(name: ' first ', query: ' flutter ', sources: ['b']),
      );
      await prefs.saveSearch(
        const SavedSearch(name: 'renamed', query: 'flutter', sources: ['b']),
      );
      expect(prefs.savedSearches, hasLength(1));
      expect(prefs.savedSearches.single.name, 'renamed');
      expect(prefs.savedSearches.single.query, 'flutter');

      await prefs.saveSearch(const SavedSearch(query: '   '));
      expect(prefs.savedSearches, hasLength(1), reason: '空查询不保存');

      for (var i = 0; i < AppPrefs.maxSavedSearches + 3; i++) {
        await prefs.saveSearch(SavedSearch(query: 'q$i'));
      }
      expect(prefs.savedSearches, hasLength(AppPrefs.maxSavedSearches));
      expect(prefs.savedSearches.first.query, 'q22');

      AppPrefs.resetForTest();
      final reloaded = await AppPrefs.load();
      expect(reloaded.savedSearches.first.query, 'q22');
      expect(reloaded.savedSearches, hasLength(AppPrefs.maxSavedSearches));
    },
  );

  test('saved searches persist modes/sources and can be removed', () async {
    final prefs = await AppPrefs.load();
    const search = SavedSearch(
      name: '只看 A',
      query: 'state',
      titleOnly: true,
      sources: ['a'],
    );
    await prefs.saveSearch(search);
    AppPrefs.resetForTest();
    final reloaded = await AppPrefs.load();
    expect(reloaded.savedSearches.single.titleOnly, isTrue);
    expect(reloaded.savedSearches.single.sources, ['a']);

    await reloaded.removeSavedSearch(search);
    expect(reloaded.savedSearches, isEmpty);
    AppPrefs.resetForTest();
    final empty = await AppPrefs.load();
    expect(empty.savedSearches, isEmpty);
  });

  test('saved searches are included in backup preference whitelist', () {
    expect(AppPrefs.kBackupPreferenceKeys.contains('savedSearches'), isTrue);
  });
}
