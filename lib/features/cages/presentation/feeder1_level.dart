import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/feed_weight.dart';
import '../../iot/iot_providers.dart';
import '../../feeding/domain/feeder_target.dart';
import '../../../shared/widgets/feeder_level_visual.dart';

/// A current reading is never inferred from the demo sensor stream.
double? currentFeeder1Weight(FeedWeight? reading, DateTime now) {
  final timestamp = reading?.timestamp;
  final weight = reading?.weightKg;
  if (timestamp == null ||
      now.difference(timestamp).abs() > const Duration(seconds: 60) ||
      weight == null ||
      !weight.isFinite ||
      weight < 0) {
    return null;
  }
  return weight;
}

class Feeder1LevelCard extends ConsumerWidget {
  const Feeder1LevelCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      const FeederLevelCard(target: FeederTarget(1, 'feeder1', 'esp32_1'));
}

class FeederLevelCard extends ConsumerWidget {
  final FeederTarget target;
  const FeederLevelCard({super.key, required this.target});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(feederWeightProvider(target.number));
    final offline = ref.watch(feederLevelOfflineProvider(target.number));
    final weight = offline
        ? null
        : currentFeeder1Weight(state.valueOrNull, DateTime.now());
    final capacity = target.feedCapacityKg;
    final fraction = weight == null
        ? null
        : (weight / capacity).clamp(0.0, 1.0).toDouble();
    final theme = Theme.of(context);
    final color = fraction == null
        ? theme.colorScheme.onSurfaceVariant
        : fraction < 0.25 || weight! > capacity
        ? Colors.orange.shade800
        : Colors.green.shade700;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${target.label} feed level',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Center(
              child: FeederLevelVisual(fraction: fraction, offline: offline),
            ),
            const SizedBox(height: 12),
            if (fraction == null)
              Text(
                offline
                    ? 'Device offline'
                    : state.isLoading
                    ? 'Checking feed level...'
                    : 'Feed level unavailable',
              )
            else ...[
              Text(
                '${weight!.toStringAsFixed(2)} / ${capacity.toStringAsFixed(0)} kg  (${(fraction * 100).toStringAsFixed(0)}%)',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (weight > capacity)
                Text(
                  'Reading exceeds the ${capacity.toStringAsFixed(0)} kg capacity.',
                ),
            ],
            if (offline)
              const Text('Check the device power and Wi-Fi connection.'),
            if (!offline &&
                fraction == null &&
                !state.isLoading &&
                target.usesManagedScale)
              const Text('Requires a calibrated hopper scale.'),
          ],
        ),
      ),
    );
  }
}
