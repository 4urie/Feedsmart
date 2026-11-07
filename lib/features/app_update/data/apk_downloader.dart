import '../domain/app_release.dart';

abstract interface class ApkDownloader {
  Future<String> download(
    Uri url,
    AppRelease release,
    String directory,
    void Function(double) onProgress,
  );
  Future<bool> verify(String path, AppRelease release);
  void cancel();
}
