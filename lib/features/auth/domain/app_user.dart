import 'user_role.dart';
import 'user_permission.dart';

class AppUser {
  final String id;
  final String username;
  final UserRole role;
  final Set<String> permissions;

  const AppUser({
    required this.id,
    required this.username,
    required this.role,
    this.permissions = const {},
  });

  bool can(String permission) {
    return permissions.contains(permission);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'role': role.storageKey,
    'permissions': permissions.toList(),
  };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as String,
    username: json['username'] as String,
    role: UserRole.values.firstWhere(
      (r) => r.storageKey == json['role'],
      orElse: () => throw const FormatException('Unsupported account role'),
    ),
    permissions: _permissionsFromJson(json),
  );
}

Set<String> _permissionsFromJson(Map<String, dynamic> json) {
  final role = UserRole.values.firstWhere(
    (r) => r.storageKey == json['role'],
    orElse: () => throw const FormatException('Unsupported account role'),
  );
  return role == UserRole.admin
      ? UserPermission.all
      : UserPermission.caretakerDefaults;
}
