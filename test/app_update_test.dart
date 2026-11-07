import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:feedsmart/app/app_router.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/app_update/data/android_update_platform.dart';
import 'package:feedsmart/features/app_update/data/apk_downloader.dart';
import 'package:feedsmart/features/app_update/data/apk_downloader_io.dart';
import 'package:feedsmart/features/app_update/data/app_release_repository.dart';
import 'package:feedsmart/features/app_update/data/app_update_providers.dart';
import 'package:feedsmart/features/app_update/data/app_update_service.dart';
import 'package:feedsmart/features/app_update/domain/app_release.dart';
import 'package:feedsmart/features/app_update/presentation/app_update_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppRelease release({
  int build = 2,
  bool mandatory = false,
  int minimum = 1,
  List<int> bytes = const [1, 2, 3, 4],
}) => AppRelease.fromJson({
  'version_name': '1.0.$build',
  'version_code': build,
  'minimum_supported_version_code': mandatory ? build : minimum,
  'is_mandatory': mandatory,
  'package_name': 'com.example.feedsmart',
  'storage_path': 'android/$build/swinesense-$build.apk',
  'sha256': sha256.convert(bytes).toString(),
  'size_bytes': bytes.length,
  'release_notes': 'Farm monitoring improvements.',
});

class FakePlatform implements UpdatePlatform {
  @override
  bool supported = true;
  bool permission = true;
  int installs = 0;
  int settingsOpened = 0;
  String? status;
  @override
  Future<InstalledApp> installedApp() async => const InstalledApp(
    version: '1.0.0',
    build: 1,
    packageName: 'com.example.feedsmart',
  );
  @override
  Future<String> cacheDirectory() async => 'test-cache';
  @override
  Future<bool> canInstall() async => permission;
  @override
  Future<void> openInstallSettings() async {
    settingsOpened++;
  }

  @override
  Future<void> install(String path, AppRelease release) async {
    installs++;
  }

  @override
  Future<String?> takeInstallStatus() async => status;
}

class FakeReleases implements AppReleaseRepository {
  AppRelease? value = release();
  Object? error;
  int calls = 0;
  Completer<void>? barrier;
  @override
  Future<AppRelease?> latest() async {
    calls++;
    await barrier?.future;
    if (error != null) throw error!;
    return value;
  }

  @override
  Future<Uri> downloadUrl(AppRelease release) async =>
      Uri.parse('https://example.invalid/test.apk');
}

