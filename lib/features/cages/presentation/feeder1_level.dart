import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/feed_weight.dart';
import '../../iot/iot_providers.dart';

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
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(feedCurrentProvider);
    final weight = currentFeeder1Weight(state.valueOrNull, DateTime.now());
    final fraction = weight == null
        ? null
        : (weight / feeder1FeedCapacityKg).clamp(0.0, 1.0).toDouble();
    final theme = Theme.of(context);
    final color = fraction == null
        ? theme.colorScheme.onSurfaceVariant
        : fraction < 0.25 || weight! > feeder1FeedCapacityKg
        ? Colors.orange.shade800
        : Colors.green.shade700;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Feeder 1 feed level', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            if (fraction == null)
              Text(
                state.isLoading
                    ? 'Checking feed level...'
                    : 'Feed level unavailable',
              )
            else ...[
              Text(
                '${weight!.toStringAsFixed(2)} / 9 kg  (${(fraction * 100).toStringAsFixed(0)}%)',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: fraction, color: color),
              if (weight > feeder1FeedCapacityKg)
                const Text('Reading exceeds the 9 kg capacity.'),
            ],
          ],
        ),
      ),
    );
  }
}
