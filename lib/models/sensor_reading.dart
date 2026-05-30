class SensorReading {
  final double feedLevel;
  final double waterLevel;
  final double temperature;
  final double objectTemperature;
  final double humidity;

  /// Raw/general MQ135 air-quality indicator. Higher = worse.
  final double airQualityPpm;
  final DateTime timestamp;

  const SensorReading({
    required this.feedLevel,
    required this.waterLevel,
    required this.temperature,
    this.objectTemperature = 0,
    required this.humidity,
    required this.airQualityPpm,
    required this.timestamp,
  });
}
