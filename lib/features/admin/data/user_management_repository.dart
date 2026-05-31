import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';

class ManagedUser {
  final String id;
  final String username;
  final String role;
  final bool isActive;
  final DateTime? createdAt;

  const ManagedUser({
    required this.id,
    required this.username,
    required this.role,
    required this.isActive,
    required this.createdAt,
  });

  factory ManagedUser.fromJson(Map<String, dynamic> json) {
    return ManagedUser(
      id: json['id'] as String,
      username: (json['username'] as String?) ?? 'unknown',
      role: (json['role'] as String?) ?? 'caretaker',
      isActive: (json['is_active'] as bool?) ?? true,
      createdAt: json['created_at'] == null
          ? null
          : DateTime.tryParse(json['created_at'] as String),
    );
  }
}

class UserManagementRepository {
  SupabaseClient? get _client => SupabaseConfig.client;

  Future<List<String>> runHealthCheck() async {
    final client = _client;
    if (client == null) {
      return const ['Supabase not configured: running in local mock mode.'];
    }

    final results = <String>[];

    try {
      await client
          .from('profiles')
          .select('id, is_active')
          .limit(1)
          .maybeSingle();
      results.add('PASS: profiles.is_active column is accessible.');
    } on PostgrestException catch (e) {
      results.add('FAIL: profiles.is_active check failed: ${e.message}');
    } catch (e) {
      results.add('FAIL: profiles table check failed: $e');
    }

    try {
      await client.rpc(
        'admin_create_caretaker',
        params: {'p_username': '', 'p_password': '123456'},
      );
      results.add('PASS: admin_create_caretaker RPC exists.');
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_create_caretaker')) {
        results.add('FAIL: Missing RPC admin_create_caretaker(text,text).');
      } else {
        // Any non-missing-function error still proves the function exists.
        results.add(
          'PASS: admin_create_caretaker RPC exists (validation stopped the test call: ${e.message}).',
        );
      }
    } on TimeoutException {
      results.add('FAIL: admin_create_caretaker RPC timed out.');
    } catch (e) {
      results.add('FAIL: admin_create_caretaker RPC check failed: $e');
    }

    try {
      await client.rpc(
        'admin_disable_account',
        params: {'p_user_id': '00000000-0000-0000-0000-000000000000'},
      );
      results.add('PASS: admin_disable_account RPC exists.');
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_disable_account')) {
        results.add('FAIL: Missing RPC admin_disable_account(uuid).');
      } else {
        results.add(
          'PASS: admin_disable_account RPC exists (execution blocked as expected: ${e.message}).',
        );
      }
    } on TimeoutException {
      results.add('FAIL: admin_disable_account RPC timed out.');
    } catch (e) {
      results.add('FAIL: admin_disable_account RPC check failed: $e');
    }

    try {
      await client.rpc(
        'admin_update_account',
        params: {
          'p_user_id': '00000000-0000-0000-0000-000000000000',
          'p_username': '',
          'p_role': 'caretaker',
          'p_is_active': true,
          'p_password': null,
        },
      );
      results.add('PASS: admin_update_account RPC exists.');
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_update_account')) {
        results.add(
          'FAIL: Missing RPC admin_update_account(uuid,text,user_role,boolean,text).',
        );
      } else {
        results.add(
          'PASS: admin_update_account RPC exists (validation stopped the test call: ${e.message}).',
        );
      }
    } on TimeoutException {
      results.add('FAIL: admin_update_account RPC timed out.');
    } catch (e) {
      results.add('FAIL: admin_update_account RPC check failed: $e');
    }

    return results;
  }

  Future<List<ManagedUser>> listUsers() async {
    final client = _client;
    if (client == null) {
      return const [
        ManagedUser(
          id: 'demo_admin',
          username: 'admin',
          role: 'admin',
          isActive: true,
          createdAt: null,
        ),
        ManagedUser(
          id: 'demo_caretaker',
          username: 'caretaker',
          role: 'caretaker',
          isActive: true,
          createdAt: null,
        ),
      ];
    }

    final rows = await client
        .from('profiles')
        .select('id, username, role, is_active, created_at')
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map(
          (row) => ManagedUser.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  Future<void> addCaretaker({
    required String username,
    required String password,
  }) async {
    final client = _client;
    if (client == null) return;

    try {
      await client
          .rpc(
            'admin_create_caretaker',
            params: {
              'p_username': username.toLowerCase().trim(),
              'p_password': password,
            },
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw Exception(
        'Add caretaker timed out. Check Supabase SQL function/logs and try again.',
      );
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_create_caretaker')) {
        throw Exception(
          'Missing RPC: admin_create_caretaker. Please add it in Supabase SQL.',
        );
      }
      if (_isMissingPgcrypto(e)) {
        throw Exception(
          'Unable to add caretaker: Supabase password hashing is not available. '
          'Run the updated supabase/schema.sql so pgcrypto is installed in the extensions schema.',
        );
      }
      throw Exception(
        'Unable to add caretaker: ${e.message}${e.details == null ? '' : ' (${e.details})'}',
      );
    }
  }

  Future<void> updateAccount({
    required String userId,
    required String username,
    required String role,
    required bool isActive,
    String? password,
  }) async {
    final client = _client;
    if (client == null) return;

    try {
      await client
          .rpc(
            'admin_update_account',
            params: {
              'p_user_id': userId,
              'p_username': username.toLowerCase().trim(),
              'p_role': role,
              'p_is_active': isActive,
              'p_password': password?.isEmpty ?? true ? null : password,
            },
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw Exception(
        'Update account timed out. Check Supabase SQL function/logs and try again.',
      );
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_update_account')) {
        throw Exception(
          'Missing RPC: admin_update_account. Please add it in Supabase SQL.',
        );
      }
      if (_isMissingPgcrypto(e)) {
        throw Exception(
          'Unable to update password: Supabase password hashing is not available. '
          'Run the updated supabase/schema.sql so pgcrypto is installed in the extensions schema.',
        );
      }
      throw Exception(
        'Unable to update account: ${e.message}${e.details == null ? '' : ' (${e.details})'}',
      );
    }
  }

  Future<void> disableAccount(String userId) async {
    final client = _client;
    if (client == null) return;

    try {
      await client
          .rpc('admin_disable_account', params: {'p_user_id': userId})
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw Exception(
        'Disable account timed out. Check Supabase SQL function/logs and try again.',
      );
    } on PostgrestException catch (e) {
      if (_isMissingRpc(e, 'admin_disable_account')) {
        throw Exception(
          'Missing RPC: admin_disable_account. Please add it in Supabase SQL.',
        );
      }
      throw Exception(
        'Unable to disable account: ${e.message}${e.details == null ? '' : ' (${e.details})'}',
      );
    }
  }

  Future<void> sendPasswordReset(String username) async {
    final client = _client;
    if (client == null) return;

    final key = username.toLowerCase().trim();
    final email = key.contains('@') ? key : '$key@feedsmart.local';
    await client.auth.resetPasswordForEmail(email);
  }
}

final userManagementRepositoryProvider = Provider<UserManagementRepository>(
  (_) => UserManagementRepository(),
);

bool _isMissingRpc(PostgrestException e, String rpcName) {
  final text = '${e.message} ${e.details ?? ''} ${e.hint ?? ''}';
  return (e.code == 'PGRST202' || e.code == '42883') && text.contains(rpcName);
}

bool _isMissingPgcrypto(PostgrestException e) {
  final text = '${e.message} ${e.details ?? ''} ${e.hint ?? ''}';
  return e.code == '42883' &&
      (text.contains('gen_salt') || text.contains('crypt'));
}
