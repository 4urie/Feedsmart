import 'package:flutter/material.dart';

import '../services/mock_iot_service.dart';
import '../widgets/pig_card.dart';
import 'pig_detail_screen.dart';

// TODO: connect RFID reader data from ESP32.
class PigsScreen extends StatelessWidget {
  const PigsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pigs = MockIotService.instance.pigs;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pigs (RFID)'),
        centerTitle: false,
      ),
      body: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: pigs.length,
        itemBuilder: (context, index) {
          final pig = pigs[index];
          return PigCard(
            pig: pig,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PigDetailScreen(pig: pig),
              ),
            ),
          );
        },
      ),
    );
  }
}
