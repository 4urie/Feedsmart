import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/cages/domain/cage.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/empty_state.dart';

class CagesScreen extends ConsumerWidget {
  const CagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cages = ref.watch(cagesNotifierProvider);
    final cagesNotifier = ref.read(cagesNotifierProvider.notifier);
    final sensorAsync = ref.watch(sensorReadingProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Cage Management')),
      body: cages.isEmpty
          ? !cagesNotifier.remoteLoadComplete &&
                    ref.read(supabaseCagesRepositoryProvider) != null
                ? const Center(child: CircularProgressIndicator())
                : cagesNotifier.lastSyncError != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Could not load cages from Supabase.'),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            cagesNotifier.lastSyncError.toString(),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        TextButton(
                          onPressed: cagesNotifier.loadRemoteCages,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                : const EmptyState(
                    icon: Icons.grid_view_rounded,
                    title: 'No cages found',
                  )
          : sensorAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (reading) => ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: cages.length,
                itemBuilder: (_, i) => _CageCard(
                  cage: cages[i],
                  feedLevel: reading.feedLevel,
                  waterLevel: reading.waterLevel,
                  onTap: () => context.push('/app/cages/${cages[i].id}'),
                ),
              ),
            ),
    );
  }
}

class _CageCard extends StatelessWidget {
  final Cage cage;
  final double feedLevel;
  final double waterLevel;
  final VoidCallback onTap;

  const _CageCard({
    required this.cage,
    required this.feedLevel,
    required this.waterLevel,
    required this.onTap,
  });

  Color _occupancyColor() {
    final ratio = cage.occupancyRatio;
    if (ratio >= 0.9) return Colors.red.shade600;
    if (ratio >= 0.6) return Colors.orange.shade700;
    return Colors.green.shade600;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final occColor = _occupancyColor();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.grid_view_rounded,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cage.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${cage.occupancy} / ${cage.capacity} pigs',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          cage.feederId == null
                              ? 'Feeder: not assigned'
                              : 'Feeder: ${cage.feederId}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 14),

              Row(
                children: [
                  Icon(Icons.pets, size: 14, color: occColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Occupancy  ${cage.occupancy}/${cage.capacity}',
                          style: theme.textTheme.labelSmall,
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: cage.occupancyRatio,
                            minHeight: 7,
                            backgroundColor: occColor.withValues(alpha: 0.15),
                            valueColor: AlwaysStoppedAnimation(occColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              Row(
                children: [
                  _MiniStat(
                    icon: Icons.grass,
                    color: feedLevel < 25
                        ? Colors.red.shade600
                        : Colors.green.shade600,
                    label: 'Feed',
                    value: '${feedLevel.toStringAsFixed(0)}%',
                  ),
                  const SizedBox(width: 10),
                  _MiniStat(
                    icon: Icons.water_drop,
                    color: waterLevel < 25
                        ? Colors.red.shade600
                        : Colors.blue.shade600,
                    label: 'Water',
                    value: '${waterLevel.toStringAsFixed(0)}%',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _MiniStat({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            '$label: $value',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
