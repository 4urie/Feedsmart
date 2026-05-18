import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const _dartDefineUrl = String.fromEnvironment('SUPABASE_URL');
  static const _dartDefineAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  static String get url => _dartDefineUrl.isNotEmpty
      ? _dartDefineUrl
      : dotenv.maybeGet('SUPABASE_URL', fallback: '') ?? '';

  static String get anonKey => _dartDefineAnonKey.isNotEmpty
      ? _dartDefineAnonKey
      : dotenv.maybeGet('SUPABASE_ANON_KEY', fallback: '') ?? '';

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  static SupabaseClient? get client =>
      isConfigured ? Supabase.instance.client : null;

  static Future<void> initialize() async {
    await dotenv.load(isOptional: true);

    if (!isConfigured) return;

    await Supabase.initialize(
      url: url,
      anonKey: anonKey,
    );
  }
}
