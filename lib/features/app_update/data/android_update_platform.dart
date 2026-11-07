import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../domain/app_release.dart';

abstract interface class UpdatePlatform {
  bool get supported;
  Future<InstalledApp> installedApp();
  Future<String> cacheDirectory();
  Future<bool> canInstall();
  Future<void> openInstallSettings();
  Future<void> install(String path, AppRelease release);
  Future<String?> takeInstallStatus();
}

/// Uses Android's PackageInstaller SDK through a narrow platform channel.
class AndroidUpdatePlatform implements UpdatePlatform {
  static const _channel = MethodChannel('swinesense/app_update');
  @override
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<InstalledApp> installedApp() async {
    final data = (await _channel.invokeMapMethod<String, dynamic>(
      'installedApp',
    ))!;
    return InstalledApp(
      version: data['version'] as String,
      build: (data['build'] as num).toInt(),
      packageName: data['packageName'] as String,
    );
  }

  @override
  Future<String> cacheDirectory() async =>
      (await _channel.invokeMethod<String>('cacheDirectory'))!;
  @override
  Future<bool> canInstall() async =>
      (await _channel.invokeMethod<bool>('canInstall'))!;
  @override
  Future<void> openInstallSettings() =>
      _channel.invokeMethod('openInstallSettings');
  @override
  Future<void> install(String path, AppRelease release) =>
      _channel.invokeMethod('install', {
        'path': path,
        'sha256': release.checksum,
        'versionCode': release.build,
        'sizeBytes': release.size,
      });
  @override
  Future<String?> takeInstallStatus() =>
      _channel.invokeMethod<String>('takeInstallStatus');
}
