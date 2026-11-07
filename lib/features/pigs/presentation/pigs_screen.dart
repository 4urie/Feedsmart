import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/auth/domain/user_permission.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../models/pig.dart';
import '../../../widgets/pig_card.dart';
import '../data/pigs_repository.dart';
import '../../../shared/widgets/empty_state.dart';

class PigsScreen extends ConsumerStatefulWidget {
  const PigsScreen({super.key});

  @override
  ConsumerState<PigsScreen> createState() => _PigsScreenState();
}

class _PigsScreenState extends ConsumerState<PigsScreen> {
  FeedingStatus? _filter;
  String _search = '';
  bool _showArchived = false;

  Future<void> _refreshPigs() async {
    final notifier = ref.read(pigsNotifierProvider.notifier);
    await notifier.loadRemotePigs();
    if (mounted && notifier.lastSyncError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not refresh pigs. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final allPigs = ref.watch(pigsNotifierProvider);
    final canManagePigs =
        ref.watch(currentUserProvider)?.can(UserPermission.managePigs) ?? false;
    final cs = Theme.of(context).colorScheme;

    final visiblePigs = allPigs
        .where((p) => p.isArchived == _showArchived)
        .toList();
    final pigs = visiblePigs.where((p) {
      final matchFilter =
          _showArchived || _filter == null || p.status == _filter;
      final matchSearch =
          _search.isEmpty ||
          p.name.toLowerCase().contains(_search.toLowerCase()) ||
          p.rfid.toLowerCase().contains(_search.toLowerCase()) ||
          p.breed.toLowerCase().contains(_search.toLowerCase());
      return matchFilter && matchSearch;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pigs'),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: 'Scan pig QR ID',
            onPressed: () => context.push('/app/pigs/scan'),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Search pigs',
            onPressed: () async {
              final q = await showSearch<String?>(
                context: context,
                delegate: _PigSearchDelegate(visiblePigs),
              );
              if (q != null && mounted) setState(() => _search = q);
            },
          ),
        ],
      ),
      floatingActionButton: canManagePigs && !_showArchived
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Add Pig'),
              onPressed: () => context.push('/app/pigs/add'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Active')),
                ButtonSegment(value: true, label: Text('Archived')),
              ],
              selected: {_showArchived},
              onSelectionChanged: (value) => setState(() {
                _showArchived = value.first;
                _filter = null;
                _search = '';
              }),
            ),
          ),
          if (!_showArchived)
            // Filter chips
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChip(
                      label: 'All (${visiblePigs.length})',
                      selected: _filter == null,
                      onSelected: (_) => setState(() => _filter = null),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Can Eat',
                      selected: _filter == FeedingStatus.canEatNow,
                      color: Colors.green.shade600,
                      onSelected: (_) =>
                          setState(() => _filter = FeedingStatus.canEatNow),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Already Fed',
                      selected: _filter == FeedingStatus.alreadyFed,
                      color: Colors.grey.shade600,
                      onSelected: (_) =>
                          setState(() => _filter = FeedingStatus.alreadyFed),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Next Feeding',
                      selected: _filter == FeedingStatus.nextFeeding,
                      color: Colors.orange.shade700,
                      onSelected: (_) =>
                          setState(() => _filter = FeedingStatus.nextFeeding),
                    ),
                  ],
                ),
              ),
            ),
          // Search clear banner
          if (_search.isNotEmpty)
            Container(
              color: cs.primaryContainer.withValues(alpha: 0.5),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.search, size: 16, color: cs.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Filtering: "$_search"',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _search = ''),
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshPigs,
              child: pigs.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) => ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          SizedBox(
                            height: constraints.maxHeight,
                            child: EmptyState(
                              icon: Icons.pets,
                              title: _showArchived
                                  ? 'No archived pigs'
                                  : 'No pigs found',
                              subtitle: _filter != null || _search.isNotEmpty
                                  ? 'Try clearing the filter or search.'
                                  : _showArchived
                                  ? 'Archived pigs will appear here.'
                                  : 'Tap "Add Pig" to register a new pig with a QR ID.',
                              action: (_filter != null || _search.isNotEmpty)
                                  ? TextButton(
                                      onPressed: () => setState(() {
                                        _filter = null;
                                        _search = '';
                                      }),
                                      child: const Text('Clear filters'),
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 100),
                      itemCount: pigs.length,
                      itemBuilder: (context, i) {
                        final pig = pigs[i];
                        final detailPath = pig.rfid.isEmpty
                            ? '/app/pigs?missingQr=1'
                            : '/app/pigs/${Uri.encodeComponent(pig.rfid)}';
                        if (pig.isArchived) {
                          return Card(
                            child: ListTile(
                              title: Text(pig.name),
                              subtitle: Text(
                                '${pig.archiveReason!.label} ? ${pig.archivedAt == null ? 'Date unavailable' : '${pig.archivedAt!.month}/${pig.archivedAt!.day}/${pig.archivedAt!.year}'}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => context.push(detailPath),
                            ),
                          );
                        }
                        return PigCard(
                          pig: pig,
                          onTap: () => context.push(detailPath),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color? color;
  final ValueChanged<bool> onSelected;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
      selectedColor: c.withValues(alpha: 0.15),
      checkmarkColor: c,
      labelStyle: TextStyle(
        fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        color: selected ? c : cs.onSurfaceVariant,
      ),
    );
  }
}

class _PigSearchDelegate extends SearchDelegate<String?> {
  final List<Pig> pigs;
  _PigSearchDelegate(this.pigs);

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      icon: const Icon(Icons.clear),
      onPressed: () {
        query = '';
      },
    ),
  ];

  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => _buildList(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildList(context);

  Widget _buildList(BuildContext context) {
    final q = query.toLowerCase();
    final filtered = pigs
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.rfid.toLowerCase().contains(q),
        )
        .toList();
    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (_, i) => ListTile(
        leading: const Icon(Icons.pets),
        title: Text(filtered[i].name),
        subtitle: Text('QR ID: ${filtered[i].rfid}'),
        onTap: () => close(context, filtered[i].rfid),
      ),
    );
  }
}
