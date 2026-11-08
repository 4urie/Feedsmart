import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../data/farm_reminder_providers.dart';
import '../domain/farm_reminder.dart';

Future<void> recordTreatment(
  BuildContext context,
  WidgetRef ref,
  FarmReminder task,
) async {
  var product = '';
  var dosage = '';
  var notes = '';
  final form = GlobalKey<FormState>();
  var date = day(DateTime.now());
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Record completed activity'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(task.title),
                ListTile(
                  title: Text(
                    'Actual date: ${DateFormat.yMMMd().format(date)}',
                  ),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setState(() => date = picked);
                  },
                ),
                TextFormField(
                  onChanged: (value) => product = value,
                  decoration: const InputDecoration(
                    labelText: 'Product administered',
                  ),
                  validator: (v) =>
                      task.medication && (v == null || v.trim().isEmpty)
                      ? 'Required'
                      : null,
                ),
                TextFormField(
                  onChanged: (value) => dosage = value,
                  decoration: const InputDecoration(
                    labelText: 'Actual dosage and units',
                  ),
                  validator: (v) =>
                      task.medication && (v == null || v.trim().isEmpty)
                      ? 'Required'
                      : null,
                ),
                TextFormField(
                  onChanged: (value) => notes = value,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notes and health observations',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Save treatment'),
          ),
        ],
      ),
    ),
  );
  if (accepted == true) {
    await ref
        .read(farmReminderControllerProvider.notifier)
        .completeTask(
          task.id,
          date: date,
          product: product,
          dosage: dosage,
          observations: notes,
        );
  }
}

String treatmentDetails(FarmReminder task) => [
  if (task.product.isNotEmpty) 'Product: ${task.product}',
  if (task.dosage.isNotEmpty) 'Actual dosage: ${task.dosage}',
  if (task.observations.isNotEmpty) 'Observations: ${task.observations}',
].join('\n');
