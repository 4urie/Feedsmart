import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../models/power_status.dart';
import '../../../shared/widgets/status_badge.dart';

class SensorsHubScreen extends ConsumerWidget {
  const SensorsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensorAsync = ref.watch(sensorReadingProvider);
    final feedCurrentAsync = ref.watch(feedCurrentProvider);
    final farmTempAsync = ref.watch(farmTemperatureProvider);
    final airCurrentAsync = ref.watch(airQualityCurrentProvider);
    final powerAsync = ref.watch(powerStatusProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Sensor Monitoring')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (reading) {
          const capacityKg = 50.0;
          final feedWeightKg = feedCurrentAsync.value?.weightKg;
          final feedLevel = feedWeightKg == null
              ? reading.feedLevel
              : ((feedWeightKg / capacityKg) * 100).clamp(0, 100).toDouble();
          final ambientTemp =
              farmTempAsync.value?.ambientC ?? reading.temperature;
          final critical = ambientTemp >= 38;
          final coolingNeeded = ambientTemp >= 34;
          final warm = ambientTemp >= 30 && ambientTemp < 34;
          final airValue = airCurrentAsync.value?.value;
          final airLevel = airValue == null
              ? StatusLevel.info
              : airValue > 200
              ? StatusLevel.danger
              : airValue > 100
              ? StatusLevel.warning
              : airValue > 50
              ? StatusLevel.info
              : StatusLevel.safe;

          return LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 420;

              return GridView.count(
                crossAxisCount: 2,
                padding: const EdgeInsets.all(16),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: isCompact ? 0.86 : 0.92,
                children: [
                  _SensorTile(
                    icon: Icons.grass_rounded,
                    color: feedLevel < 25
                        ? Colors.red.shade600
                        : Colors.green.shade600,
                    label: 'Feeder 1',
                    value: '${feedLevel.toStringAsFixed(0)}%',
                    sub: feedLevel < 10
                        ? 'Critically Low'
                        : feedLevel < 25
                        ? 'Running Low'
                        : 'Normal',
                    statusLevel: feedLevel < 25
                        ? StatusLevel.warning
                        : StatusLevel.safe,
                    onTap: () => context.push('/app/sensors/feed'),
                  ),
                  _SensorTile(
                    icon: Icons.water_drop_outlined,
                    color: reading.waterLevel < 25
                        ? Colors.red.shade600
                        : Colors.blue.shade600,
                    label: 'Water Level',
                    value: '${reading.waterLevel.toStringAsFixed(0)}%',
                    sub: reading.waterLevel < 10
                        ? 'Critically Low'
                        : reading.waterLevel < 25
                        ? 'Running Low'
                        : 'Normal',
                    statusLevel: reading.waterLevel < 25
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
                    value: '${ambientTemp.toStringAsFixed(1)}°C',
                    sub: critical
                        ? 'Critical'
                        : coolingNeeded
                        ? 'Cooling ON'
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
                  _SensorTile(
                    icon: Icons.air,
                    color: airLevel == StatusLevel.danger
                        ? Colors.red.shade600
                        : airLevel == StatusLevel.warning
                        ? Colors.orange.shade700
                        : Colors.teal.shade600,
                    label: 'Air Quality',
                    value: airValue?.toStringAsFixed(0) ?? '--',
                    sub: airValue == null
                        ? 'Waiting'
                        : airValue > 200
                        ? 'Poor'
                        : airValue > 100
                        ? 'Warning'
                        : airValue > 50
                        ? 'Moderate'
                        : 'Good',
                    statusLevel: airLevel,
                    onTap: () => context.push('/app/sensors/air'),
                  ),
                  powerAsync.when(
                    loading: () => _SensorTile(
                      icon: Icons.wb_sunny_outlined,
                      color: Colors.amber.shade700,
                      label: 'Solar Power',
                      value: '—',
                      sub: 'Loading...',
                      statusLevel: StatusLevel.info,
                      onTap: () => context.push('/app/sensors/solar'),
                    ),
                    error: (_, _) => _SensorTile(
                      icon: Icons.wb_sunny_outlined,
                      color: Colors.amber.shade700,
                      label: 'Solar Power',
                      value: '—',
                      sub: 'Error',
                      statusLevel: StatusLevel.warning,
                      onTap: () => context.push('/app/sensors/solar'),
                    ),
                    data: (power) => _SensorTile(
                      icon: Icons.wb_sunny_outlined,
                      color: Colors.amber.shade700,
                      label: 'Solar Power',
                      value: '${power.batteryPercent}%',
                      sub: power.source.label,
                      statusLevel: power.batteryPercent < 20
                          ? StatusLevel.danger
                          : power.batteryPercent < 40
                          ? StatusLevel.warning
                          : StatusLevel.safe,
                      onTap: () => context.push('/app/sensors/solar'),
                    ),
                  ),
                  _SensorTile(
                    icon: Icons.water_outlined,
                    color: Colors.indigo.shade500,
                    label: 'Humidity',
                    value: '${reading.humidity.toStringAsFixed(0)}%',
                    sub: reading.humidity > 85 ? 'High humidity' : 'Normal',
                    statusLevel: reading.humidity > 85
                        ? StatusLevel.warning
                        : StatusLevel.safe,
                    onTap: () => context.push('/app/sensors/temperature'),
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
                    child: Icon(icon, color: color, size: 22),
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
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              StatusBadge(label: sub, level: statusLevel),
            ],
          ),
        ),
      ),
    );
  }
}
