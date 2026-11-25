import '../../../core/supabase_config.dart';
import '../../cages/presentation/feeder1_level.dart';
import '../../feeding/domain/feeder_target.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/status_badge.dart';

class SensorsHubScreen extends ConsumerWidget {
  const SensorsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensorAsync = ref.watch(sensorReadingProvider);
    final water = ref.watch(sharedWaterLevelProvider).valueOrNull;
    final waterDemo = ref.watch(sharedWaterDemoModeProvider);
    final waterMessage = water == null
        ? ref.watch(sharedWaterMessageProvider)
        : SharedWaterMessage.noReading;
    final farmTempAsync = ref.watch(farmTemperatureProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Sensor Monitoring')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (reading) {
          final ambientTemp =
              farmTempAsync.value?.ambientC ??
              (SupabaseConfig.isConfigured ? null : reading.temperature);
          final critical = ambientTemp != null && ambientTemp >= 38;
          final coolingNeeded = ambientTemp != null && ambientTemp >= 34;
          final warm =
              ambientTemp != null && ambientTemp >= 30 && ambientTemp < 34;
          return LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 420;

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Farm Overview',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    padding: EdgeInsets.zero,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: isCompact ? 0.68 : 0.82,
                    children: [
                      _SensorTile(
                        icon: Icons.water_drop_outlined,
                        color: water == null
                            ? Colors.grey
                            : water < 25
                            ? Colors.red.shade600
                            : Colors.blue.shade600,
                        label: waterDemo
                            ? 'Shared Water (Demo)'
                            : 'Shared Water',
                        value: water == null
                            ? waterMessage.title
                            : '${water.toStringAsFixed(0)}%',
                        sub: water == null
                            ? switch (waterMessage) {
                                SharedWaterMessage.checking =>
                                  'Checking sensor',
                                SharedWaterMessage.deviceOffline =>
                                  'Check power and Wi-Fi',
                                SharedWaterMessage.noReading =>
                                  'Check sensor connection',
                              }
                            : water < 10
                            ? 'Critically Low'
                            : water < 25
                            ? 'Running Low'
                            : 'Normal',
                        statusLevel: water == null
                            ? StatusLevel.info
                            : water < 25
                            ? StatusLevel.warning
                            : StatusLevel.safe,
                        onTap: () => context.push('/app/sensors/water'),
                      ),
                      _SensorTile(
                        icon: Icons.thermostat,
                        color: critical
                            ? Colors.red.shade700
                            : coolingNeeded
                            ? Colors.red.shade600
                            : warm
                            ? Colors.orange.shade700
                            : Colors.green.shade600,
                        label: 'Temperature',
                        value: ambientTemp == null
                            ? 'Unavailable'
                            : '${ambientTemp.toStringAsFixed(1)} C',
                        sub: ambientTemp == null
                            ? 'ESP32 #3'
                            : critical
                            ? 'Critical'
                            : coolingNeeded
                            ? 'Cooling recommended'
                            : warm
                            ? 'Warm'
                            : 'Normal',
                        statusLevel: critical
                            ? StatusLevel.danger
                            : (coolingNeeded || warm)
                            ? StatusLevel.warning
                            : StatusLevel.safe,
                        onTap: () => context.push('/app/sensors/temperature'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Feed Levels',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  for (final target in FeederTarget.all)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FeederLevelCard(target: target, showStatus: true),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _SensorTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;
  final StatusLevel statusLevel;
  final VoidCallback onTap;

  const _SensorTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
    required this.statusLevel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Card(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: FarmCategoryIcon(icon, color: color, size: 38),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.arrow_forward_ios,
                    size: 12,
                    color: Colors.grey,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: StatusBadge(label: sub, level: statusLevel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
