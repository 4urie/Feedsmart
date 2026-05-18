import 'user_role.dart';

class AppUser {
  final String id;
  final String username;
  final UserRole role;

  const AppUser({
    required this.id,
    required this.username,
    required this.role,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'role': role.storageKey,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        username: json['username'] as String,
        role: UserRole.values.firstWhere(
          (r) => r.storageKey == json['role'],
          orElse: () => UserRole.caretaker,
        ),
      );
}
