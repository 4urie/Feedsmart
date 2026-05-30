import 'sensor_reading.dart';

enum PenCondition { normal, warning, depleted }

extension PenConditionLabel on PenCondition {
  String get label {
    switch (this) {
      case PenCondition.normal:
        return 'Normal';
      case PenCondition.warning:
        return 'Warning';
      case PenCondition.depleted:
        return 'Depleted';
    }
  }
}

/// Result of analyzing a [SensorReading] against species-specific thresholds.
/// Thresholds below are mocked values typical for swine pens.
class AnalysisResult {
  final PenCondition condition;
  final bool coolingNeeded;
  final List<String> reasons;

  const AnalysisResult({
    required this.condition,
    required this.coolingNeeded,
    required this.reasons,
  });

  static AnalysisResult analyze(SensorReading r) {
    final reasons = <String>[];
    var condition = PenCondition.normal;

    // Feed / water depletion (real resource shortage).
    if (r.feedLevel < 10) {
      condition = PenCondition.depleted;
      reasons.add('Feed critically low (${r.feedLevel.toStringAsFixed(0)}%)');
    } else if (r.feedLevel < 25) {
      if (condition == PenCondition.normal) condition = PenCondition.warning;
      reasons.add('Feed running low (${r.feedLevel.toStringAsFixed(0)}%)');
    }

    if (r.waterLevel < 10) {
      condition = PenCondition.depleted;
      reasons.add('Water critically low (${r.waterLevel.toStringAsFixed(0)}%)');
    } else if (r.waterLevel < 25) {
      if (condition == PenCondition.normal) condition = PenCondition.warning;
      reasons.add('Water running low (${r.waterLevel.toStringAsFixed(0)}%)');
    }

    // Ambient hazards.
    if (r.temperature > 34) {
      if (condition != PenCondition.depleted) {
        condition = PenCondition.warning;
      }
      reasons.add('High temperature (${r.temperature.toStringAsFixed(1)}°C)');
    }

    if (r.humidity > 85) {
      if (condition != PenCondition.depleted) {
        condition = PenCondition.warning;
      }
      reasons.add('High humidity (${r.humidity.toStringAsFixed(0)}%)');
    }

    if (r.airQualityPpm > 200) {
      condition = PenCondition.depleted;
      reasons.add('Poor air quality (${r.airQualityPpm.toStringAsFixed(0)})');
    } else if (r.airQualityPpm > 100) {
      if (condition == PenCondition.normal) condition = PenCondition.warning;
      reasons.add(
        'Air quality warning (${r.airQualityPpm.toStringAsFixed(0)})',
      );
    }

    // Cooling need: heat-stress envelope for swine.
    final cooling =
        r.temperature > 30 || (r.temperature > 28 && r.humidity > 75);

    if (reasons.isEmpty) reasons.add('All readings within safe range');
    return AnalysisResult(
      condition: condition,
      coolingNeeded: cooling,
      reasons: reasons,
    );
  }
}
