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

  static AnalysisResult analyze(SensorReading r, {bool includeWater = true}) {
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

    if (includeWater && r.waterLevel < 10) {
      condition = PenCondition.depleted;
      reasons.add('Water critically low (${r.waterLevel.toStringAsFixed(0)}%)');
    } else if (includeWater && r.waterLevel < 25) {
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

    // Cooling need: heat-stress envelope for swine.
    final cooling = r.temperature > 30;

    if (reasons.isEmpty) {
      reasons.add(
        includeWater
            ? 'All readings within safe range'
            : 'Available readings within safe range; water level unavailable',
      );
    }
    return AnalysisResult(
      condition: condition,
      coolingNeeded: cooling,
      reasons: reasons,
    );
  }
}
