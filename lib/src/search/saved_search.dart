import 'dart:convert';

/// A named global-search query together with its mode and source filter.
///
/// Persisted as JSON strings in `SharedPreferences` so settings backup/restore
/// can carry saved searches along with the rest of the search history.
class SavedSearch {
  const SavedSearch({
    this.name = '',
    required this.query,
    this.titleOnly = false,
    this.sources = const [],
  });

  final String name;
  final String query;
  final bool titleOnly;

  /// Selected source ids; empty means all sources.
  final List<String> sources;

  String get displayName {
    final trimmed = name.trim();
    return trimmed.isEmpty ? query : trimmed;
  }

  /// Whether two saved searches encode the same target (name may change).
  bool sameTarget(SavedSearch other) {
    if (query != other.query || titleOnly != other.titleOnly) return false;
    final a = sources.toSet();
    final b = other.sources.toSet();
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  Map<String, Object?> toJson() => {
    if (name.isNotEmpty) 'name': name,
    'query': query,
    if (titleOnly) 'titleOnly': true,
    if (sources.isNotEmpty) 'sources': sources,
  };

  static SavedSearch? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final query = raw['query'];
    if (query is! String || query.trim().isEmpty) return null;
    final name = raw['name'];
    final sourcesRaw = raw['sources'];
    final sources = <String>[];
    if (sourcesRaw is List) {
      for (final item in sourcesRaw) {
        if (item is String && item.isNotEmpty && !sources.contains(item)) {
          sources.add(item);
        }
      }
    }
    sources.sort();
    return SavedSearch(
      name: name is String ? name.trim() : '',
      query: query.trim(),
      titleOnly: raw['titleOnly'] == true,
      sources: List.unmodifiable(sources),
    );
  }

  static List<SavedSearch> decodeList(Iterable<String> raw) {
    final out = <SavedSearch>[];
    for (final entry in raw) {
      try {
        final parsed = fromJson(jsonDecode(entry));
        if (parsed != null && !out.any(parsed.sameTarget)) out.add(parsed);
      } on Object {
        // Skip corrupt entries instead of losing the rest of the list.
      }
    }
    return out;
  }

  static List<String> encodeList(Iterable<SavedSearch> items) => [
    for (final item in items) jsonEncode(item.toJson()),
  ];
}
