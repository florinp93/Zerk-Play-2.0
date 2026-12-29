final class EmbyApiException implements Exception {
  EmbyApiException({
    required this.statusCode,
    required this.reasonPhrase,
    required this.body,
    this.uri,
  });

  final int statusCode;
  final String? reasonPhrase;
  final Object? body;
  final Uri? uri;

  bool get refused => statusCode == 401 || statusCode == 403;

  bool get temporary => statusCode == 429 || statusCode >= 500;

  String? get serverMessage {
    final b = body;
    final raw = b is Map ? b['message'] ?? b['Message'] ?? b['error'] ?? b['detail'] : b;
    if (raw is! String) return null;
    final text = raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
    if (text.isEmpty || text.startsWith('<') || text.contains('<html')) return null;
    return text.length > 200 ? '${text.substring(0, 200)}…' : text;
  }

  @override
  String toString() {
    return 'EmbyApiException(statusCode: $statusCode, reasonPhrase: $reasonPhrase, body: $body, uri: $uri)';
  }
}
