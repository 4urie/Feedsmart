import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'core/config/app_config.dart';

class TempData {
  final double temp;
  final double ambientTemp;
  final double objectTemp;
  final double weight;
  final String uid;

  const TempData({
    required this.temp,
    required this.ambientTemp,
    required this.objectTemp,
    required this.weight,
    required this.uid,
  });

  factory TempData.fromJson(Map<String, dynamic> json) {
    final ambient = _toDouble(json['ambient'] ?? json['temp']);
    final object = _toDouble(json['object'] ?? json['temp']);
    final temp = _toDouble(json['temp'] ?? json['ambient'] ?? json['object']);
    return TempData(
      temp: temp,
      ambientTemp: ambient == 0 ? temp : ambient,
      objectTemp: object == 0 ? temp : object,
      weight: _toDouble(json['weight']),
      uid: (json['uid'] ?? '').toString(),
    );
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      final normalized = value.trim().replaceAll(',', '.');
      return double.tryParse(normalized) ?? 0;
    }
    return 0;
  }
}

class ApiService {
  static String get _baseUrl => AppConfig.apiBaseUrl;
  static String get baseUrl => _baseUrl;
  static const String esp32SetupBaseUrl = 'http://192.168.4.1';

  static Future<TempData> fetchTemp() async {
    final uri = Uri.parse('$_baseUrl/data');
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode} from $uri');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('Invalid JSON object from $uri');
      }

      return TempData.fromJson(decoded);
    } on SocketException catch (e) {
      throw Exception('Cannot reach $_baseUrl (${e.message})');
    } on HttpException catch (e) {
      throw Exception('HTTP error from $_baseUrl (${e.message})');
    } on FormatException catch (e) {
      throw Exception('Invalid JSON from $_baseUrl (${e.message})');
    }
  }

  /// Verify the setup portal identity before sending network credentials.
  static Future<void> configureWifi({
    required int feederNumber,
    required String ssid,
    required String password,
    http.Client? client,
    String baseUrl = esp32SetupBaseUrl,
  }) async {
    final ownsClient = client == null;
    final requestClient = client ?? http.Client();
    try {
      final info = await requestClient
          .get(Uri.parse('$baseUrl/info'))
          .timeout(const Duration(seconds: 8));
      if (info.statusCode != 200) {
        throw const FormatException(
          'The feeder setup portal did not identify itself.',
        );
      }
      final identity = jsonDecode(info.body);
      if (identity is! Map ||
          identity['protocol'] != 1 ||
          identity['feeder'] != feederNumber) {
        throw FormatException(
          'Connected to the wrong feeder. Join SwineSense-Feeder-$feederNumber.',
        );
      }
      final response = await requestClient
          .post(
            Uri.parse('$baseUrl/wifi'),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'ssid': ssid, 'password': password},
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 422) {
        throw const FormatException(
          'The feeder could not join that network. Check its name, password and 2.4 GHz signal; the previous settings were kept.',
        );
      }
      if (response.statusCode != 200) {
        throw FormatException(
          'The feeder could not save the settings (HTTP ${response.statusCode}).',
        );
      }
      final result = jsonDecode(response.body);
      if (result is! Map || result['saved'] != true) {
        throw const FormatException(
          'The feeder did not confirm the settings were saved.',
        );
      }
    } on TimeoutException {
      throw const FormatException(
        'No confirmation from the feeder. Check its connection and retry; then check its status in the app.',
      );
    } on SocketException {
      throw const FormatException(
        'Cannot reach the feeder. Connect this phone to its setup WiFi and stay connected even if Android says there is no internet.',
      );
    } finally {
      if (ownsClient) requestClient.close();
    }
  }
}
