class FarmTemperature {
  final double ambientC;
  final double objectC;
  final DateTime? timestamp;

  const FarmTemperature({
    required this.ambientC,
    required this.objectC,
    this.timestamp,
  });
}
