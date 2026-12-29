/// Removes API keys and authorization headers from text before it can reach
/// logs, diagnostics, snackbars or error details.
///
/// [secrets] should include the active API key (and any other exact secret
/// value); generic bearer/API-key patterns are masked even without it.
String redactAiSecrets(String input, {Iterable<String> secrets = const []}) {
  var text = input;
  final candidates = <String>{};
  for (final secret in secrets) {
    final trimmed = secret.trim();
    if (secret.isNotEmpty && secret.length >= 4) candidates.add(secret);
    if (trimmed.length >= 4) candidates.add(trimmed);
  }
  final ordered = candidates.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final secret in ordered) {
    text = text.replaceAll(secret, '[redacted]');
  }
  text = text.replaceAllMapped(
    RegExp(r'(authorization\s*[:=]\s*)(?:bearer\s+)?\S+', caseSensitive: false),
    (match) => '${match[1]}[redacted]',
  );
  text = text.replaceAllMapped(
    RegExp(
      r'((?:api[_-]?key|x-api-key)\s*[:=]\s*)[^\s,;]+',
      caseSensitive: false,
    ),
    (match) => '${match[1]}[redacted]',
  );
  text = text.replaceAllMapped(
    RegExp(r'\bsk-[A-Za-z0-9_-]{8,}'),
    (_) => '[redacted]',
  );
  return text;
}
