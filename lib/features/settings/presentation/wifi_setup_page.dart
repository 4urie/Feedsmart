import 'package:feedsmart/shared/widgets/farm_art.dart';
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

  bool _phoneHotspot = false;
  bool _saving = false;
  bool _obscurePassword = true;
  bool _showTips = true;

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final ssid = _ssidController.text.trim();
    if (ssid.toLowerCase() == 'null') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please replace "null" with the real WiFi name.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await ApiService.configureWifi(
        ssid: ssid,
        password: _passwordController.text,
        phoneHotspot: _phoneHotspot,
      );
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('WiFi settings sent. Waiting for the ESP32 to restart.'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Configure WiFi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const FarmArt(FarmAsset.wifi, width: 40, height: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Connect this phone to FeedSmart-Setup first.',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This page sends the new WiFi name and password to the ESP32 setup portal at 192.168.4.1.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _showTips = !_showTips),
                    child: Text(_showTips ? 'Hide tips' : 'Show tips'),
                  ),
                  if (_showTips) ...[
                    const SizedBox(height: 8),
                    Text(
                      '1. Join SwineSense-Setup on your phone.\n'
                      '2. Enter the new WiFi name and password.\n'
                      '3. Tap Send and wait for the ESP32 to restart.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: cs.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use phone hotspot'),
                      subtitle: const Text('Enter the hotspot name instead.'),
                      value: _phoneHotspot,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _phoneHotspot = value),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _ssidController,
                      decoration: InputDecoration(
                        labelText: _phoneHotspot ? 'Hotspot name' : 'WiFi name',
                        prefixIcon: Icon(
                          _phoneHotspot ? Icons.phone_android : Icons.router,
                        ),
                      ),
                      textInputAction: TextInputAction.next,
                      enabled: !_saving,
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter a network name';
                        }
                        if (value.trim().toLowerCase() == 'null') {
                          return 'Enter the real network name';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passwordController,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: _saving
                              ? null
                              : () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                        ),
                      ),
                      obscureText: _obscurePassword,
                      enabled: !_saving,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Enter the network password';
                        }
                        if (value.length < 8) {
                          return 'Password must be at least 8 characters';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _submit,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send),
                        label: Text(_saving ? 'Sending' : 'Send to ESP32'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
