import 'treatment_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../models/pig.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/farm_reminder_providers.dart';
import '../domain/farm_reminder.dart';
import '../domain/pig_care_plan.dart';

class PigCarePlanSection extends ConsumerWidget {
  const PigCarePlanSection({super.key, required this.pig});
  final Pig pig;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (!(user?.can(UserPermission.viewHealthGuide) ?? false)) {
      return const SizedBox.shrink();
    }
    final data = ref.watch(farmReminderControllerProvider);
    final theme = Theme.of(context);
    final now = DateTime.now();
    final plan = buildPigCarePlan(
      pig: pig,
      rules: data.rules,
      visibleTasks: data.tasks,
      allTasks: data.allTasks,
      now: now,
    );
    final hasBirth =
        pig.birthDate != null && !day(pig.birthDate!).isAfter(day(now));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.event_note_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Care plan',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${pig.name.isEmpty ? "Unnamed pig" : pig.name} · ${pig.rfid}',
              style: theme.textTheme.labelLarge,
            ),
            if (pig.isArchived)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Archived pig: active reminders are paused. Completed history is shown below.',
                ),
              ),
            if (!hasBirth) ...[
              const SizedBox(height: 8),
              Text(
                pig.birthDate == null
                    ? 'Add a birth date to calculate age-based feeding and care milestones. The stored age is not used as a birth date.'
                    : 'The birth date is in the future. Correct it to calculate age-based care.',
              ),
              if (!pig.isArchived &&
                  (user?.can(UserPermission.managePigs) ?? false))
                TextButton.icon(
                  onPressed: () => context.push(
                    '/app/pigs/${Uri.encodeComponent(pig.rfid)}/edit',
                  ),
                  icon: const Icon(Icons.cake_outlined),
                  label: const Text('Set birth date'),
                ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                '${pig.ageDaysAt(now)} days old · Born ${DateFormat.yMMMd().format(pig.birthDate!)}',
              ),
              const SizedBox(height: 6),
              Text('Age-based feeding plan', style: theme.textTheme.labelLarge),
              Text(
                plan.feedingRules.isEmpty
                    ? 'No feeding stage configured for this age.'
                    : plan.feedingRules.map((rule) => rule.title).join(' · '),
              ),
              if (plan.feedingRules.length > 1)
                const Text(
                  'Multiple age ranges match. Review the feeding schedules.',
                ),
              const Text(
                'Follow the farm feeding plan; age bands are editable.',
              ),
            ],
            if (data.error != null || data.notificationError != null) ...[
              const SizedBox(height: 8),
              Text(
                data.error ?? data.notificationError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(farmReminderControllerProvider.notifier).refresh(),
                child: const Text('Retry sync'),
              ),
            ],
            if (data.syncing) ...[
              const SizedBox(height: 8),
              const Text(
                'Checking cloud for updates. Saved care records are shown below.',
              ),
            ],
            if (data.loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (!pig.isArchived) ...[
                _heading(context, 'Today & overdue', plan.due.length),
                if (plan.due.isEmpty) const Text('No tasks due today.'),
                for (final task in plan.due.take(5))
                  _taskTile(context, ref, task, now),
                if (plan.due.length > 5)
                  const Text('Open Farm Reminders to see all due tasks.'),
                _heading(context, 'Upcoming tasks', plan.upcoming.length),
                if (plan.upcoming.isEmpty)
                  const Text('No upcoming tasks in the next 60 days.'),
                for (final task in plan.upcoming.take(5))
                  _taskTile(context, ref, task, now),
                if (plan.upcoming.length > 5)
                  const Text('Open Farm Reminders to see all upcoming tasks.'),
                if (plan.futureMilestones.isNotEmpty) ...[
                  _heading(
                    context,
                    'Future milestone previews',
                    plan.futureMilestones.length,
                  ),
                  const Text(
                    'These dates are previews; reminders are scheduled when they enter the 60-day window.',
                  ),
                  for (final preview in plan.futureMilestones)
                    _previewTile(
                      context,
                      preview,
                      'Planned; not scheduled yet',
                    ),
                ],
                if (plan.awaitingApproval.isNotEmpty) ...[
                  _heading(
                    context,
                    'Awaiting protocol approval',
                    plan.awaitingApproval.length,
                  ),
                  const Text(
                    'These are schedule previews. They are inactive and do not create tasks or alerts until approval is recorded.',
                  ),
                  for (final preview in plan.awaitingApproval.take(5))
                    _previewTile(context, preview, 'Awaiting approval'),
                  if (plan.awaitingApproval.length > 5)
                    const Text(
                      'Open Customize schedules to review the remaining schedules.',
                    ),
                ],
                if (plan.historyReview.isNotEmpty) ...[
                  _heading(
                    context,
                    'Past milestones to review',
                    plan.historyReview.length,
                  ),
                  const Text(
                    'No automatic reminder record was found for these past schedule dates. This does not establish whether care was given; check the pig’s records and consult the veterinarian before taking action.',
                  ),
                  for (final preview in plan.historyReview)
                    _previewTile(context, preview, 'History unknown'),
                ],
              ],
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: Text(
                  'Completed care history (${plan.completed.length})',
                  style: theme.textTheme.titleSmall,
                ),
                children: [
                  if (plan.completed.isEmpty)
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('No completed reminders recorded.'),
                    ),
                  for (final task in plan.completed)
                    _taskTile(context, ref, task, now),
                ],
              ),
              if (!pig.isArchived)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => context.push('/app/more/reminders'),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Open Farm Reminders'),
                  ),
                ),
              if (plan.awaitingApproval.isNotEmpty)
                const Text(
                  'To record approval, open Farm Reminders and tap Customize schedules.',
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String title, int count) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(
      '$title ($count)',
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
  );

  Widget _previewTile(
    BuildContext context,
    CareMilestonePreview preview,
    String status,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(preview.rule.title),
    subtitle: Text(
      'Planned age: ${preview.rule.startAge} days · ${DateFormat.yMMMd().format(preview.date)}\n$status${preview.rule.medication ? (preview.rule.active ? " · protocol approval: ${preview.rule.approval}" : " · protocol approval needed") : ""}',
    ),
    isThreeLine: true,
  );

  Widget _taskTile(
    BuildContext context,
    WidgetRef ref,
    FarmReminder task,
    DateTime now,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(task.title),
    subtitle: Text(
      '${DateFormat.yMMMd().format(task.dueDate)} · ${task.statusAt(now)}${task.medication ? "\nProtocol approval: ${task.approval.isEmpty ? "Pending" : task.approval}" : ""}',
    ),
    isThreeLine: task.medication,
    onTap: () => _showDetails(context, ref, task),
    trailing: task.completedAt == null && task.actionable && !pig.isArchived
        ? IconButton(
            tooltip: 'Complete ${task.title}',
            icon: const Icon(Icons.check_circle_outline),
            onPressed: () => recordTreatment(context, ref, task),
          )
        : const Icon(Icons.chevron_right),
  );

  void _showDetails(BuildContext context, WidgetRef ref, FarmReminder task) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(task.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${pig.name} · ${pig.rfid}'),
              Text(
                'Due ${DateFormat.yMMMd().format(task.dueDate)} · ${task.statusAt(DateTime.now())}',
              ),
              if (task.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(task.notes),
              ],
              if (task.medication) ...[
                const SizedBox(height: 12),
                Text(
                  'Protocol approval: ${task.approval.isEmpty ? "Pending" : task.approval}',
                ),
              ],
              if (task.completedAt != null) ...[
                Text(treatmentDetails(task)),
                const SizedBox(height: 12),
                Text(
                  'Completed ${DateFormat.yMMMd().add_jm().format(task.completedAt!.toLocal())}',
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (task.completedAt == null && task.actionable && !pig.isArchived)
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                recordTreatment(context, ref, task);
              },
              child: const Text('Complete'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
