import 'package:flutter/material.dart';

class WaterTankCard extends StatelessWidget {
  const WaterTankCard({super.key, required this.level, required this.demo});

  final double? level;
  final bool demo;

  @override
  Widget build(BuildContext context) {
    final value = level?.clamp(0.0, 100.0).toDouble();
    final color = value != null && value < 25
        ? Colors.orange.shade700
        : Colors.blue.shade600;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Semantics(
              label: value == null
                  ? 'Water level unavailable'
                  : 'Water tank ${value.toStringAsFixed(0)} percent full',
              child: Container(
                width: 72,
                height: 100,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.08),
                  border: Border.all(color: color, width: 3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    widthFactor: 1,
                    heightFactor: (value ?? 0) / 100,
                    child: ColoredBox(color: color.withValues(alpha: 0.65)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    demo ? 'Shared water (demo)' : 'Shared water container',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    value == null
                        ? 'Unavailable'
                        : '${value.toStringAsFixed(0)}%',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    value == null
                        ? 'Waiting for a calibrated sensor'
                        : 'Estimated ${(value * 0.6).toStringAsFixed(1)} / 60 L',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
