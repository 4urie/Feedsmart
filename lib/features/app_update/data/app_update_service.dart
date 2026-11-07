import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/app_release.dart';
import 'android_update_platform.dart';
import 'apk_downloader.dart';
import 'app_release_repository.dart';

enum UpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  permissionRequired,
  installing,
  awaitingInstaller,
  unavailable,
  failed,
}

class AppUpdateService extends ChangeNotifier {
  AppUpdateService({
    required this.repository,
    required this.platform,
    required this.downloader,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final AppReleaseRepository? repository;
  final UpdatePlatform platform;
  final ApkDownloader? downloader;
  final DateTime Function() _now;
  static const _cacheKey = 'swinesense_release_v1';
  InstalledApp? installed;
  AppRelease? release;
  UpdatePhase phase = UpdatePhase.idle;
  String? message;
  double progress = 0;
  String? _apkPath;
  Future<void>? _checking;
  DateTime? _lastCheck;
  DateTime? _lastAttempt;
  DateTime? _installerStarted;
  bool _cacheLoaded = false;
  bool _disposed = false;
  bool _polling = false;
  bool get available =>
      installed != null && (release?.isNewerThan(installed!) ?? false);
  bool get requiredUpdate =>
      installed != null && (release?.isRequiredFor(installed!) ?? false);
  bool get busy =>
      phase == UpdatePhase.checking ||
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.installing ||
      phase == UpdatePhase.awaitingInstaller;
  bool get hasDownload => _apkPath != null;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> check({bool force = false}) {
    if (_checking != null) return _checking!;
    if (busy) return Future.value();
    return _checking = _check(force).whenComplete(() => _checking = null);
  }

  Future<void> _check(bool force) async {
    if (!platform.supported) {
      phase = UpdatePhase.unavailable;
      message = 'In-app APK updates are available on Android only.';
      _emit();
      return;
    }
    phase = UpdatePhase.checking;
    message = null;
    _emit();
    try {
      installed = await platform.installedApp();
      if (!_cacheLoaded) {
        _cacheLoaded = true;
        try {
          final raw = (await SharedPreferences.getInstance()).getString(
            _cacheKey,
          );
          if (raw != null) {
            final saved = jsonDecode(raw) as Map<String, dynamic>;
            final cached = saved['release'];
            release = cached == null
                ? null
                : AppRelease.fromJson(Map<String, dynamic>.from(cached as Map));
            _lastCheck = DateTime.tryParse(saved['checked_at'] as String);
          }
        } catch (_) {
          /* Invalid cache never replaces trusted network metadata. */
        }
      }
      if (repository == null) {
        phase = UpdatePhase.unavailable;
        message =
            'Updates are unavailable because cloud services are not configured.';
        return;
      }
      // Enforce a previously detected required update even while offline.
      _emit();
      final now = _now();
      final sinceCheck = _lastCheck == null
          ? null
          : now.difference(_lastCheck!);
      final sinceAttempt = _lastAttempt == null
          ? null
          : now.difference(_lastAttempt!);
      if (!force &&
          ((sinceCheck != null &&
                  !sinceCheck.isNegative &&
                  sinceCheck < const Duration(hours: 6)) ||
              (sinceAttempt != null &&
                  !sinceAttempt.isNegative &&
                  sinceAttempt < const Duration(minutes: 1)))) {
        phase = available
            ? UpdatePhase.available
            : _lastCheck == null
            ? UpdatePhase.failed
            : UpdatePhase.current;
        if (_lastCheck == null) {
          message =
              'Could not check for updates. Check your connection and try again.';
        }
        return;
      }
      _lastAttempt = now;
      final latest = await repository!.latest();
      if (latest != null && latest.packageName != installed!.packageName) {
        throw const FormatException('Release is for another application');
      }
      if (latest?.checksum != release?.checksum) _apkPath = null;
      release = latest;
      _lastCheck = now;
      phase = available
          ? (hasDownload ? UpdatePhase.ready : UpdatePhase.available)
          : UpdatePhase.current;
      try {
        await (await SharedPreferences.getInstance()).setString(
          _cacheKey,
          jsonEncode({
            'release': release?.toJson(),
            'checked_at': now.toUtc().toIso8601String(),
          }),
        );
      } catch (_) {
        /* A cache failure does not invalidate a successful check. */
      }
    } catch (_) {
      phase = UpdatePhase.failed;
      message =
          'Could not check for updates. Check your connection and try again.';
    } finally {
      _emit();
    }
  }

  Future<void> download() async {
    if (busy || !available || repository == null || downloader == null) return;
    final target = release!;
    phase = UpdatePhase.downloading;
    progress = 0;
    message = null;
    _apkPath = null;
    _emit();
    try {
      final url = await repository!.downloadUrl(target);
      final directory = await platform.cacheDirectory();
      _apkPath = await downloader!.download(url, target, directory, (value) {
        progress = value;
        _emit();
      });
      phase = UpdatePhase.ready;
      message = 'Download verified. Tap Install Update to continue in Android.';
    } on FormatException {
      phase = UpdatePhase.failed;
      message =
          'The APK failed verification. It was not installed. Download it again.';
    } catch (_) {
      phase = UpdatePhase.failed;
      message =
          'Download interrupted or unavailable. Check your connection and free space, then retry.';
    }
    _emit();
  }

  Future<void> install() async {
    if (busy || !available || _apkPath == null || downloader == null) return;
    phase = UpdatePhase.installing;
    message = null;
    _emit();
    try {
      if (!await downloader!.verify(_apkPath!, release!)) {
        _apkPath = null;
        throw const FormatException('APK verification failed');
      }
      if (!await platform.canInstall()) {
        phase = UpdatePhase.permissionRequired;
        message =
            'Allow SwineSense to install unknown apps in Android Settings. Return here and tap Install Update again.';
      } else {
        await platform.install(_apkPath!, release!);
        _installerStarted = _now();
        phase = UpdatePhase.awaitingInstaller;
        message =
            'Complete the update in the Android installer. Your existing app data is kept during an in-place update.';
      }
    } on PlatformException catch (error) {
      phase = error.code == 'permission_denied'
          ? UpdatePhase.permissionRequired
          : UpdatePhase.failed;
      message = switch (error.code) {
        'permission_denied' =>
          'Android has not allowed installation. Open installation settings and try again.',
        'signature_mismatch' =>
          'This APK uses a different signing certificate. Contact the release administrator. Do not uninstall the app.',
        'invalid_apk' =>
          'The APK identity, build number, or checksum is invalid. Ask the release administrator to check the release.',
        _ =>
          'Android could not start installation. Check free space and device restrictions, then retry.',
      };
    } on FormatException {
      phase = UpdatePhase.failed;
      message = 'The APK failed verification. Download it again.';
    } catch (_) {
      phase = UpdatePhase.failed;
      message = 'Could not open the installer. Please retry the download.';
    }
    _emit();
  }

  Future<void> openInstallSettings() async {
    try {
      await platform.openInstallSettings();
    } catch (_) {
      message =
          'Open Android Settings > Apps > Special app access > Install unknown apps > SwineSense. Your device administrator may restrict this setting.';
      _emit();
    }
  }

  Future<void> refreshInstallationStatus() async {
    if (!platform.supported || _polling || _disposed) return;
    _polling = true;
    try {
      if (phase == UpdatePhase.permissionRequired) {
        if (await platform.canInstall()) {
          phase = UpdatePhase.ready;
          message = 'Permission granted. Tap Install Update to continue.';
          _emit();
        }
      }
      if (phase == UpdatePhase.awaitingInstaller) {
        final status = await platform.takeInstallStatus();
        if (status == 'success') {
          installed = await platform.installedApp();
          phase = available ? UpdatePhase.ready : UpdatePhase.current;
          message = available
              ? 'Reopen SwineSense after Android finishes updating.'
              : 'SwineSense is up to date.';
        } else if (status == 'cancelled' || status == 'failed') {
          phase = UpdatePhase.ready;
          message = status == 'cancelled'
              ? 'Installation was cancelled. You can try again.'
              : 'Android could not install the update. Check free space and device restrictions. Do not uninstall SwineSense.';
        } else if (_installerStarted != null &&
            _now().difference(_installerStarted!) >
                const Duration(minutes: 2)) {
          phase = UpdatePhase.ready;
          message =
              'Installation has not completed. Finish in Android or tap Install Update to retry.';
        } else {
          return;
        }
        _emit();
      }
    } catch (_) {
      /* Keep the verified download available after returning. */
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    downloader?.cancel();
    super.dispose();
  }
}
