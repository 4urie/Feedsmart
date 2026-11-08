import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import 'treatment_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../models/pig.dart';
import '../../pigs/data/pigs_repository.dart';
import '../data/farm_reminder_providers.dart';
import '../domain/farm_reminder.dart';

class FarmRemindersScreen extends ConsumerStatefulWidget {
  const FarmRemindersScreen({super.key});
  @override
  ConsumerState<FarmRemindersScreen> createState() =>
      _FarmRemindersScreenState();
}

class _FarmRemindersScreenState extends ConsumerState<FarmRemindersScreen> {
  String _filter = 'Today';
  int _limit = 50;
  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(currentUserProvider)?.role == UserRole.admin;
    final data = ref.watch(farmReminderControllerProvider);
    final controller = ref.read(farmReminderControllerProvider.notifier);
    final pigs = ref
        .watch(pigsNotifierProvider)
        .where((p) => !p.isArchived)
        .toList();
    final now = DateTime.now();
    final today = data.tasks
        .where(
          (t) => t.completedAt == null && !day(t.dueDate).isAfter(day(now)),
        )
        .length;
    final tasks =
        data.tasks
            .where(
              (t) => switch (_filter) {
                'Today' =>
                  t.completedAt == null && !day(t.dueDate).isAfter(day(now)),
                'Upcoming' =>
                  t.completedAt == null && day(t.dueDate).isAfter(day(now)),
                _ => t.completedAt != null,
              },
            )
            .toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Farm Reminders'),
        actions: [
          if (canManage)
            IconButton(
              tooltip: 'Customize schedules',
              icon: const Icon(Icons.tune),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const _ScheduleSheet(),
              ),
            ),
        ],
      ),
      floatingActionButton: !canManage
          ? null
          : FloatingActionButton.extended(
              onPressed: data.loading ? null : () => _editTask(context, pigs),
              icon: const Icon(Icons.add),
              label: const Text('Add reminder'),
            ),
      body: data.loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: controller.refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat('EEEE, MMMM d').format(now),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$today tasks need attention',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'A healthier herd, one task at a time. Today includes overdue tasks.',
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: () async {
                            final allowed = await ref
                                .read(reminderNotificationsProvider)
                                .requestPermission();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  allowed
                                      ? 'Daily reminders enabled at 8 AM.'
                                      : 'Notifications unavailable or denied. Check device settings.',
                                ),
                              ),
                            );
                            await controller.reconcile();
                          },
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: const Text('Enable local notifications'),
                        ),
                      ],
                    ),
                  ),
                  if (data.error != null || data.notificationError != null)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.cloud_off),
                        title: Text(data.error ?? data.notificationError!),
                        trailing: TextButton(
                          onPressed: controller.refresh,
                          child: const Text('Retry'),
                        ),
                      ),
                    ),
                  if (pigs.any((p) => p.birthDate == null))
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Add birth dates to start automatic age-based reminders.',
                            ),
                            for (final pig in pigs.where(
                              (p) => p.birthDate == null,
                            ))
                              TextButton.icon(
                                onPressed: () => context.push(
                                  '/app/pigs/${Uri.encodeComponent(pig.rfid)}/edit',
                                ),
                                icon: const Icon(Icons.cake_outlined),
                                label: Text('${pig.name} · ${pig.rfid}'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (data.rules.any((r) => r.enabled && !r.active))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '${data.rules.where((r) => r.enabled && !r.active).length} medical schedules await protocol approval. Open Customize schedules to review.',
                      ),
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in ['Today', 'Upcoming', 'Completed'])
                        ChoiceChip(
                          label: Text(filter),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (tasks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(Icons.task_alt, size: 48),
                          SizedBox(height: 12),
                          Text('No tasks in this view.'),
                        ],
                      ),
                    ),
                  for (final task in tasks.take(_limit))
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _pigLabel(task, pigs),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: colors.primary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              task.title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(DateFormat.yMMMd().format(task.dueDate)),
                                Chip(label: Text(task.statusAt(now))),
                                if (!task.actionable)
                                  const Text('Protocol approval needed'),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (task.completedAt == null)
                                  FilledButton.tonalIcon(
                                    onPressed: task.actionable
                                        ? () => recordTreatment(
                                            context,
                                            ref,
                                            task,
                                          )
                                        : null,
                                    icon: const Icon(Icons.check, size: 18),
                                    label: const Text('Complete'),
                                  ),
                                TextButton(
                                  onPressed: () =>
                                      _details(context, task, pigs),
                                  child: const Text('View details'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (tasks.length > _limit)
                    TextButton(
                      onPressed: () => setState(() => _limit += 50),
                      child: Text(
                        'Show more (${tasks.length - _limit} remaining)',
                      ),
                    ),
                  const Text(
                    'Schedules refresh when you open the app. Local alerts cover the next 60 days at 8 AM; device settings may delay delivery.',
                  ),
                ],
              ),
            ),
    );
  }

  String _pigLabel(FarmReminder task, List<Pig> pigs) {
    if (task.pigId == null) return 'Farm · All pens';
    final pig = pigs.where((p) => p.rfid == task.pigId).firstOrNull;
    return '${pig?.name ?? "Pig"} · ${task.pigId}${pig?.birthDate == null ? "" : " · ${pig!.ageDays} days old"}';
  }

  Future<void> _editTask(
    BuildContext context,
    List<Pig> pigs, [
    FarmReminder? task,
  ]) async {
    final result = await showDialog<FarmReminder>(
      context: context,
      builder: (_) => _TaskEditor(pigs: pigs, task: task),
    );
    if (result != null && mounted) {
      await ref.read(farmReminderControllerProvider.notifier).saveTask(result);
    }
  }

  void _details(BuildContext context, FarmReminder task, List<Pig> pigs) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(task.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_pigLabel(task, pigs)),
              Text(
                'Due ${DateFormat.yMMMd().format(task.dueDate)} · ${task.statusAt(DateTime.now())}',
              ),
              const SizedBox(height: 12),
              Text(
                task.notes.isEmpty ? 'No additional instructions.' : task.notes,
              ),
              if (task.medication)
                Text(
                  '\nProtocol approval: ${task.approval.isEmpty ? "Pending" : task.approval}',
                ),
              if (task.completedAt != null) Text(treatmentDetails(task)),
              if (task.completedAt != null)
                Text(
                  '\nCompleted ${DateFormat.yMMMd().add_jm().format(task.completedAt!.toLocal())}',
                ),
            ],
          ),
        ),
        actions: [
          if (ref.read(currentUserProvider)?.role == UserRole.admin &&
              task.completedAt == null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _editTask(context, pigs, task);
              },
              child: const Text('Edit'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _TaskEditor extends StatefulWidget {
  const _TaskEditor({required this.pigs, this.task});
  final List<Pig> pigs;
  final FarmReminder? task;
  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.notes);
  late final _approval = TextEditingController(text: widget.task?.approval);
  late DateTime _date = widget.task?.dueDate ?? day(DateTime.now());
  late String _pig = widget.task?.pigId ?? '';
  late FarmTaskCategory _category =
      widget.task?.category ?? FarmTaskCategory.health;
  late bool _medical = widget.task?.medication ?? false;
  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _approval.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.task == null ? 'Add reminder' : 'Edit reminder'),
    content: SizedBox(
      width: 450,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Task'),
                validator: _required,
              ),
              DropdownButtonFormField<String>(
                initialValue: _pig,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Pig / farm'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Farm / all pens'),
                  ),
                  for (final p in widget.pigs)
                    DropdownMenuItem(
                      value: p.rfid,
                      child: Text(
                        '${p.name} · ${p.rfid}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => _pig = v!,
              ),
              DropdownButtonFormField<FarmTaskCategory>(
                isExpanded: true,
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in FarmTaskCategory.values)
                    DropdownMenuItem(value: c, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() {
                  _category = v!;
                  if (v == FarmTaskCategory.medication ||
                      v == FarmTaskCategory.vaccination ||
                      v == FarmTaskCategory.deworming) {
                    _medical = true;
                  }
                }),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Due ${DateFormat.yMMMd().format(_date)}'),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
              ),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Instructions / pen / notes',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Medication / protocol approval required'),
                value: _medical,
                onChanged:
                    _category == FarmTaskCategory.medication ||
                        _category == FarmTaskCategory.vaccination ||
                        _category == FarmTaskCategory.deworming ||
                        widget.task?.medication == true
                    ? null
                    : (v) => setState(() => _medical = v!),
              ),
              if (_medical)
                TextFormField(
                  controller: _approval,
                  decoration: const InputDecoration(
                    labelText: 'Admin verification date / protocol reference',
                  ),
                  validator: _required,
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(
            context,
            FarmReminder(
              id:
                  widget.task?.id ??
                  'manual:${DateTime.now().microsecondsSinceEpoch}',
              title: _title.text.trim(),
              dueDate: _date,
              category: _category,
              pigId: _pig.isEmpty ? null : _pig,
              ruleId: widget.task?.ruleId,
              notes: _notes.text.trim(),
              completedAt: widget.task?.completedAt,
              customized: true,
              requiresApproval: _medical,
              approval: _approval.text.trim(),
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'Required' : null;

class _ScheduleSheet extends ConsumerWidget {
  const _ScheduleSheet();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref
        .watch(farmReminderControllerProvider)
        .rules
        .where((r) => !r.deleted);
    Future<void> edit([ReminderRule? rule]) async {
      final result = await showDialog<ReminderRule>(
        context: context,
        builder: (_) => _RuleEditor(rule: rule),
      );
      if (result != null) {
        await ref
            .read(farmReminderControllerProvider.notifier)
            .saveRule(result);
      }
    }

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .85,
        child: Column(
          children: [
            ListTile(
              title: const Text('Customize schedules'),
              trailing: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Feed age bands and care dates are editable planning defaults. Record actual protocol approval before enabling medication tasks. No approval is implied by this app.',
              ),
            ),
            TextButton.icon(
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add schedule / vaccine'),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final r in rules)
                    ListTile(
                      title: Text(r.title),
                      subtitle: Text(
                        '${r.farmWide ? "Farm routine" : "From age ${r.startAge} days"}${r.endAge == null ? "" : " to ${r.endAge}"} · ${r.repeatDays == 0 ? "Once" : "Every ${r.repeatDays} day(s)"}\n${!r.enabled
                            ? "Disabled"
                            : r.active
                            ? "Active"
                            : "Awaiting protocol approval"}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete schedule',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => ref
                            .read(farmReminderControllerProvider.notifier)
                            .deleteRule(r),
                      ),
                      onTap: () => edit(r),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleEditor extends StatefulWidget {
  const _RuleEditor({this.rule});
  final ReminderRule? rule;
  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<_RuleEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.rule?.title);
  late final _start = TextEditingController(
    text: '${widget.rule?.startAge ?? 0}',
  );
  late final _end = TextEditingController(
    text: widget.rule?.endAge?.toString() ?? '',
  );
  late final _repeat = TextEditingController(
    text: '${widget.rule?.repeatDays ?? 0}',
  );
  late final _notes = TextEditingController(text: widget.rule?.notes);
  late final _approval = TextEditingController(text: widget.rule?.approval);
  late FarmTaskCategory _category =
      widget.rule?.category ?? FarmTaskCategory.vaccination;
  late String _group = widget.rule?.group ?? 'all';
  late bool _enabled = widget.rule?.enabled ?? true;
  late bool _farm = widget.rule?.farmWide ?? false;
  late bool _medical = widget.rule?.medication ?? true;
  @override
  void dispose() {
    for (final c in [_title, _start, _end, _repeat, _notes, _approval]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Reminder schedule'),
    content: SizedBox(
      width: 450,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Task name'),
                validator: _required,
              ),
              DropdownButtonFormField<FarmTaskCategory>(
                isExpanded: true,
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in FarmTaskCategory.values)
                    DropdownMenuItem(value: c, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() {
                  _category = v!;
                  if (v == FarmTaskCategory.medication ||
                      v == FarmTaskCategory.vaccination ||
                      v == FarmTaskCategory.deworming) {
                    _medical = true;
                  }
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enabled'),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Farm-wide routine'),
                value: _farm,
                onChanged: widget.rule == null
                    ? (v) => setState(() => _farm = v)
                    : null,
              ),
              if (!_farm) ...[
                DropdownButtonFormField<String>(
                  initialValue: _group,
                  decoration: const InputDecoration(labelText: 'Pig group'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All pigs')),
                    DropdownMenuItem(value: 'piglets', child: Text('Piglets')),
                    DropdownMenuItem(value: 'growers', child: Text('Growers')),
                    DropdownMenuItem(
                      value: 'breeding',
                      child: Text('Breeding pigs'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _group = v!),
                ),
                TextFormField(
                  controller: _start,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Starting age (days)',
                  ),
                  validator: _nonNegative,
                ),
                TextFormField(
                  controller: _end,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Ending age (optional)',
                  ),
                  validator: (v) => v!.isEmpty
                      ? null
                      : _nonNegative(v) ??
                            ((int.parse(v) < (int.tryParse(_start.text) ?? 0))
                                ? 'Must be after starting age'
                                : null),
                ),
              ],
              TextFormField(
                controller: _repeat,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Repeat every N days (0 = once)',
                ),
                validator: (v) =>
                    _nonNegative(v) ??
                    (_farm && int.parse(v!) == 0
                        ? 'Farm routines must repeat'
                        : null),
              ),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Instructions / source',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Requires protocol approval'),
                value: _medical,
                onChanged:
                    _category == FarmTaskCategory.medication ||
                        _category == FarmTaskCategory.vaccination ||
                        _category == FarmTaskCategory.deworming ||
                        widget.rule?.medication == true
                    ? null
                    : (v) => setState(() => _medical = v!),
              ),
              if (_medical)
                TextFormField(
                  controller: _approval,
                  decoration: const InputDecoration(
                    labelText: 'Admin verification date / protocol reference',
                    helperText: 'Leave blank to keep medical tasks inactive.',
                  ),
                  maxLines: 2,
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(
            context,
            ReminderRule(
              id:
                  widget.rule?.id ??
                  'rule_${DateTime.now().microsecondsSinceEpoch}',
              title: _title.text.trim(),
              category: _category,
              startAge: _farm ? 0 : int.parse(_start.text),
              endAge: _farm ? null : int.tryParse(_end.text),
              repeatDays: int.parse(_repeat.text),
              farmWide: _farm,
              enabled: _enabled,
              group: _group,
              requiresApproval: _medical,
              approval: _approval.text.trim(),
              notes: _notes.text.trim(),
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}

String? _nonNegative(String? v) {
  final n = int.tryParse(v ?? '');
  return n == null || n < 0 || n > 36500 ? 'Enter 0–36500' : null;
}
