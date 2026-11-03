# Feeder Wi-Fi setup

This setup works without farm internet. It requires updated firmware on each
feeder before the first demonstration. No device has been flashed or tested by
this change.

## One-time preparation for each feeder

1. In each `firmware/FeedSmart_ESP32_N` folder, copy
   `wifi_setup_secrets.example.h` to `wifi_setup_secrets.h` and set a unique,
   private 8–63 character setup password. This file is ignored by Git. Do not
   use `YOUR_SETUP_PASSWORD` or share it in screenshots.
2. Compile and upload the corresponding sketch to that feeder. The board must
   have a working ESP32 GPIO0 BOOT button. BOOT is a startup strap: never hold
   it while powering on or pressing reset. The button must be released at boot.
3. Keep the previous Wi-Fi credentials and fallback hotspot available until the
   new setup is verified. Feeder 1 also reads its older saved credentials;
   Feeders 2 and 3 use the existing firmware Wi-Fi settings until provisioned.

## Change a feeder's network

1. Turn the new 2.4 GHz Wi-Fi or phone hotspot on. It needs internet access for
   Supabase control. If the hotspot phone cannot run its hotspot while connected
   to the feeder setup network, use a second phone for the app.
2. While the app still has internet, sign in if needed. In SwineSense, open
   Settings > Change WiFi and select the feeder; leave that screen open.
3. With the motor idle and area clear, power on that feeder normally. Within
   eight seconds, hold BOOT for two seconds and release. Do not hold it while
   powering on. The firmware keeps motor outputs off during setup.
4. Join `SwineSense-Feeder-1`, `SwineSense-Feeder-2`, or
   `SwineSense-Feeder-3` from the setup phone, using that feeder's private setup
   password. If Android warns of no internet, choose to remain connected. The
   setup network is available for five minutes.
5. Return to the app and send the new network name and password. The app checks
   the feeder number before sending credentials. The feeder tries to join the
   network; if connection fails, the old saved profile is retained. If connection
   succeeds, it saves the new profile and restarts. This checks Wi-Fi association,
   not internet or Supabase access.
6. Reconnect the setup phone to the internet. Check the correct feeder's live
   heartbeat in the app. A successful save does not prove cloud connectivity.
   Feeders 2 and 3 restart disarmed and must follow their existing arming process.

If the setup network does not appear, verify the firmware and setup password were
installed on that feeder and retry the BOOT timing. If the app cannot reach the
portal, make sure the phone remains on the selected feeder's setup network; some
phones prefer mobile data when a Wi-Fi network has no internet. Do not repeatedly
reset a feeder while it is dispensing.

## Verification record

- Firmware compilation: see the current agent report for actual results.
- Physical BOOT button, Wi-Fi transition, motor safety, and cloud heartbeat:
  **NOT RUN** — requires the actual feeders and explicit hardware operation.
- First perform the demonstration on a disconnected/test setup, with feed and
  moving mechanisms secured, before using it on a farm.
