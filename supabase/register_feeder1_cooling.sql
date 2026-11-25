-- Register the credential generated for this ESP32 #1 installation.
-- Apply after cooling_control.sql.
update cooling_private.controller set commissioned=false,
token_sha256='f3e3071db6bd959bb372fef0392b4a2d8f9e7e78c30e5e1bb2766ece2050e37b' where device_id='esp32_1';
