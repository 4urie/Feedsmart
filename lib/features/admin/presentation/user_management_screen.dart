import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/user_permission.dart';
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
    _loadAdminData();
  }

  Future<void> _loadAdminData() async {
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
      await _loadAdminData();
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

  Future<void> _showAccountDialog({ManagedUser? account}) async {
    final isEditing = account != null;
    final usernameCtrl = TextEditingController(text: account?.username ?? '');
    final passwordCtrl = TextEditingController();
    var selectedRole = account?.role ?? 'caretaker';
    var isActive = account?.isActive ?? true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEditing ? 'Edit Account' : 'Create Caretaker'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: usernameCtrl,
                  keyboardType: isEditing
                      ? TextInputType.text
                      : TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: isEditing ? 'Username' : 'Email address',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const [
                    DropdownMenuItem(
                      value: 'caretaker',
                      child: Text('Caretaker'),
                    ),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: isEditing
                      ? (value) => setDialogState(
                          () => selectedRole = value ?? selectedRole,
                        )
                      : null,
                ),
                const SizedBox(height: 8),
                if (!isEditing)
                  const Text(
                    'We?ll email a temporary password that expires in 24 hours. '
                    'To replace a pending invitation, create it again using the same email.',
                  ),
                if (isEditing) ...[
                  TextField(
                    controller: passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Password (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    value: isActive,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Account active'),
                    subtitle: Text(
                      isActive
                          ? 'User can sign in.'
                          : 'User is deactivated and cannot sign in.',
                    ),
                    onChanged: (value) =>
                        setDialogState(() => isActive = value),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final username = usernameCtrl.text.trim();
                final password = passwordCtrl.text;
                if (username.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEditing
                            ? 'Username is required.'
                            : 'Email address is required.',
                      ),
                    ),
                  );
                  return;
                }
                if (!isEditing &&
                    !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(username)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a valid email address.'),
                    ),
                  );
                  return;
                }
                if (isEditing && password.isNotEmpty && password.length < 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'New password must be at least 6 characters.',
                      ),
                    ),
                  );
                  return;
                }

                Navigator.of(ctx).pop();
                if (isEditing) {
                  await _runAction(
                    () => ref
                        .read(userManagementRepositoryProvider)
                        .updateAccount(
                          userId: account.id,
                          username: username,
                          role: selectedRole,
                          isActive: isActive,
                          password: password.isEmpty ? null : password,
                        ),
                    'Account updated for $username.',
                  );
                } else {
                  await _runAction(
                    () => ref
                        .read(userManagementRepositoryProvider)
                        .addCaretaker(email: username),
                    'Invitation sent to $username. The account appears here after activation.',
                  );
                }
              },
              child: Text(isEditing ? 'Save' : 'Create'),
            ),
          ],
        ),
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
    if (user?.can(UserPermission.manageUsers) != true) {
      return Scaffold(
        appBar: AppBar(title: const Text('User Management')),
        body: const Center(child: Text('Admin access required.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('User Management'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _runHealthCheck,
            icon: const Icon(Icons.health_and_safety_outlined),
            tooltip: 'Health check',
          ),
          IconButton(
            onPressed: _busy ? null : _loadAdminData,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh admin data',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _showAccountDialog(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Create'),
      ),
      body: _AccountsTab(
        busy: _busy,
        users: _users,
        loadError: _loadError,
        onEdit: (account) => _showAccountDialog(account: account),
        onDeactivate: (account) => _runAction(
          () => ref
              .read(userManagementRepositoryProvider)
              .disableAccount(account.id),
          'Account deactivated for ${account.username}.',
        ),
        onResetPassword: (account) => _runAction(
          () => ref
              .read(userManagementRepositoryProvider)
              .sendPasswordReset(account.username),
          'Password reset email sent to ${account.username}.',
        ),
      ),
    );
  }
}

class _AccountsTab extends StatelessWidget {
  final bool busy;
  final List<ManagedUser> users;
  final String? loadError;
  final ValueChanged<ManagedUser> onEdit;
  final ValueChanged<ManagedUser> onDeactivate;
  final ValueChanged<ManagedUser> onResetPassword;

  const _AccountsTab({
    required this.busy,
    required this.users,
    required this.loadError,
    required this.onEdit,
    required this.onDeactivate,
    required this.onResetPassword,
  });

  @override
  Widget build(BuildContext context) {
    if (users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(loadError ?? 'No users found.'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: users.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final managed = users[i];
        final isAdmin = managed.role == 'admin';
        final createdText = managed.createdAt == null
            ? _accountStatusText(managed)
            : '${_accountStatusText(managed)} | ${managed.createdAt!.toLocal()}';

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
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(createdText),
                        ],
                      ),
                    ),
                    _StatusChip(active: managed.isActive),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : () => onEdit(managed),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit'),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : () => onResetPassword(managed),
                      icon: const Icon(Icons.lock_reset),
                      label: const Text('Reset Password'),
                    ),
                    if (!isAdmin && managed.isActive)
                      TextButton.icon(
                        onPressed: busy ? null : () => onDeactivate(managed),
                        icon: const Icon(Icons.block),
                        label: const Text('Deactivate'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  final bool active;

  const _StatusChip({required this.active});

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.green.shade700 : Colors.red.shade700;
    return Chip(
      label: Text(active ? 'Active' : 'Deactivated'),
      avatar: Icon(active ? Icons.check_circle_outline : Icons.block, size: 16),
      backgroundColor: color.withValues(alpha: 0.12),
      labelStyle: TextStyle(color: color, fontWeight: FontWeight.w700),
      side: BorderSide(color: color.withValues(alpha: 0.24)),
    );
  }
}

String _accountStatusText(ManagedUser user) {
  final role = _roleLabel(user.role);
  return user.isActive ? role : '$role | deactivated';
}

String _roleLabel(String role) {
  return switch (role) {
    'admin' => 'Admin',
    'caretaker' => 'Caretaker',
    _ => role,
  };
}
