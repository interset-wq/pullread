import 'annotation.dart';

/// Case-insensitive annotation filter shared by the annotations page.
///
/// The query is split on whitespace into terms; every term must match at least
/// one of the annotation's quote, note, heading, path or source name (AND
/// semantics). An empty or whitespace-only query matches everything.
bool annotationMatchesQuery(
  Annotation annotation,
  String query, {
  String sourceName = '',
}) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList();
  if (terms.isEmpty) return true;
  final haystack = [
    annotation.quote,
    annotation.note,
    annotation.heading ?? '',
    annotation.relativePath,
    sourceName,
  ].join('\n').toLowerCase();
  return terms.every(haystack.contains);
}

/// Filter [annotations] in place order using [annotationMatchesQuery].
List<Annotation> filterAnnotations(
  Iterable<Annotation> annotations,
  String query, {
  String Function(Annotation annotation)? sourceNameOf,
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return annotations.toList(growable: false);
  return [
    for (final annotation in annotations)
      if (annotationMatchesQuery(
        annotation,
        trimmed,
        sourceName: sourceNameOf?.call(annotation) ?? '',
      ))
        annotation,
  ];
}
