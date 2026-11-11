import 'package:flutter/material.dart';
import '../features/notifications/presentation/notifications_screen.dart';

// Keep the legacy shell on the same live alert center as the current router.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});
  @override
  Widget build(BuildContext context) => const NotificationsScreen();
}
