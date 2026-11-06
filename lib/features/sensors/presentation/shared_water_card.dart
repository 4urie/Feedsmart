import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../iot/iot_providers.dart';

class SharedWaterCard extends ConsumerWidget {
  const SharedWaterCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final water = ref.watch(sharedWaterLevelProvider);
    final demo = ref.watch(sharedWaterDemoModeProvider);
    final level = water.valueOrNull;
    final status = water.isLoading
        ? 'Checking…'
        : water.hasError || level == null
        ? ref.watch(sharedWaterMessageProvider).title
        : '${level.toStringAsFixed(0)}%${demo ? ' (demo)' : ''}';
    return Card(
      child: ListTile(
        leading: const FarmArt(FarmAsset.waterContainer, width: 48, height: 56),
        title: const Text('Shared water container'),
        subtitle: Text(
          'One container supplies all cages. Per-cage water use is not measured.\n$status',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/app/sensors/water'),
      ),
    );
  }
}
