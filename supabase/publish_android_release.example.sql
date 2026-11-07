-- Run only in Supabase SQL Editor as the project owner, AFTER upload and QA.
-- Replace ALL placeholders. This intentionally cannot publish as-is.
-- Never call this from Flutter or give mobile users a service-role key.
select public.publish_android_release(
  p_version_name => '1.0.1',
  p_version_code => 2,
  p_storage_path => 'android/2/swinesense-1.0.1-2.apk',
  p_sha256 => 'REPLACE_WITH_64_CHARACTER_LOWERCASE_SHA256',
  p_size_bytes => 0, -- Replace with the APK's exact byte count.
  p_release_notes => E'Improvements and fixes.\nIn-app Android updates.',
  p_mandatory => false,
  p_minimum_supported_version_code => 1
);

-- Inspect the active release after publishing:
select version_name, version_code, minimum_supported_version_code,
  is_mandatory, storage_path, sha256, size_bytes, published_at
from public.app_versions where platform = 'android' and is_active;
