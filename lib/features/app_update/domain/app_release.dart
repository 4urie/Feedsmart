class InstalledApp {
  const InstalledApp({
    required this.version,
    required this.build,
    required this.packageName,
  });
  final String version;
  final int build;
  final String packageName;
  String get label => '$version ($build)';
}

class AppRelease {
  AppRelease.fromJson(Map<String, dynamic> json)
    : version = json['version_name'] as String,
      build = json['version_code'] as int,
      minimumBuild = json['minimum_supported_version_code'] as int,
      mandatory = json['is_mandatory'] as bool,
      packageName = json['package_name'] as String,
      path = json['storage_path'] as String,
      checksum = json['sha256'] as String,
      size = json['size_bytes'] as int,
      notes = json['release_notes'] as String {
    if (version.trim().isEmpty ||
        build < 1 ||
        build > 2100000000 ||
        minimumBuild < 1 ||
        minimumBuild > build ||
        (mandatory && minimumBuild != build) ||
        packageName != 'com.example.feedsmart' ||
        !RegExp(
          r'^android/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+\.apk$',
        ).hasMatch(path) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum) ||
        size < 1 ||
        size > 536870912) {
      throw const FormatException('Invalid Android release metadata');
    }
  }

  final String version, packageName, path, checksum, notes;
  final int build, minimumBuild, size;
  final bool mandatory;
  String get label => '$version ($build)';
  bool isNewerThan(InstalledApp app) =>
      packageName == app.packageName && build > app.build;
  bool isRequiredFor(InstalledApp app) =>
      isNewerThan(app) && (mandatory || app.build < minimumBuild);

  Map<String, dynamic> toJson() => {
    'version_name': version,
    'version_code': build,
    'minimum_supported_version_code': minimumBuild,
    'is_mandatory': mandatory,
    'package_name': packageName,
    'storage_path': path,
    'sha256': checksum,
    'size_bytes': size,
    'release_notes': notes,
  };
}
