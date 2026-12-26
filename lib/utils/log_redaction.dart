/// Sanitize diagnostics without changing the request sent to the provider.
class LogRedaction {
  static final _query = RegExp(
    r'''([?&](?:key|api[_-]?key|access_token|token)=)[^&\s#"'<>]+''',
    caseSensitive: false,
  );
  static final _header = RegExp(
    r'^((?:authorization|x-api-key|x-goog-api-key):[ \t]*)[^\r\n]*',
    caseSensitive: false,
    multiLine: true,
  );

  static String clean(String text, {String? secret}) {
    if (secret != null && secret.isNotEmpty) {
      text = text.replaceAll(secret, '[redacted]');
    }
    return text
        .replaceAllMapped(_query, (m) => '${m[1]}[redacted]')
        .replaceAllMapped(_header, (m) => '${m[1]}[redacted]');
  }

  static String publicEndpoint(String url, String key) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '';
    final endpoint =
        uri.userInfo.isEmpty ? url : uri.replace(userInfo: '').toString();
    return clean(endpoint, secret: key);
  }

  static String request(
    Uri url,
    Map<String, String> headers,
    String body, {
    String? secret,
  }) {
    final endpoint = clean(
      url.removeFragment().replace(userInfo: '').toString().split('?').first,
      secret: secret,
    );
    final buffer = StringBuffer('POST $endpoint\n\n');
    for (final entry in headers.entries) {
      final name = entry.key.toLowerCase();
      final value =
          name == 'content-type' || name == 'anthropic-version'
              ? entry.value
              : '[redacted]';
      buffer.writeln('${entry.key}: $value');
    }
    return (buffer
          ..writeln()
          ..write(body))
        .toString();
  }

  static Map<String, Object?> row(Map<String, Object?> row) => {
    ...row,
    for (final key in ['request', 'response'])
      if (row[key] is String) key: clean(row[key] as String),
  };
}
