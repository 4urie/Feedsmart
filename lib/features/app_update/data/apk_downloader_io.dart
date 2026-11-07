import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../domain/app_release.dart';
import 'apk_downloader.dart';

ApkDownloader createApkDownloader() => StreamingApkDownloader();

class StreamingApkDownloader implements ApkDownloader {
  StreamingApkDownloader({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;
  final http.Client Function() _clientFactory;
  http.Client? _client;
  bool _cancelled = false;

  @override
  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  @override
  Future<bool> verify(String path, AppRelease release) async {
    final file = File(path);
    return await file.exists() &&
        await file.length() == release.size &&
        (await sha256.bind(file.openRead()).first).toString() ==
            release.checksum;
  }

  @override
  Future<String> download(
    Uri url,
    AppRelease release,
    String directory,
    void Function(double) onProgress,
  ) async {
    if (_client != null) throw StateError('A download is already running');
    if (url.scheme != 'https') throw const FormatException('HTTPS is required');
    _cancelled = false;
    final folder = await Directory(directory).create(recursive: true);
    final target = File(
      '${folder.path}${Platform.pathSeparator}${release.build}-${release.checksum}.apk',
    );
    // Only this updater's dedicated cache directory is supplied by Android.
    await for (final entry in folder.list()) {
      if (entry is File &&
          entry.path != target.path &&
          (entry.path.endsWith('.apk') || entry.path.endsWith('.part'))) {
        await entry.delete();
      }
    }
    if (await verify(target.path, release)) {
      onProgress(1);
      return target.path;
    }
    if (await target.exists()) await target.delete();
    final partial = File('${target.path}.part');
    final client = _clientFactory();
    _client = client;
    RandomAccessFile? output;
    try {
      final response = await client
          .send(http.Request('GET', url)..followRedirects = false)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 ||
          (response.contentLength != null &&
              response.contentLength != release.size)) {
        throw const HttpException('The release could not be downloaded');
      }
      output = await partial.open(mode: FileMode.write);
      var received = 0;
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (_cancelled) throw const HttpException('Download cancelled');
        received += chunk.length;
        if (received > release.size) {
          throw const FormatException('APK size mismatch');
        }
        await output.writeFrom(chunk);
        onProgress(received / release.size);
      }
      await output.close();
      output = null;
      if (_cancelled) throw const HttpException('Download cancelled');
      if (!await verify(partial.path, release)) {
        throw const FormatException('APK checksum or size mismatch');
      }
      await partial.rename(target.path);
      return target.path;
    } finally {
      await output?.close();
      client.close();
      _client = null;
      if (await partial.exists()) await partial.delete();
    }
  }
}
