import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/cages_repository.dart';
import '../domain/cage.dart';

class CageArchiveDialog extends ConsumerStatefulWidget {
  const CageArchiveDialog({super.key, required this.cage});
  final Cage cage;
  @override
  ConsumerState<CageArchiveDialog> createState() => _CageArchiveDialogState();
}

class _CageArchiveDialogState extends ConsumerState<CageArchiveDialog> {
  final reason = TextEditingController();
  final form = GlobalKey<FormState>();
  bool saving = false;
  String? error;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (ref.read(currentUserProvider)?.can(UserPermission.manageCages) !=
        true) {
      setState(() => error = 'You do not have permission to manage cages.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await ref
          .read(cagesNotifierProvider.notifier)
          .setArchived(
            widget.cage.id,
            archived: !widget.cage.isArchived,
            reason: reason.text,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e is StateError
            ? e.message.toString()
            : e is PostgrestException && e.code == 'P0001'
            ? e.message
            : e is PostgrestException &&
                  (e.code == '42703' || e.code == 'PGRST204')
            ? 'Cage archiving needs a database update. Ask your administrator to apply the cage archive migration.'
            : 'Could not save. Check your connection and account permissions, then retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final restore = widget.cage.isArchived;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: Text(restore ? 'Restore cage' : 'Archive cage'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  restore
                      ? 'Return ${widget.cage.name} to active cages? Pigs and feeders will remain unassigned.'
                      : 'Archive ${widget.cage.name}? History will be kept. Move all pigs, unassign the feeder, and disable feeding schedules first.',
                ),
                if (!restore)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: TextFormField(
                      controller: reason,
                      enabled: !saving,
                      maxLength: 500,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Archive reason',
                        hintText: 'For example: repairs or cleaning',
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Enter a reason for archiving.'
                          : null,
                    ),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: saving ? null : save,
            child: Text(
              saving
                  ? 'Saving...'
                  : restore
                  ? 'Restore'
                  : 'Archive',
            ),
          ),
        ],
      ),
    );
  }
}
