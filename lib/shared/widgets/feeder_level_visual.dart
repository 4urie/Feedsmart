import 'package:flutter/material.dart';

class FeederLevelVisual extends StatelessWidget {
  const FeederLevelVisual({
    super.key,
    required this.fraction,
    this.offline = false,
  });

  final double? fraction;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final reading = fraction;
    final level = offline || reading == null || !reading.isFinite
        ? null
        : reading.clamp(0.0, 1.0).toDouble();
    final colors = Theme.of(context).colorScheme;
    if (level == null) {
      return Semantics(
        label: offline ? 'Device offline' : 'Feed level unavailable',
        child: Container(
          height: 12,
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      );
    }
    final color = level < 0.10
        ? colors.error
        : level < 0.25
        ? Colors.orange.shade800
        : Colors.green.shade700;
    return LinearProgressIndicator(
      value: level,
      color: color,
      backgroundColor: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
      minHeight: 12,
      semanticsLabel: 'Feeder feed level',
    );
  }
}
