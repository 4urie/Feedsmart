import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/supabase_config.dart';
import 'android_update_platform.dart';
import 'apk_downloader_stub.dart' if (dart.library.io) 'apk_downloader_io.dart';
import 'app_release_repository.dart';
import 'app_update_service.dart';

final appUpdateProvider = ChangeNotifierProvider<AppUpdateService>((ref) {
  final platform = AndroidUpdatePlatform();
  final client = SupabaseConfig.client;
  return AppUpdateService(
    platform: platform,
    repository: client == null
        ? null
        : SupabaseAppReleaseRepository(client, Uri.parse(SupabaseConfig.url)),
    downloader: platform.supported ? createApkDownloader() : null,
  );
});
