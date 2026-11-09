import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/cages/domain/cage.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../sensors/presentation/shared_water_card.dart';
import '../../feeding/domain/feeder_target.dart';
import 'feeder1_level.dart';

class CagesScreen extends ConsumerStatefulWidget {
  const CagesScreen({super.key});

  @override
  ConsumerState<CagesScreen> createState() => _CagesScreenState();
}

class _CagesScreenState extends ConsumerState<CagesScreen> {
  bool showArchived = false;
  @override
  Widget build(BuildContext context) {
    final allCages = ref.watch(cagesNotifierProvider);
    final cages = allCages.where((c) => c.isArchived == showArchived).toList();
    final cagesNotifier = ref.read(cagesNotifierProvider.notifier);
    final sensorAsync = ref.watch(sensorReadingProvider);
    final feeder1Weight = ref.watch(feedCurrentProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(showArchived ? 'Archived Cages' : 'Cage Management'),
        actions: [
          TextButton(
            onPressed: () => setState(() => showArchived = !showArchived),
            child: Text(showArchived ? 'Active cages' : 'Archived cages'),
          ),
        ],
      ),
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
          : showArchived
          ? ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: cages.length,
              itemBuilder: (context, i) => Card(
                child: ListTile(
                  title: Text(cages[i].name),
                  subtitle: Text(cages[i].archiveReason ?? ''),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/app/cages/${cages[i].id}'),
                ),
              ),
            )
          : sensorAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (reading) => ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: cages.length + 1,
                itemBuilder: (_, i) => i == 0
                    ? const SharedWaterCard()
                    : _CageCard(
                        cage: cages[i - 1],
                        feedLevel: reading.feedLevel,
                        feeder1Kg: currentFeeder1Weight(
                          feeder1Weight.valueOrNull,
                          DateTime.now(),
                        ),
                        feeder1Loading: feeder1Weight.isLoading,
                        onTap: () =>
                            context.push('/app/cages/${cages[i - 1].id}'),
                      ),
              ),
            ),
    );
  }
}

class _CageCard extends StatelessWidget {
  final Cage cage;
  final double feedLevel;
  final double? feeder1Kg;
  final bool feeder1Loading;
  final VoidCallback onTap;

  const _CageCard({
    required this.cage,
    required this.feedLevel,
    required this.feeder1Kg,
    required this.feeder1Loading,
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
    final usesFeeder1 = FeederTarget.fromId(cage.feederId)?.number == 1;
    final feederAssigned = FeederTarget.fromId(cage.feederId) != null;
    final weight = feeder1Kg;
    final actualLevel = weight == null
        ? null
        : (weight / feeder1FeedCapacityKg * 100).clamp(0.0, 100.0);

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
                  const FarmArt(FarmAsset.cage, width: 76, height: 76),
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
                    color:
                        !feederAssigned ||
                            (usesFeeder1 ? actualLevel : feedLevel) == null
                        ? cs.onSurfaceVariant
                        : (usesFeeder1 ? actualLevel! : feedLevel) < 25 ||
                              (usesFeeder1 && weight! > feeder1FeedCapacityKg)
                        ? Colors.red.shade600
                        : Colors.green.shade600,
                    label: 'Feed',
                    value: !feederAssigned
                        ? 'Not assigned'
                        : usesFeeder1
                        ? weight == null
                              ? (feeder1Loading ? 'Checking...' : 'Unavailable')
                              : '${weight.toStringAsFixed(2)} / 9 kg (${actualLevel!.toStringAsFixed(0)}%)'
                        : '${feedLevel.toStringAsFixed(0)}%',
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
