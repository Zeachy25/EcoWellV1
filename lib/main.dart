import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'core/deep_links.dart';
import 'core/network/timeout_client.dart';
import 'core/router.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseKey, // sb_publishable_...
    httpClient: TimeoutClient(),
  );
  // Created here (not by ProviderScope) so the link listener below can use
  // the same providers as the widgets.
  final container = ProviderContainer();
  await _startLinkListener(container);
  runApp(
    UncontrolledProviderScope(container: container, child: const EcoWellApp()),
  );
}

/// Shared-post links: opened at once when signed in, otherwise kept until
/// the user logs in (see GoRouterRefreshStream and the splash screen).
Future<void> _startLinkListener(ProviderContainer container) async {
  final links = AppLinks();
  final pending = container.read(pendingDeepLinkProvider.notifier);
  final initial = await links.getInitialLink();
  if (initial != null) {
    pending.set(postRouteFromUri(initial));
  }
  links.uriLinkStream.listen((uri) {
    final route = postRouteFromUri(uri);
    if (route == null) return;
    final router = container.read(routerProvider);
    if (supabase.auth.currentSession != null) {
      router.go(route);
    } else {
      pending.set(route);
      router.go('/login');
    }
  });
}

class EcoWellApp extends ConsumerWidget {
  const EcoWellApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'EcoWell',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
