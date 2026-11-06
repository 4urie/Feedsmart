import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/temperature_push_service.dart';

class TemperatureNotificationsCard extends ConsumerStatefulWidget {
  const TemperatureNotificationsCard({super.key});
  @override
  ConsumerState<TemperatureNotificationsCard> createState() =>
      _TemperatureNotificationsCardState();
}

class _TemperatureNotificationsCardState
    extends ConsumerState<TemperatureNotificationsCard> {
  bool busy = false;
  String? message;
  Future<void> _enable() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final enabled = await TemperaturePushService.instance.enable();
      if (mounted) {
        setState(
          () => message = enabled
              ? 'Phone registered. Alerts also require the server monitor to be configured.'
              : 'Notification permission was denied. Allow notifications in phone settings.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Could not enable alerts. Check sign-in, internet, Google Play services and notification setup.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed =
        ref.watch(currentUserProvider)?.can(UserPermission.manageCooling) ??
        false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Temperature notifications',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Alert after 3 minutes at 34°C or higher; reminders every 30 minutes. Alerts do not start cooling.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: allowed && !busy ? _enable : null,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Enable phone notifications'),
            ),
            if (message != null) Text(message!),
          ],
        ),
      ),
    );
  }
}