class FakeDownload implements ApkDownloader {
  bool valid = true;
  Object? error;
  @override
  void cancel() {}
  @override
  Future<bool> verify(String path, AppRelease release) async => valid;
  @override
  Future<String> download(
    Uri url,
    AppRelease release,
    String directory,
    void Function(double) onProgress,
  ) async {
    onProgress(.5);
    if (error != null) throw error!;
    onProgress(1);
    return 'verified.apk';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePlatform platform;
  late FakeReleases repository;
  late FakeDownload downloader;
  late AppUpdateService service;
  var providerOwnsService = false;
  setUp(() {
    providerOwnsService = false;
    SharedPreferences.setMockInitialValues({});
    platform = FakePlatform();
    repository = FakeReleases();
    downloader = FakeDownload();
    service = AppUpdateService(
      repository: repository,
      platform: platform,
      downloader: downloader,
    );
  });
  tearDown(() {
    if (!providerOwnsService) service.dispose();
  });

  test(
    'equal or older version codes are up to date; no release is also valid',
    () async {
      repository.value = release(build: 1);
      await service.check();
      expect(service.available, isFalse);
      expect(service.phase, UpdatePhase.current);
      repository.value = null;
      await service.check(force: true);
      expect(service.phase, UpdatePhase.current);
    },
  );
  test(
    'build number determines availability; automatic checks are cached and manual checks bypass cache',
    () async {
      await service.check();
      expect(service.available, isTrue);
      await service.check();
      expect(repository.calls, 1);
      await service.check(force: true);
      expect(repository.calls, 2);
    },
  );
  test('concurrent manual checks share one network request', () async {
    repository.barrier = Completer();
    final first = service.check(force: true);
    final second = service.check(force: true);
    repository.barrier!.complete();
    await Future.wait([first, second]);
    expect(repository.calls, 1);
  });
  test(
    'mandatory release remains enforced on network failure and after restart',
    () async {
      repository.value = release(mandatory: true);
      await service.check();
      repository.error = const SocketException('offline');
      await service.check(force: true);
      expect(service.requiredUpdate, isTrue);
      final restarted = AppUpdateService(
        repository: repository,
        platform: platform,
        downloader: downloader,
      );
      await restarted.check(force: true);
      expect(restarted.requiredUpdate, isTrue);
      restarted.dispose();
    },
  );
  test(
    'minimum supported code retains mandatory floor on a later optional release',
    () async {
      repository.value = release(build: 3, minimum: 2);
      await service.check();
      expect(service.requiredUpdate, isTrue);
    },
  );
  test(
    'offline check never reports up to date without a successful result',
    () async {
      repository.error = const SocketException('offline');
      await service.check();
      expect(service.phase, UpdatePhase.failed);
      await service.check();
      expect(service.phase, UpdatePhase.failed);
      expect(service.requiredUpdate, isFalse);
    },
  );
  test(
    'download success exposes verified install action; denied permission never invokes installer',
    () async {
      await service.check();
      await service.download();
      expect(service.progress, 1);
      expect(service.hasDownload, isTrue);
      platform.permission = false;
      await service.install();
      expect(service.phase, UpdatePhase.permissionRequired);
      expect(platform.installs, 0);
      await service.openInstallSettings();
      expect(platform.settingsOpened, 1);
      await service.refreshInstallationStatus();
      expect(service.phase, UpdatePhase.permissionRequired);
      platform.permission = true;
      await service.refreshInstallationStatus();
      expect(service.phase, UpdatePhase.ready);
      await service.install();
      expect(platform.installs, 1);
      platform.status = 'cancelled';
      await service.refreshInstallationStatus();
      expect(service.phase, UpdatePhase.ready);
    },
  );
  test(
    'failed download has no installable APK and retries successfully',
    () async {
      await service.check();
      downloader.error = const SocketException('interrupted');
      await service.download();
      expect(service.hasDownload, isFalse);
      expect(service.phase, UpdatePhase.failed);
      downloader.error = null;
      await service.download();
      expect(service.phase, UpdatePhase.ready);
    },
  );
  test('a file changed after download cannot reach the installer', () async {
    await service.check();
    await service.download();
    downloader.valid = false;
    await service.install();
    expect(service.hasDownload, isFalse);
    expect(platform.installs, 0);
  });

  group('real streaming downloader with mocked HTTP', () {
    late Directory temp;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('swinesense-update-test-');
    });
    tearDown(() async {
      await temp.delete(recursive: true);
    });
    test(
      'writes exact bytes, verifies checksum and reuses verified cache',
      () async {
        var requests = 0;
        final loader = StreamingApkDownloader(
          clientFactory: () => MockClient((request) async {
            requests++;
            return http.Response.bytes([1, 2, 3, 4], 200);
          }),
        );
        final values = <double>[];
        final url = Uri.parse('https://example.invalid/a.apk');
        final path = await loader.download(
          url,
          release(),
          temp.path,
          values.add,
        );
        expect(await File(path).readAsBytes(), [1, 2, 3, 4]);
        expect(values.last, 1);
        await loader.download(url, release(), temp.path, (_) {});
        expect(requests, 1);
      },
    );
    test('wrong checksum removes partial file', () async {
      final loader = StreamingApkDownloader(
        clientFactory: () =>
            MockClient((_) async => http.Response.bytes([9, 9, 9, 9], 200)),
      );
      await expectLater(
        loader.download(
          Uri.parse('https://example.invalid/a.apk'),
          release(),
          temp.path,
          (_) {},
        ),
        throwsFormatException,
      );
      expect(await temp.list().toList(), isEmpty);
    });
    test('interrupted stream removes partial file and can retry', () async {
      var fail = true;
      final loader = StreamingApkDownloader(
        clientFactory: () => MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            fail
                ? (Stream<List<int>>.value([1, 2]).asyncExpand((chunk) async* {
                    yield chunk;
                    throw const SocketException('connection lost');
                  }))
                : Stream.value([1, 2, 3, 4]),
            200,
          ),
        ),
      );
      final url = Uri.parse('https://example.invalid/a.apk');
      await expectLater(
        loader.download(url, release(), temp.path, (_) {}),
        throwsA(isA<SocketException>()),
      );
      expect(await temp.list().toList(), isEmpty);
      fail = false;
      final path = await loader.download(url, release(), temp.path, (_) {});
      expect(await loader.verify(path, release()), isTrue);
    });
    test('rejects redirects and unexpected size', () async {
      for (final response in [
        http.Response('', 302),
        http.Response('too large', 200),
      ]) {
        final loader = StreamingApkDownloader(
          clientFactory: () => MockClient((_) async => response),
        );
        await expectLater(
          loader.download(
            Uri.parse('https://example.invalid/a.apk'),
            release(),
            temp.path,
            (_) {},
          ),
          throwsA(isA<HttpException>()),
        );
        expect(await temp.list().toList(), isEmpty);
      }
    });
  });

  testWidgets(
    'mandatory update blocks routing and back, and fits a narrow screen',
    (tester) async {
      repository.value = release(mandatory: true);
      await service.check();
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(
        overrides: [appUpdateProvider.overrideWith((ref) => service)],
      );
      providerOwnsService = true;
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
      router.go('/login');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/update');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdateScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      container.dispose();
    },
  );
}
