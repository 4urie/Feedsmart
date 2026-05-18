import 'package:flutter/material.dart';

import '../services/mock_iot_service.dart';
import '../widgets/alert_card.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final alerts = MockIotService.instance.alerts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        centerTitle: false,
      ),
      body: alerts.isEmpty
          ? const Center(child: Text('No alerts right now'))
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: alerts.length,
              itemBuilder: (context, index) =>
                  AlertCard(alert: alerts[index]),
            ),
    );
  }
}
