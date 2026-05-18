/// Centralised runtime configuration for FeedSmart.
///
/// Override the API base URL at build time:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.35:8000
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.1.35:8000',
  );
}
