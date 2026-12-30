/// Build-time environment configuration for Elvyntra Pace.
/// Pass values via `--dart-define=...` (zero secrets embedded in client code!).
class PaceEnv {
  PaceEnv._();

  static const apiUrl = String.fromEnvironment(
    'PACE_API_URL',
    defaultValue: 'http://localhost:4050',
  );

  /// Public OAuth 2.0 Web Client ID from Google Cloud Console (audience for idToken verification).
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');

  /// Public OAuth 2.0 iOS Client ID (optional; required only on iOS native picker).
  static const googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID', defaultValue: '');
}
