import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/user_management_repository.dart';

class UserManagementScreen extends ConsumerStatefulWidget {
  const UserManagementScreen({super.key});

  @override
  ConsumerState<UserManagementScreen> createState() =>
      _UserManagementScreenState();
}

class _UserManagementScreenState extends ConsumerState<UserManagementScreen> {
  bool _busy = false;
  List<ManagedUser> _users = const [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final repo = ref.read(userManagementRepositoryProvider);
      final users = await repo.listUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _users = const [];
      });
    }
  }

  Future<void> _runAction(
    Future<void> Function() action,
    String success,
  ) async {
    setState(() => _busy = true);
    try {
      await action();
      await _loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(success)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _showAddCaretakerDialog() async {
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Caretaker'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: usernameCtrl,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Temporary Password',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final username = usernameCtrl.text.trim();
              final password = passwordCtrl.text;
              if (username.isEmpty || password.length < 6) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Username is required and password must be at least 6 characters.',
                    ),
                  ),
                );
                return;
              }
              Navigator.of(ctx).pop();
              await _runAction(
                () => ref
                    .read(userManagementRepositoryProvider)
                    .addCaretaker(username: username, password: password),
                'Caretaker account created.',
              );
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _runHealthCheck() async {
    setState(() => _busy = true);
    try {
      final results = await ref
          .read(userManagementRepositoryProvider)
          .runHealthCheck();
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Admin Health Check'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(child: Text(results.join('\n'))),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Health check failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user?.role != UserRole.admin) {
      return Scaffold(
        appBar: AppBar(title: const Text('User Management')),
        body: const Center(child: Text('Admin access required.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('User Management'),
        actions: [
          TextButton.icon(
            onPressed: _busy ? null : _runHealthCheck,
            icon: const Icon(Icons.health_and_safety_outlined),
            label: const Text('Health Check'),
          ),
          IconButton(
            onPressed: _busy ? null : _loadUsers,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh users',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _showAddCaretakerDialog,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Caretaker'),
      ),
      body: _users.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(_loadError ?? 'No users found.'),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _users.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final managed = _users[i];
                final isAdmin = managed.role == 'admin';
                final createdText = managed.createdAt == null
                    ? '${managed.role}${managed.isActive ? '' : ' | disabled'}'
                    : '${managed.role}${managed.isActive ? '' : ' | disabled'} | ${managed.createdAt!.toLocal()}';

                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              child: Icon(
                                isAdmin
                                    ? Icons.admin_panel_settings_outlined
                                    : Icons.person_outline,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    managed.username,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(createdText),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _runAction(
                                      () => ref
                                          .read(
                                            userManagementRepositoryProvider,
                                          )
                                          .sendPasswordReset(managed.username),
                                      'Password reset email sent to ${managed.username}.',
                                    ),
                              child: const Text('Reset Password'),
                            ),
                            if (!isAdmin)
                              FilledButton.tonal(
                                onPressed: _busy
                                    ? null
                                    : !managed.isActive
                                    ? null
                                    : () => _runAction(
                                        () => ref
                                            .read(
                                              userManagementRepositoryProvider,
                                            )
                                            .disableAccount(managed.id),
                                        'Account disabled for ${managed.username}.',
                                      ),
                                child: const Text('Disable'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
