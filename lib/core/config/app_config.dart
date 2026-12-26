/// Build-time configuration, passed with `--dart-define-from-file=env/prod.json`.
///
/// Only the public anon key is ever shipped in the app. The service-role key
/// lives in the `admin-users` Edge Function and must never be put here.
class AppConfig {
  const AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Usernames are mapped to `username@<loginDomain>` Supabase Auth emails.
  /// Must match OUTIFOR_LOGIN_DOMAIN in the Edge Function.
  static const loginDomain = String.fromEnvironment('LOGIN_DOMAIN', defaultValue: 'outifor.local');

  /// Raster tile server. OpenStreetMap by default; for heavy use, point this
  /// at a commercial provider (MapTiler, Stadia, Mapbox) with its key.
  static const tileUrlTemplate = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  static const tileAttribution = String.fromEnvironment(
    'MAP_TILE_ATTRIBUTION',
    defaultValue: '© OpenStreetMap contributors',
  );

  /// Address search (Nominatim-compatible API).
  static const geocodingUrl = String.fromEnvironment(
    'GEOCODING_URL',
    defaultValue: 'https://nominatim.openstreetmap.org',
  );

  /// Country filter for address search (ISO 3166-1 alpha-2, comma separated).
  static const geocodingCountries = String.fromEnvironment('GEOCODING_COUNTRIES', defaultValue: 'dz');

  static const userAgentPackage = 'dz.outifor.outifor';

  /// Where releases are published, and the build this APK was cut as. CI
  /// passes the number; a local build leaves it 0, which turns update checks
  /// off rather than nagging about a version that cannot be compared.
  /// Road routing for the in-app route line. A public OSRM instance: no key,
  /// no account, best effort. Point it elsewhere with --dart-define if the
  /// shared server is ever too slow.
  static const routingBaseUrl = String.fromEnvironment(
    'ROUTING_BASE_URL',
    defaultValue: 'https://router.project-osrm.org',
  );

  static const updateRepo = 'ya3in3335/Of';
  static const buildNumber = int.fromEnvironment('BUILD_NUMBER');

  /// Where Supabase sends the browser back after a Google sign-in. It must be
  /// listed in Authentication → URL Configuration → Redirect URLs, and it
  /// matches the intent-filter in AndroidManifest.xml.
  static const oauthRedirect = String.fromEnvironment(
    'OAUTH_REDIRECT',
    defaultValue: 'dz.outifor://login-callback',
  );

  /// Google sign-in is only offered when the project has the provider set up.
  static const googleSignIn = bool.fromEnvironment('GOOGLE_SIGN_IN', defaultValue: true);

  /// The Google *Web* client of this Supabase project. Android asks for it as
  /// the "server client id": it is what makes Google mint an ID token that
  /// Supabase will accept. Not a secret — it travels in every OAuth URL.
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '910065435354-q4nnvol0rjlsmr2mjp6vmrv59ocl92kn.apps.googleusercontent.com',
  );

  /// Demo build: in-memory backend with sample data, clearly labelled in
  /// the UI. Enabled only with --dart-define=DEMO_MODE=true; never in production.
  static const demoMode = bool.fromEnvironment('DEMO_MODE');

  static bool get isConfigured => supabaseUrl.startsWith('https://') && supabaseAnonKey.length > 20;
}
