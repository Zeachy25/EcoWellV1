import 'package:http/http.dart' as http;

/// HTTP client for Supabase that gives up on a request after a time limit,
/// so a dead connection ends in an error (and the screen's cache fallback or
/// error message) instead of a spinner that never stops.
///
/// The limit covers the time until the response starts arriving.
class TimeoutClient extends http.BaseClient {
  TimeoutClient({http.Client? inner, Duration Function(Uri url)? limitFor})
    : _inner = inner ?? http.Client(),
      _limitFor = limitFor ?? timeoutFor;

  final http.Client _inner;
  final Duration Function(Uri url) _limitFor;

  /// Tables, RPCs and auth.
  static const defaultTimeout = Duration(seconds: 15);

  /// Edge Functions (the AI coach waits for the model).
  static const functionsTimeout = Duration(seconds: 45);

  /// Photo uploads and downloads on slow mobile data.
  static const storageTimeout = Duration(minutes: 2);

  static Duration timeoutFor(Uri url) {
    final path = url.path;
    if (path.startsWith('/storage/')) return storageTimeout;
    if (path.startsWith('/functions/')) return functionsTimeout;
    return defaultTimeout;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request).timeout(_limitFor(request.url));

  @override
  void close() => _inner.close();
}
