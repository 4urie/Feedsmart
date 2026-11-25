#pragma once

// Lookup, heartbeat and telemetry share one HTTPS exchange. The optional claim
// reuses that connection under the same mutex; no TLS client survives release.
void serviceFeederCommands() {
  if (millis() - lastPoll < pollInterval) return;
  struct FinishedPoll { ~FinishedPoll() { lastPoll = millis(); } } finishedPoll;
  if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) return;
  if (pendingPortionId.length()) { flushPortionResult(); return; }

  JsonDocument body;
  body["p_boot_id"] = controlBootId;
  body["p_feeding_enabled"] = feedingEnabled.load();
  JsonObject snapshot = body["p_snapshot"].to<JsonObject>();
  snapshot["calibrated"] = scaleTared.load();
  snapshot["wifi_rssi"] = WiFi.RSSI();
  bool saveHistory = false, sentSnapshot = false;
  double ambient = NAN, object = NAN, feed = NAN;
  if (millis() - lastCurrentAt >= currentInterval) {
    portENTER_CRITICAL(&sensorSnapshotMux);
    const uint32_t now = millis();
    ambient = latestAmbientC;
    object = latestObjectC;
    feed = isfinite(latestFeedKg) && uint32_t(now - latestWeightAt) <= 5000 && isfinite(latestDisplayKg)
      ? fmax(0.0, latestDisplayKg) : NAN;
    const bool fresh = sensorSnapshotReady && uint32_t(now - latestSensorAt) <= 1000 &&
      uint32_t(now - latestTemperatureAt) < cooling::temperatureTimeoutMs;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (fresh && isfinite(ambient) && isfinite(object)) {
      snapshot["ambient_c"] = ambient;
      snapshot["object_c"] = object;
      if (isfinite(feed)) snapshot["feed_weight_kg"] = feed;
      else snapshot["feed_weight_kg"] = nullptr;
      const double water = coolingLatestWaterLevel();
      if (isfinite(water)) snapshot["water_level"] = water;
      else snapshot["water_level"] = nullptr;
      snapshot["sampled_at"] = isoNow();
      saveHistory = isnan(lastAmbient) || isnan(lastObject) ||
        fabs(ambient - lastAmbient) >= minTempDelta || fabs(object - lastObject) >= minTempDelta ||
        (isfinite(feed) && (isnan(lastFeedKg) || fabs(feed - lastFeedKg) >= minFeedDeltaKg)) ||
        millis() - lastTempHistoryAt >= historyInterval;
      snapshot["save_history"] = saveHistory;
      sentSnapshot = true;
    }
  }
  String payload;
  serializeJson(body, payload);
  const uint32_t waitingAt = millis();
  CloudRequestGuard guard;
  if (!guard) return;
  const uint32_t lockMs = millis() - waitingAt;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, String(supabaseUrl) + "/rest/v1/rpc/peek_feeder1_work")) return;
  http.setReuse(true);
  auto headers = [&]() {
    http.addHeader("apikey", supabaseAnonKey);
    http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
    http.addHeader("Content-Type", "application/json");
  };
  auto close = [&]() { http.setReuse(false); http.end(); tls.stop(); guard.release(); };
  headers();
  const uint32_t lookupAt = millis();
  const int code = http.POST(payload);
  const String response = http.getString();
  const uint32_t lookupMs = millis() - lookupAt;
  JsonDocument work;
  if (code != 200 || deserializeJson(work, response) || !work.is<JsonObject>()) {
    close();
    Serial.printf("Feeder work lookup failed: HTTP=%d, lock=%lu ms, request=%lu ms. Apply feeder1_fast_commands.sql before this firmware.\n",
      code, (unsigned long)lockMs, (unsigned long)lookupMs);
    return;
  }
  const char* kind = work["kind"] | "";
  if (strcmp(kind, "wait_boot") && strcmp(kind, "idle") && strcmp(kind, "feed") &&
      strcmp(kind, "control") && strcmp(kind, "wait_control") && strcmp(kind, "wait_result")) {
    close();
    Serial.println("Feeder work lookup returned an unknown response. Motor stays OFF.");
    return;
  }
  if (strcmp(kind, "wait_boot") != 0) lastHeartbeatSentAt.store(millis());
  if (sentSnapshot && (work["telemetry_saved"] | false)) {
    lastCurrentAt = millis();
    if (saveHistory) {
      lastAmbient = ambient; lastObject = object; lastFeedKg = feed;
      lastTempHistoryAt = millis();
    }
  }
  const int64_t id = work["id"] | int64_t(0);
  if (!strcmp(kind, "control")) {
    close();
    serviceFeederControl(id);
    return;
  }
  if (strcmp(kind, "feed") || id <= 0 || !feedingEnabled.load()) { close(); return; }
  const char* action = work["action"] | "";
  if (strcmp(action, "feed")) { close(); return; }
  const double grams = work["grams"] | 0.0;
  const String assigned = work["feeder_id"] | "";
  const String idString = String((long long)id);
  const uint32_t detectedAt = millis();
  // On a slow link, let active cooling refresh before spending another request
  // under this lock. Lookup is read-only for feeding, so deferral cannot replay it.
  portENTER_CRITICAL(&coolingMux);
  const bool coolingActive = coolingReport.state == cooling::State::Starting ||
                             coolingReport.state == cooling::State::Running;
  const bool coolingNeedsRefresh = !coolingCloudSeen ||
    uint32_t(millis() - coolingCloudAt) >= cooling::cloudTimeoutMs / 2;
  portEXIT_CRITICAL(&coolingMux);
  if (coolingActive && coolingNeedsRefresh) {
    close();
    Serial.println("Feeding claim deferred: let active cooling refresh on the slow connection.");
    return;
  }
  // Reserve motor ownership BEFORE claiming an app command. Jogging may run
  // with app feeding enabled; leave cloud commands pending until it finishes.
  if (localJogScheduled.load() || xSemaphoreTake(scaleOperationMutex, 0) != pdTRUE) {
    close();
    return;
  }
  struct ReleaseOperation {
    ~ReleaseOperation() { xSemaphoreGive(scaleOperationMutex); }
  } releaseOperation;
  // A relative setURL preserves same-host TLS on Arduino ESP32 3.x.
  // The full lookup body was consumed above, so no response is left in the stream.
  if (!http.setURL("/rest/v1/feed_commands?id=eq." + idString + "&device_id=eq.esp32_1&status=eq.pending")) {
    close(); return;
  }
  headers();
  http.addHeader("Prefer", "return=representation");
  const uint32_t claimAt = millis();
  const int claimCode = http.sendRequest("PATCH", "{\"status\":\"processing\"}");
  const String claimResponse = http.getString();
  const uint32_t claimMs = millis() - claimAt;
  close(); // All HTTP and TLS buffers are released before scale/motor work.
  JsonDocument claimed;
  if (claimCode != 200 || deserializeJson(claimed, claimResponse) ||
      !claimed.is<JsonArray>() || claimed.size() != 1) {
    Serial.printf("Feeding claim not confirmed: HTTP=%d, request=%lu ms. Motor stays OFF.\n", claimCode, (unsigned long)claimMs);
    return;
  }
  Serial.printf("Feeding claim accepted: poll lock=%lu ms, lookup=%lu ms, claim=%lu ms, since detection=%lu ms, queued at lookup=%llu ms.\n",
    (unsigned long)lockMs, (unsigned long)lookupMs, (unsigned long)claimMs,
    (unsigned long)(millis() - detectedAt), (unsigned long long)(work["queued_ms"] | uint64_t(0)));
  // Retain claim-once behavior and save the abort result BEFORE energizing.
  portionPending.store(true);
  pendingPortionId = idString;
  pendingPortionResult = "{\"status\":\"failed\",\"result_reason\":\"controller restarted or storage failure\"}";
  if (portionPrefs.putString("result", pendingPortionResult) == 0 ||
      portionPrefs.putString("id", pendingPortionId) == 0) return;
  if (assigned != "feeder1" && assigned != "feeder_1") {
    pendingPortionResult = "{\"status\":\"failed\",\"result_reason\":\"wrong feeder assignment\"}";
  } else {
    pendingPortionResult = dispensePortion(grams);
  }
  portionPrefs.putString("result", pendingPortionResult);
  flushPortionResult();
}
