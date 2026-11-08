import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../models/pig.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../cages/data/cages_repository.dart';
import '../../pigs/data/pigs_repository.dart';
import '../../reminders/data/farm_reminder_providers.dart';
import '../data/health_guide_seed.dart';
import '../data/health_notification_preferences.dart';
import '../data/health_repository.dart';
import '../domain/health_guide_entry.dart';
import '../domain/health_reminder.dart';
import 'health_guide_entry_card.dart';
import 'health_reminder_editor_dialog.dart';

/// Health Guide & Reminders — the panel-provided pig health guide
/// (reference only) plus user-managed reminders. Nothing here
/// administers treatment; it only shows information and reminders.
class HealthGuideScreen extends ConsumerStatefulWidget {
  const HealthGuideScreen({super.key, this.initialReminders = false});
  final bool initialReminders;

  @override
  ConsumerState<HealthGuideScreen> createState() => _HealthGuideScreenState();
}

class _HealthGuideScreenState extends ConsumerState<HealthGuideScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialReminders ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(covariant HealthGuideScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialReminders != widget.initialReminders) {
      _tabController.index = widget.initialReminders ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Health Guide'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.menu_book_outlined), text: 'Guide'),
            Tab(
              icon: Icon(Icons.notifications_active_outlined),
              text: 'Reminders',
            ),
          ],
        ),
      ),
      floatingActionButton: ListenableBuilder(
        listenable: _tabController,
        builder: (context, _) =>
            _tabController.index == 1 &&
                ref.watch(currentUserProvider)?.role == UserRole.admin
            ? FloatingActionButton.extended(
                icon: const Icon(Icons.add),
                label: const Text('Add Reminder'),
                onPressed: () => showHealthReminderEditor(context, ref),
              )
            : const SizedBox.shrink(),
      ),
      body: Column(
        children: [
          const _DisclaimerBanner(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [_GuideTab(), _RemindersTab()],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Disclaimer banner ────────────────────────────────────────────────────────

class _DisclaimerBanner extends StatelessWidget {
  const _DisclaimerBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Colors.amber.shade800;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.amber.shade700.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.amber.shade700.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.health_and_safety_outlined, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reference only. Confirm care with a veterinarian.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Read full notice',
            icon: Icon(Icons.info_outline, color: color, size: 20),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('About this guide'),
                content: const SingleChildScrollView(
                  child: Text(kHealthGuideDisclaimer),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Guide tab ────────────────────────────────────────────────────────────────

enum _GuideFilter { all, piglet, grower, breeder, conditional }

class _GuideTab extends ConsumerStatefulWidget {
  const _GuideTab();

  @override
  ConsumerState<_GuideTab> createState() => _GuideTabState();
}

class _GuideTabState extends ConsumerState<_GuideTab> {
  final _searchController = TextEditingController();
  _GuideFilter _filter = _GuideFilter.all;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catalogAsync = ref.watch(healthGuideCatalogProvider);
    final entries = catalogAsync.value ?? seedHealthGuideCatalog;
    final filteredEntries = _filteredEntries(entries);
    final sections = _guideSections(filteredEntries);
    final hasActiveSearch = _searchController.text.trim().isNotEmpty;
    final hasActiveFilter = _filter != _GuideFilter.all;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _GuideSearchAndFilters(
          controller: _searchController,
          selected: _filter,
          onSelected: (filter) => setState(() => _filter = filter),
          onClearSearch: hasActiveSearch ? _searchController.clear : null,
        ),
        const SizedBox(height: 14),
        if (sections.isEmpty)
          EmptyState(
            icon: Icons.manage_search_outlined,
            title: 'No guide items found',
            subtitle: hasActiveFilter || hasActiveSearch
                ? 'Try a different filter or medicine name.'
                : 'No guide items are available.',
          )
        else
          ...sections.map(
            (section) => _GuideGroup(
              title: section.title,
              subtitle: section.subtitle,
              icon: section.icon,
              entries: section.entries,
              itemBuilder: (entry) => HealthGuideEntryCard(
                entry: entry,
                onAddReminder:
                    ref.watch(currentUserProvider)?.role != UserRole.admin
                    ? null
                    : () => showHealthReminderEditor(
                        context,
                        ref,
                        presetGuide: entry,
                      ),
              ),
            ),
          ),
        if (sections.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            filteredEntries.map((entry) => entry.source).toSet().join('\n'),
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }

  List<HealthGuideEntry> _filteredEntries(List<HealthGuideEntry> entries) {
    final query = _searchController.text.trim().toLowerCase();
    return entries.where((entry) {
      if (!_matchesFilter(entry)) return false;
      if (query.isEmpty) return true;
      final searchable = [
        entry.title,
        entry.dosage,
        entry.instructions,
        entry.notes,
        entry.ageLabel,
      ].join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList();
  }

  bool _matchesFilter(HealthGuideEntry entry) {
    final number = _entryNumber(entry);
    switch (_filter) {
      case _GuideFilter.all:
        return true;
      case _GuideFilter.piglet:
        return number >= 12 && number <= 20;
      case _GuideFilter.grower:
        return number >= 1 && number <= 11;
      case _GuideFilter.breeder:
        return number >= 21;
      case _GuideFilter.conditional:
        return entry.isConditional;
    }
  }

  List<_GuideSectionData> _guideSections(List<HealthGuideEntry> entries) {
    final piglets = entries
        .where(
          (entry) => _entryNumber(entry) >= 12 && _entryNumber(entry) <= 20,
        )
        .toList();
    final growers = entries
        .where((entry) => _entryNumber(entry) >= 1 && _entryNumber(entry) <= 11)
        .toList();
    final breeders = entries
        .where((entry) => _entryNumber(entry) >= 21)
        .toList();

    return [
      if (piglets.isNotEmpty)
        _GuideSectionData(
          title: 'Para sa Biik',
          subtitle: 'Birth to weaning care schedule',
          icon: Icons.child_care_outlined,
          entries: piglets,
        ),
      if (growers.isNotEmpty)
        _GuideSectionData(
          title: 'Para sa Palakihing Baboy',
          subtitle: 'Grower health and medication guide',
          icon: Icons.trending_up_outlined,
          entries: growers,
        ),
      if (breeders.isNotEmpty)
        _GuideSectionData(
          title: 'Para sa Palahing Baboy',
          subtitle: 'Dumalaga, boar, and inahin routines',
          icon: Icons.event_repeat_outlined,
          entries: breeders,
        ),
    ];
  }

  int _entryNumber(HealthGuideEntry entry) {
    final value = int.tryParse(entry.id.replaceFirst('hg_', ''));
    return value ?? 0;
  }
}

class _GuideSectionData {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<HealthGuideEntry> entries;

  const _GuideSectionData({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.entries,
  });
}

class _GuideSearchAndFilters extends StatelessWidget {
  final TextEditingController controller;
  final _GuideFilter selected;
  final ValueChanged<_GuideFilter> onSelected;
  final VoidCallback? onClearSearch;

  const _GuideSearchAndFilters({
    required this.controller,
    required this.selected,
    required this.onSelected,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      children: [
        TextField(
          controller: controller,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search medicine or action',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: onClearSearch == null
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: onClearSearch,
                  ),
            filled: true,
            fillColor: cs.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _GuideFilterChip(
                label: 'All',
                icon: Icons.menu_book_outlined,
                selected: selected == _GuideFilter.all,
                color: Colors.teal.shade600,
                onSelected: () => onSelected(_GuideFilter.all),
              ),
              const SizedBox(width: 8),
              _GuideFilterChip(
                label: 'Biik',
                icon: Icons.child_care_outlined,
                selected: selected == _GuideFilter.piglet,
                color: Colors.pink.shade500,
                onSelected: () => onSelected(_GuideFilter.piglet),
              ),
              const SizedBox(width: 8),
              _GuideFilterChip(
                label: 'Grower',
                icon: Icons.trending_up_outlined,
                selected: selected == _GuideFilter.grower,
                color: Colors.green.shade600,
                onSelected: () => onSelected(_GuideFilter.grower),
              ),
              const SizedBox(width: 8),
              _GuideFilterChip(
                label: 'Breeder',
                icon: Icons.event_repeat_outlined,
                selected: selected == _GuideFilter.breeder,
                color: Colors.indigo.shade600,
                onSelected: () => onSelected(_GuideFilter.breeder),
              ),
              const SizedBox(width: 8),
              _GuideFilterChip(
                label: 'Conditional',
                icon: Icons.flag_outlined,
                selected: selected == _GuideFilter.conditional,
                color: Colors.orange.shade700,
                onSelected: () => onSelected(_GuideFilter.conditional),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GuideFilterChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color color;
  final VoidCallback onSelected;

  const _GuideFilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      avatar: Icon(icon, size: 16, color: selected ? color : null),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      selectedColor: color.withValues(alpha: 0.18),
      checkmarkColor: color,
      labelStyle: TextStyle(
        color: selected
            ? color
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        fontSize: 12,
      ),
    );
  }
}

class _GuideGroup extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<HealthGuideEntry> entries;
  final Widget Function(HealthGuideEntry entry) itemBuilder;

  const _GuideGroup({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.entries,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 18, color: cs.onPrimaryContainer),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$subtitle - ${entries.length} items',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...entries.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: itemBuilder(entry),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reminders tab ────────────────────────────────────────────────────────────

enum _ReminderFilter { all, upcoming, due, completed, skipped }

class _RemindersTab extends ConsumerStatefulWidget {
  const _RemindersTab();

  @override
  ConsumerState<_RemindersTab> createState() => _RemindersTabState();
}

class _RemindersTabState extends ConsumerState<_RemindersTab> {
  _ReminderFilter _filter = _ReminderFilter.all;

  Future<void> _toggleNotifications() async {
    try {
      final notifications = ref.read(reminderNotificationsProvider);
      if (ref.read(healthNotificationPreferencesProvider) == true) {
        await ref
            .read(healthNotificationPreferencesProvider.notifier)
            .setEnabled(false);
        await notifications.scheduleHealth([]);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Health reminder notifications disabled.'),
          ),
        );
        return;
      }
      final granted = await notifications.requestPermission();
      if (granted) {
        await ref
            .read(healthNotificationPreferencesProvider.notifier)
            .setEnabled(true);
        await notifications.scheduleHealth(
          ref.read(healthRemindersNotifierProvider),
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            granted
                ? 'Daily reminders enabled around 8:00 AM.'
                : 'Notifications are unavailable or not permitted on this device.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not enable reminders. Check device notification settings.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(healthRemindersNotifierProvider);
    final notificationsEnabled = ref.watch(
      healthNotificationPreferencesProvider,
    );

    final filtered = reminders.where((r) {
      final display = r.displayStatus;
      switch (_filter) {
        case _ReminderFilter.all:
          return true;
        case _ReminderFilter.upcoming:
          return display == HealthReminderDisplayStatus.upcoming;
        case _ReminderFilter.due:
          return display == HealthReminderDisplayStatus.due;
        case _ReminderFilter.completed:
          return display == HealthReminderDisplayStatus.completed;
        case _ReminderFilter.skipped:
          return display == HealthReminderDisplayStatus.skipped;
      }
    }).toList()..sort(_compareReminders);

    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: notificationsEnabled == null
                ? null
                : _toggleNotifications,
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(
              notificationsEnabled == true
                  ? 'Disable health notifications'
                  : 'Enable daily notifications',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _ReminderFilterChip(
                  label: 'All (${reminders.length})',
                  selected: _filter == _ReminderFilter.all,
                  color: Colors.teal.shade600,
                  onSelected: () =>
                      setState(() => _filter = _ReminderFilter.all),
                ),
                const SizedBox(width: 8),
                _ReminderFilterChip(
                  label:
                      'Upcoming (${_count(reminders, HealthReminderDisplayStatus.upcoming)})',
                  selected: _filter == _ReminderFilter.upcoming,
                  color: Colors.blue.shade600,
                  onSelected: () =>
                      setState(() => _filter = _ReminderFilter.upcoming),
                ),
                const SizedBox(width: 8),
                _ReminderFilterChip(
                  label:
                      'Due (${_count(reminders, HealthReminderDisplayStatus.due)})',
                  selected: _filter == _ReminderFilter.due,
                  color: Colors.orange.shade700,
                  onSelected: () =>
                      setState(() => _filter = _ReminderFilter.due),
                ),
                const SizedBox(width: 8),
                _ReminderFilterChip(
                  label:
                      'Completed (${_count(reminders, HealthReminderDisplayStatus.completed)})',
                  selected: _filter == _ReminderFilter.completed,
                  color: Colors.green.shade600,
                  onSelected: () =>
                      setState(() => _filter = _ReminderFilter.completed),
                ),
                const SizedBox(width: 8),
                _ReminderFilterChip(
                  label:
                      'Skipped (${_count(reminders, HealthReminderDisplayStatus.skipped)})',
                  selected: _filter == _ReminderFilter.skipped,
                  color: Colors.grey.shade600,
                  onSelected: () =>
                      setState(() => _filter = _ReminderFilter.skipped),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? EmptyState(
                  icon: Icons.notifications_none,
                  title: 'No health reminders',
                  subtitle: reminders.isEmpty
                      ? 'Add reminders from the Guide tab. SwineSense only '
                            'reminds — it never administers treatment.'
                      : 'No reminders match this filter.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _ReminderTile(reminder: filtered[index]),
                ),
        ),
      ],
    );
  }

  int _count(
    List<HealthReminder> reminders,
    HealthReminderDisplayStatus display,
  ) {
    return reminders.where((r) => r.displayStatus == display).length;
  }

  static int _compareReminders(HealthReminder a, HealthReminder b) {
    int rank(HealthReminder r) {
      switch (r.displayStatus) {
        case HealthReminderDisplayStatus.due:
          return 0;
        case HealthReminderDisplayStatus.upcoming:
          return 1;
        case HealthReminderDisplayStatus.completed:
          return 2;
        case HealthReminderDisplayStatus.skipped:
          return 3;
      }
    }

    final rankDiff = rank(a).compareTo(rank(b));
    if (rankDiff != 0) return rankDiff;

    final display = a.displayStatus;
    if (display == HealthReminderDisplayStatus.due ||
        display == HealthReminderDisplayStatus.upcoming) {
      return a.reminderDate.compareTo(b.reminderDate);
    }
    final aDone = a.completedAt ?? a.createdAt;
    final bDone = b.completedAt ?? b.createdAt;
    return bDone.compareTo(aDone);
  }
}

enum _ReminderAction { complete, skip, reschedule, dismiss }

class _ReminderTile extends ConsumerWidget {
  final HealthReminder reminder;
  const _ReminderTile({required this.reminder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pigs = ref
        .watch(pigsNotifierProvider)
        .where((p) => !p.isArchived)
        .toList();
    final cages = ref.watch(cagesNotifierProvider);
    final catalogAsync = ref.watch(healthGuideCatalogProvider);
    final catalog = catalogAsync.value ?? seedHealthGuideCatalog;
    final display = reminder.displayStatus;

    HealthGuideEntry? guide;
    for (final entry in catalog) {
      if (entry.id == reminder.guideId) {
        guide = entry;
        break;
      }
    }

    String targetLabel;
    IconData targetIcon;
    if (reminder.pigRfid != null) {
      Pig? pig;
      for (final p in pigs) {
        if (p.rfid == reminder.pigRfid) {
          pig = p;
          break;
        }
      }
      targetLabel = pig != null
          ? '${pig.name} (${pig.rfid})'
          : 'Pig ${reminder.pigRfid}';
      targetIcon = Icons.pets;
    } else {
      var cageName = reminder.cageId;
      for (final cage in cages) {
        if (cage.id == reminder.cageId) {
          cageName = cage.name;
          break;
        }
      }
      targetLabel = cageName ?? 'Group';
      targetIcon = Icons.grid_view_rounded;
    }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: cs.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guide?.title ?? 'Guide item removed',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MiniChip(
                        icon: targetIcon,
                        label: targetLabel,
                        color: Colors.indigo.shade600,
                      ),
                      _MiniChip(
                        icon: Icons.event_outlined,
                        label: DateFormat(
                          'MMM d, yyyy',
                        ).format(reminder.reminderDate),
                        color: Colors.blue.shade700,
                      ),
                      _StatusChip(display: display),
                    ],
                  ),
                  if (reminder.completedAt != null)
                    Text(
                      'Actual date: ${DateFormat.yMMMd().format(reminder.completedAt!)}\nProduct: ${reminder.product}\nActual dosage: ${reminder.dosage}\nObservations: ${reminder.observations}',
                    ),
                  if (reminder.notes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      reminder.notes,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            PopupMenuButton<_ReminderAction>(
              tooltip: 'Reminder actions',
              onSelected: (action) => _handleAction(context, ref, action),
              itemBuilder: (_) => [
                if (display == HealthReminderDisplayStatus.upcoming ||
                    display == HealthReminderDisplayStatus.due)
                  const PopupMenuItem(
                    value: _ReminderAction.complete,
                    child: Text('Complete'),
                  ),
                if (display == HealthReminderDisplayStatus.upcoming ||
                    display == HealthReminderDisplayStatus.due)
                  const PopupMenuItem(
                    value: _ReminderAction.skip,
                    child: Text('Skip'),
                  ),
                if (ref.watch(currentUserProvider)?.role == UserRole.admin &&
                    reminder.completedAt == null)
                  const PopupMenuItem(
                    value: _ReminderAction.reschedule,
                    child: Text('Reschedule'),
                  ),
                if (ref.watch(currentUserProvider)?.role == UserRole.admin &&
                    reminder.completedAt == null)
                  const PopupMenuItem(
                    value: _ReminderAction.dismiss,
                    child: Text('Dismiss'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _handleAction(
    BuildContext context,
    WidgetRef ref,
    _ReminderAction action,
  ) {
    switch (action) {
      case _ReminderAction.complete:
        showReminderStatusDialog(context, ref, reminder, complete: true);
      case _ReminderAction.skip:
        showReminderStatusDialog(context, ref, reminder, complete: false);
      case _ReminderAction.reschedule:
        showHealthReminderEditor(context, ref, existing: reminder);
      case _ReminderAction.dismiss:
        _confirmDismiss(context, ref);
    }
  }

  Future<void> _confirmDismiss(BuildContext context, WidgetRef ref) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dismiss reminder?'),
        content: const Text(
          'Remove this reminder from the list? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Dismiss'),
          ),
        ],
      ),
    );

    if (shouldDelete == true) {
      ref
          .read(healthRemindersNotifierProvider.notifier)
          .deleteReminder(reminder.id);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Reminder dismissed')));
      }
    }
  }
}

// ── Chips ────────────────────────────────────────────────────────────────────

class _ReminderFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onSelected;

  const _ReminderFilterChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      selectedColor: color.withValues(alpha: 0.20),
      checkmarkColor: color,
      labelStyle: TextStyle(
        color: selected
            ? color
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        fontSize: 12,
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MiniChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final HealthReminderDisplayStatus display;
  const _StatusChip({required this.display});

  @override
  Widget build(BuildContext context) {
    Color color;
    IconData icon;
    switch (display) {
      case HealthReminderDisplayStatus.upcoming:
        color = Colors.blue.shade600;
        icon = Icons.event_available;
      case HealthReminderDisplayStatus.due:
        color = Colors.orange.shade700;
        icon = Icons.warning_amber_rounded;
      case HealthReminderDisplayStatus.completed:
        color = Colors.green.shade600;
        icon = Icons.check_circle_outline;
      case HealthReminderDisplayStatus.skipped:
        color = Colors.grey.shade600;
        icon = Icons.block;
    }
    return _MiniChip(icon: icon, label: display.label, color: color);
  }
}
