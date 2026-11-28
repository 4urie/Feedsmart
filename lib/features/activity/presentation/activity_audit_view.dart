import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/activity_repository.dart';

class ActivityAuditView extends ConsumerStatefulWidget {
  const ActivityAuditView({super.key});

  @override
  ConsumerState<ActivityAuditView> createState() => _ActivityAuditViewState();
}

class _ActivityAuditViewState extends ConsumerState<ActivityAuditView> {
  static const _modules = {
    '': 'All modules',
    'authentication': 'Authentication',
    'user': 'Accounts',
    'pig': 'Pigs',
    'cage': 'Cages',
    'feeding_schedule': 'Feeding schedules',
    'feeding_log': 'Feeding logs',
    'feed_command': 'Feeder commands',
    'alert': 'Alerts',
    'health_reminder': 'Health reminders',
    'farm_reminder': 'Farm reminders',
    'handover': 'Handover',
  };
  final _searchInput = TextEditingController();
  final _pages = <AuditCursor?>[null];
  String _search = '';
  String _role = '';
  String _module = '';

  @override
  void dispose() {
    _searchInput.dispose();
    super.dispose();
  }

  void _applyFilters({String? search, String? role, String? module}) {
    setState(() {
      _search = search?.trim() ?? _search;
      _role = role ?? _role;
      _module = module ?? _module;
      _pages.removeRange(1, _pages.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = (
      search: _search,
      role: _role,
      module: _module,
      before: _pages.last,
    );
    final provider = activityLogsProvider(query);
    final result = ref.watch(provider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              TextField(
                controller: _searchInput,
                maxLength: 100,
                textInputAction: TextInputAction.search,
                onSubmitted: (value) => _applyFilters(search: value),
                decoration: InputDecoration(
                  labelText: 'Search activity',
                  hintText: 'Name, action, record or status',
                  counterText: '',
                  suffixIcon: IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.search),
                    onPressed: () => _applyFilters(search: _searchInput.text),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _AuditFilter(
                      label: 'Role',
                      value: _role,
                      options: const {
                        '': 'All roles',
                        'admin': 'Admin',
                        'caretaker': 'Caretaker',
                      },
                      onChanged: (value) => _applyFilters(role: value),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _AuditFilter(
                      label: 'Module',
                      value: _module,
                      options: _modules,
                      onChanged: (value) => _applyFilters(module: value),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: result.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: TextButton.icon(
                onPressed: () => ref.invalidate(provider),
                icon: const Icon(Icons.refresh),
                label: const Text('Could not load activity. Retry'),
              ),
            ),
            data: (logs) {
              final entries = logs.take(auditPageSize).toList();
              return RefreshIndicator(
                onRefresh: () async => ref.refresh(provider.future),
                child: ListView(
                  key: ValueKey(query),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  children: [
                    if (entries.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No activity matches these filters.'),
                      ),
                    for (final entry in entries)
                      _AuditEntry(
                        log: entry,
                        module: _modules[entry.entityType],
                      ),
                    if (_pages.length > 1 || logs.length > auditPageSize)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                            onPressed: _pages.length == 1
                                ? null
                                : () => setState(() => _pages.removeLast()),
                            child: const Text('Previous'),
                          ),
                          TextButton(
                            onPressed: logs.length <= auditPageSize
                                ? null
                                : () => setState(() {
                                    final last = entries.last;
                                    _pages.add((
                                      createdAt: last.createdAt,
                                      id: last.id,
                                    ));
                                  }),
                            child: const Text('Next'),
                          ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AuditFilter extends StatelessWidget {
  const _AuditFilter({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: value,
          onChanged: onChanged,
          items: [
            for (final option in options.entries)
              DropdownMenuItem(
                value: option.key,
                child: Text(option.value, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    );
  }
}

class _AuditEntry extends StatelessWidget {
  const _AuditEntry({required this.log, this.module});

  final ActivityLog log;
  final String? module;

  @override
  Widget build(BuildContext context) {
    final loc = MaterialLocalizations.of(context);
    final timestamp =
        '${loc.formatFullDate(log.createdAt)} '
        '${loc.formatTimeOfDay(TimeOfDay.fromDateTime(log.createdAt))}';
    final actor = log.actorUsername ?? log.actorId ?? 'System';
    final role = log.actorRole;
    final status = log.details['status'];
    final action = _label(log.action);
    final target = log.entityName ?? log.entityId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              target == null ? action : '$action · $target',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              [
                actor,
                if (role != null) _label(role),
                module ?? _label(log.entityType),
              ].join(' · '),
            ),
            if (status is String && status.isNotEmpty)
              Text('Status: ${_label(status)}'),
            Text(timestamp),
          ],
        ),
      ),
    );
  }

  String _label(String value) {
    final words = value.replaceAll('_', ' ');
    return words.isEmpty
        ? words
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }
}
