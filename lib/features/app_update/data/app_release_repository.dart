import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/app_release.dart';

abstract interface class AppReleaseRepository {
  Future<AppRelease?> latest();
  Future<Uri> downloadUrl(AppRelease release);
}

class SupabaseAppReleaseRepository implements AppReleaseRepository {
  SupabaseAppReleaseRepository(this.client, this.projectUrl);
  final SupabaseClient client;
  final Uri projectUrl;

  @override
  Future<AppRelease?> latest() async {
    final rows = await client
        .from('app_versions')
        .select()
        .eq('platform', 'android')
        .eq('is_active', true)
        .order('version_code', ascending: false)
        .limit(1)
        .timeout(const Duration(seconds: 15));
    return rows.isEmpty ? null : AppRelease.fromJson(rows.single);
  }

  @override
  Future<Uri> downloadUrl(AppRelease release) async {
    final url = Uri.parse(
      await client.storage
          .from('app-releases')
          .createSignedUrl(release.path, 3600)
          .timeout(const Duration(seconds: 15)),
    );
    if (url.scheme != 'https' ||
        url.origin != projectUrl.origin ||
        url.userInfo.isNotEmpty) {
      throw const FormatException('Untrusted release URL');
    }
    return url;
  }
}
