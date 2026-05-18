enum UserRole { admin, caretaker }

extension UserRoleLabel on UserRole {
  /// Persisted in JSON / prefs (avoid [Enum.name] for portability).
  String get storageKey => switch (this) {
        UserRole.admin => 'admin',
        UserRole.caretaker => 'caretaker',
      };

  String get label {
    switch (this) {
      case UserRole.admin:
        return 'Admin';
      case UserRole.caretaker:
        return 'Caretaker';
    }
  }

  String get description {
    switch (this) {
      case UserRole.admin:
        return 'Full system access including analytics';
      case UserRole.caretaker:
        return 'Monitoring and feeding operations';
    }
  }
}
