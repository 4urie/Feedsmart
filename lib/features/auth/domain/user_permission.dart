class UserPermission {
  static const viewDashboard = 'view_dashboard';
  static const managePigs = 'manage_pigs';
  static const manageCages = 'manage_cages';
  static const manageFeeding = 'manage_feeding';
  static const manageCooling = 'manage_cooling';
  static const acknowledgeAlerts = 'acknowledge_alerts';
  static const viewReports = 'view_reports';
  static const viewHealthGuide = 'view_health_guide';
  static const viewAdminAnalytics = 'view_admin_analytics';
  static const manageUsers = 'manage_users';

  static const all = {
    viewDashboard,
    managePigs,
    manageCages,
    manageFeeding,
    manageCooling,
    acknowledgeAlerts,
    viewReports,
    viewHealthGuide,
    viewAdminAnalytics,
    manageUsers,
  };

  static const caretakerDefaults = {
    viewDashboard,
    managePigs,
    manageCages,
    manageFeeding,
    manageCooling,
    acknowledgeAlerts,
    viewReports,
    viewHealthGuide,
  };
}
