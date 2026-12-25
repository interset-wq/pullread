import 'dart:convert';
import 'dart:io';

/// Per-repository tag rules stored under `<parent>/.meta/tag_overrides/`.
///
/// Repository contents stay read-only: renames, merges and deletes are kept
/// as local rules and applied whenever tags are scanned or displayed.
class TagOverrides {
  const TagOverrides(this.rules);

  /// Raw tag -> effective tag. An empty target hides the raw tag.
  final Map<String, String> rules;

  static const empty = TagOverrides({});

  static File _file(Directory root) {
    final normalized = Directory(root.path).path;
    final name = normalized.split(Platform.pathSeparator).last;
    final parent = Directory(normalized).parent.path;
    return File(
      '$parent${Platform.pathSeparator}.meta'
      '${Platform.pathSeparator}tag_overrides'
      '${Platform.pathSeparator}$name.json',
    );
  }

  static TagOverrides load(Directory root) {
    final file = _file(root);
    if (!file.existsSync()) return empty;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return empty;
      final rawRules = decoded['rules'];
      if (rawRules is! Map) return empty;
      final rules = <String, String>{};
      for (final entry in rawRules.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && key.isNotEmpty && value is String) {
          rules[key] = value;
        }
      }
      return TagOverrides(Map.unmodifiable(rules));
    } on Object {
      return empty;
    }
  }

  static bool save(Directory root, TagOverrides overrides) {
    final file = _file(root);
    try {
      if (overrides.rules.isEmpty) {
        if (file.existsSync()) file.deleteSync();
        return true;
      }
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({'rules': Map<String, String>.from(overrides.rules)}),
      );
      return true;
    } on Object {
      return false;
    }
  }

  /// Apply rules once (no recursion), preserving order and removing duplicates.
  List<String> apply(Iterable<String> tags) {
    final out = <String>[];
    final seen = <String>{};
    for (final tag in tags) {
      final mapped = rules.containsKey(tag) ? rules[tag]! : tag;
      if (mapped.isNotEmpty && seen.add(mapped)) out.add(mapped);
    }
    return out;
  }

  /// Rename [from] to [to]. Renaming onto an existing tag merges them.
  TagOverrides rename(String from, String to) {
    if (from.isEmpty || to.isEmpty || from == to) return this;
    final next = Map<String, String>.from(rules);
    for (final entry in next.entries.toList()) {
      if (entry.value == from) next[entry.key] = to;
    }
    next.remove(to);
    next[from] = to;
    final cleaned = <String, String>{
      for (final entry in next.entries)
        if (entry.key != entry.value) entry.key: entry.value,
    };
    return TagOverrides(Map.unmodifiable(cleaned));
  }

  /// Hide [tag], including other raw tags previously renamed into it.
  TagOverrides deleteTag(String tag) {
    if (tag.isEmpty) return this;
    final next = Map<String, String>.from(rules);
    for (final entry in next.entries.toList()) {
      if (entry.value == tag) next[entry.key] = '';
    }
    next[tag] = '';
    return TagOverrides(Map.unmodifiable(next));
  }

  static List<String> effectiveTags(String repoRoot, Iterable<String> tags) =>
      load(Directory(repoRoot)).apply(tags);
}
