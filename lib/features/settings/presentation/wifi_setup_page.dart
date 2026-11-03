import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../api_service.dart';

class WifiSetupPage extends StatefulWidget {
  const WifiSetupPage({super.key});

  @override
  State<WifiSetupPage> createState() => _WifiSetupPageState();
}

class _WifiSetupPageState extends State<WifiSetupPage> {
  final _formKey = GlobalKey<FormState>();
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();
  int _feeder = 1;
  bool _saving = false;
  bool _obscurePassword = true;
  String? _result;

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _result = null;
    });
    try {
      await ApiService.configureWifi(
        feederNumber: _feeder,
        ssid: _ssidController.text,
        password: _passwordController.text,
      );
      if (!mounted) return;
      _passwordController.clear();
      setState(
        () => _result =
            'Feeder $_feeder joined the network and saved its settings. It is restarting. Reconnect your phone to the internet, then check the feeder status in the dashboard.',
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is FormatException
          ? error.message
          : 'Could not reach the setup portal. Check the connection and try again.';
      setState(() => _result = message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Change feeder WiFi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Set up one feeder at a time',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _feeder,
                    decoration: const InputDecoration(
                      labelText: 'Choose feeder',
                    ),
                    items: [
                      for (var i = 1; i <= 3; i++)
                        DropdownMenuItem(value: i, child: Text('Feeder $i')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _feeder = value!;
                            _result = null;
                          }),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '1. Power on Feeder $_feeder. After it starts, hold its BOOT button for 2 seconds within 8 seconds of power-on. Do not hold BOOT while turning it on.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '2. In phone WiFi settings, join SwineSense-Feeder-$_feeder using the feeder’s setup password. Stay connected if your phone says there is no internet.',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '3. Return here and enter the new 2.4 GHz farm WiFi or hotspot credentials. Setup closes after 5 minutes.',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The new hotspot must be on during setup. If your hotspot phone cannot also join the setup WiFi, use a second phone to run this screen.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _ssidController,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'New WiFi or hotspot name',
                        prefixIcon: Icon(Icons.wifi),
                      ),
                      validator: (value) {
                        final bytes = utf8.encode(value ?? '').length;
                        if ((value ?? '').trim().isEmpty || bytes > 32) {
                          return 'Enter a network name of 1 to 32 bytes';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passwordController,
                      enabled: !_saving,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Network password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: _saving
                              ? null
                              : () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        final bytes = utf8.encode(value ?? '').length;
                        if (bytes < 8 || bytes > 63) {
                          return 'Password must be 8 to 63 bytes';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _saving ? null : _submit,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                      label: Text(
                        _saving ? 'Checking and saving…' : 'Send to feeder',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(liveRegion: true, child: Text(_result!)),
            ),
        ],
      ),
    );
  }
}
