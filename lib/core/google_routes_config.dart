/// Google Routes API key for in-app directions.
///
/// Google Cloud console (EcoWell project) > APIs & Services > Credentials >
/// the "EcoWell Routes" key. Restrict it to the Routes API only and set a low
/// daily quota so it stays inside the free monthly amount.
///
/// Leave the placeholder to use openrouteservice only. When Google fails (no
/// key, quota, network), directions fall back to openrouteservice.
/// Do not publish the real key on a public GitHub repository.
class GoogleRoutesConfig {
  static const apiKey = 'YOUR_GOOGLE_ROUTES_KEY';

  static bool get isSet => apiKey.isNotEmpty && !apiKey.startsWith('YOUR_');
}
