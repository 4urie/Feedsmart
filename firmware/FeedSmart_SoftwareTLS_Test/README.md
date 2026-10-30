# Temporary software TLS test for ESP32 #2

This diagnostic uses ESP_SSLClient 3.1.3 and its BearSSL software TLS engine.
It uses ESP32 #2's credentials and root CA. Its own `USE_HOTSPOT` flag selects
the diagnostic network; production feeders switch automatically. Keep
both folders in their existing locations; `hotspot_secrets.h` and `secrets.h`
are private, Git-ignored files.

1. Turn off the 12 V motor supply and connect ESP32 #2 by USB.
2. Open `FeedSmart_SoftwareTLS_Test.ino` in Arduino IDE. Select ESP32 Dev Module
   and board #2's port. Install ESP_SSLClient 3.1.3 if the library is missing.
3. Use the existing partition scheme. Keep **Erase All Flash Before Sketch
   Upload** disabled so the previously stored calibration is not erased.
4. Upload, open Serial Monitor at 115200 baud with Newline, and send `status`.
   Wait until Wi-Fi is connected and the clock is synchronized.
5. Send `softtls` once and wait for `Software TLS test finished`.

The test first checks a public software AES test vector. It then attempts a
verified TLS 1.2 connection with the configured trusted root, tries again with
an intentionally unrelated CA, and retries with the trusted root. Success is:

```text
Software AES known-answer test: PASS
Software TLS trusted CA: VERIFIED
Software TLS unrelated CA: REJECTED
Software TLS trusted CA retry: VERIFIED
Software TLS test: PASS. Trusted connection works and unrelated CA was rejected.
```

If the unrelated CA is accepted or the final retry fails, do not use this as a
workaround. A failed connection with the unrelated CA alone is not definitive:
an interrupted network can also cause failure. The two trusted-CA connections
help assess that limitation. The test does not send an API key or feed command.

This temporarily replaces the feeding sketch and holds GPIO 25/27/14 low. It
does not access the feeder calibration or issue a motor command; the feeder will
not send heartbeats while this test sketch is installed. After the test, re-upload
`../FeedSmart_ESP32_2/FeedSmart_ESP32_2.ino` to restore the feeding firmware.
The normal sketch still uses the original hardware-accelerated TLS path until a
separate software TLS integration is prepared and verified.

The existing AES-128 and AES-GCM tests failing indicates a hardware-accelerated
cryptography or firmware issue. Even if software TLS succeeds, investigate or
replace the affected controller before relying on it for farm operations.
