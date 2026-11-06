import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../iot/iot_providers.dart';
import 'water_tank_card.dart';

class WaterSensorScreen extends ConsumerWidget {
  const WaterSensorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final water = ref.watch(sharedWaterLevelProvider);
    final demo = ref.watch(sharedWaterDemoModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Shared Water Container')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          WaterTankCard(
            level: water.valueOrNull,
            demo: demo,
            loading: water.isLoading,
            message: water.valueOrNull == null
                ? ref.watch(sharedWaterMessageProvider)
                : SharedWaterMessage.noReading,
          ),
          const SizedBox(height: 12),
          const Text(
            'One 60 L container supplies all cages. Volume is estimated from the water level and assumes a constant container cross-section.',
          ),
        ],
      ),
    );
  }
}
