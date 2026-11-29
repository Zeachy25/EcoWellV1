import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';

/// The app route for a shared-post link (`https://{share host}/post/{id}`),
/// or null for any other link.
String? postRouteFromUri(Uri uri) {
  if (uri.scheme != 'https') return null;

  final configured = Uri.tryParse(kShareBaseUrl);
  final host = configured?.host;
  if (host == null || host.isEmpty || uri.host != host) return null;

  final segments = uri.pathSegments;
  if (segments.length != 2 || segments.first != 'post') return null;

  final id = segments.last.trim();
  if (id.isEmpty) return null;
  return '/post/$id';
}

/// A shared-post route opened while signed out, waiting for sign-in.
final pendingDeepLinkProvider = NotifierProvider<PendingDeepLink, String?>(
  PendingDeepLink.new,
);

class PendingDeepLink extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? route) => state = route;

  /// Returns the waiting route (if any) and forgets it.
  String? consume() {
    final route = state;
    state = null;
    return route;
  }
}
