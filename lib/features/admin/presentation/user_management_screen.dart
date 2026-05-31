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
  List<RolePermission> _permissions = const [];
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
      final permissions = await repo.listRolePermissions();
      if (!mounted) return;
      setState(() {
        _users = users;
        _permissions = permissions;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _users = const [];
        _permissions = const [];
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
                  decoration: const InputDecoration(labelText: 'Username'),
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
                TextField(
                  controller: passwordCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isEditing
                        ? 'New Password (optional)'
                        : 'Password',
                  ),
                ),
                if (isEditing) ...[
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
                    const SnackBar(content: Text('Username is required.')),
                  );
                  return;
                }
                if (!isEditing && password.length < 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Password must be at least 6 characters.'),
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
                        .addCaretaker(username: username, password: password),
                    'Caretaker account created.',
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

  Future<void> _togglePermission(RolePermission permission, bool enabled) {
    return _runAction(
      () => ref
          .read(userManagementRepositoryProvider)
          .updateRolePermission(
            role: permission.role,
            permissionKey: permission.permissionKey,
            enabled: enabled,
          ),
      '${permission.label} updated for ${_roleLabel(permission.role)}.',
    );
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

    return DefaultTabController(
      length: 2,
      child: Scaffold(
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
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.people_alt_outlined), text: 'Accounts'),
              Tab(icon: Icon(Icons.rule_folder_outlined), text: 'Roles'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _busy ? null : () => _showAccountDialog(),
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Create'),
        ),
        body: TabBarView(
          children: [
            _AccountsTab(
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
            _PermissionsTab(
              busy: _busy,
              permissions: _permissions,
              loadError: _loadError,
              onChanged: _togglePermission,
            ),
          ],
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

class _PermissionsTab extends StatelessWidget {
  final bool busy;
  final List<RolePermission> permissions;
  final String? loadError;
  final void Function(RolePermission permission, bool enabled) onChanged;

  const _PermissionsTab({
    required this.busy,
    required this.permissions,
    required this.loadError,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (permissions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(loadError ?? 'No role permissions found.'),
        ),
      );
    }

    final roles = <String>{for (final item in permissions) item.role}.toList()
      ..sort();

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: roles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final role = roles[index];
        final rolePermissions = permissions
            .where((permission) => permission.role == role)
            .toList();

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      role == 'admin'
                          ? Icons.admin_panel_settings_outlined
                          : Icons.badge_outlined,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _roleLabel(role),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _roleDescription(role),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Divider(height: 20),
                for (final permission in rolePermissions)
                  SwitchListTile(
                    value: permission.enabled,
                    contentPadding: EdgeInsets.zero,
                    title: Text(permission.label),
                    subtitle: Text(permission.category),
                    onChanged: busy
                        ? null
                        : (value) => onChanged(permission, value),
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

String _roleDescription(String role) {
  return switch (role) {
    'admin' =>
      'Full access to analytics, account management, and system setup.',
    'caretaker' =>
      'Operational access for monitoring, feeding, alerts, and reports.',
    _ => 'Custom permission set.',
  };
}
