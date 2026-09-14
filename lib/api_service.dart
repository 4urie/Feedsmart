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

  static Future<void> configureWifi({
    required String ssid,
    required String password,
    required bool phoneHotspot,
  }) async {
    final uri = Uri.parse('$esp32SetupBaseUrl/wifi');
    try {
      final response = await http
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {
              'ssid': ssid,
              'password': password,
              'mode': phoneHotspot ? 'phone_hotspot' : 'farm_wifi',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode} from $uri');
      }
    } on TimeoutException {
      throw Exception(
        'Timed out waiting for the ESP32. It may have saved the new WiFi and restarted.',
      );
    } on SocketException catch (e) {
      throw Exception('Cannot reach ESP32 setup endpoint (${e.message})');
    } on HttpException catch (e) {
      throw Exception('HTTP error from ESP32 setup endpoint (${e.message})');
    } on FormatException catch (e) {
      throw Exception(
        'Invalid response from ESP32 setup endpoint (${e.message})',
      );
    }
  }

}
