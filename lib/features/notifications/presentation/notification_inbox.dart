import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/supabase_config.dart';
import '../../auth/presentation/auth_providers.dart';

final inboxProvider = StreamProvider.autoDispose<List<Map<String, dynamic>>>((
  ref,
) {
  final user = ref.watch(currentUserProvider);
  final client = SupabaseConfig.client;
  if (user == null || client == null) return Stream.value([]);
  return client
      .from('notification_inbox')
      .stream(primaryKey: ['id'])
      .eq('recipient_id', user.id)
      .order('created_at', ascending: false);
});

class InboxButton extends ConsumerWidget {
  const InboxButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(inboxProvider);
    final unread =
        inbox.valueOrNull?.where((row) => row['is_read'] == false).length ?? 0;
    return FloatingActionButton.small(
      heroTag: 'notification-inbox',
      tooltip: 'Notification inbox',
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const FractionallySizedBox(
          heightFactor: 0.8,
          child: NotificationInbox(),
        ),
      ),
      child: Badge(
        isLabelVisible: unread > 0,
        label: Text('$unread'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

class NotificationInbox extends ConsumerStatefulWidget {
  const NotificationInbox({super.key});
  @override
  ConsumerState<NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends ConsumerState<NotificationInbox> {
  final _saving = <String>{};

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    if (_saving.contains(id)) return;
    setState(() => _saving.add(id));
    try {
      final client = SupabaseConfig.client;
      final user = ref.read(currentUserProvider);
      if (client == null || user == null) return;
      await client
          .from('notification_inbox')
          .update({'is_read': row['is_read'] != true})
          .eq('id', id)
          .eq('recipient_id', user.id);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update notification. Try again.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Notification inbox'),
          ),
          Expanded(
            child: ref
                .watch(inboxProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(inboxProvider),
                      child: const Text('Could not load notifications. Retry'),
                    ),
                  ),
                  data: (rows) => rows.isEmpty
                      ? const Center(child: Text('No notifications yet.'))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, index) {
                            final row = rows[index];
                            final read = row['is_read'] == true;
                            return ListTile(
                              leading: Icon(
                                read
                                    ? Icons.drafts_outlined
                                    : Icons.mark_email_unread_outlined,
                              ),
                              title: Text(row['title'] as String),
                              subtitle: Text(
                                DateTime.parse(
                                  row['created_at'] as String,
                                ).toLocal().toString(),
                              ),
                              trailing: IconButton(
                                tooltip: read ? 'Mark unread' : 'Mark read',
                                onPressed: _saving.contains(row['id'])
                                    ? null
                                    : () => _toggle(row),
                                icon: Icon(
                                  read
                                      ? Icons.mark_email_unread_outlined
                                      : Icons.done,
                                ),
                              ),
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
