#pragma once
#include <atomic>
#include <freertos/FreeRTOS.h>
#include <freertos/semphr.h>

// Bound concurrent TLS memory use; never used by the pump-control task.
static SemaphoreHandle_t cloudRequestMutex = nullptr;
static std::atomic<uint32_t> maxCloudWaitMs{0}, maxCloudHeldMs{0};
inline void recordCloudMaximum(std::atomic<uint32_t>& maximum, uint32_t value) {
  uint32_t previous = maximum.load();
  while (previous < value && !maximum.compare_exchange_weak(previous, value)) {}
}
class CloudRequestGuard {
 public:
  CloudRequestGuard() { acquire(); }
  ~CloudRequestGuard() { release(); }
  bool acquire() {
    if (!held_ && cloudRequestMutex) {
      const uint32_t waitAt = millis();
      held_ = xSemaphoreTake(cloudRequestMutex, portMAX_DELAY) == pdTRUE;
      recordCloudMaximum(maxCloudWaitMs, millis() - waitAt);
      heldAt_ = millis();
    }
    return held_;
  }
  explicit operator bool() const { return held_; }
  void release() {
    if (held_) {
      recordCloudMaximum(maxCloudHeldMs, millis() - heldAt_);
      xSemaphoreGive(cloudRequestMutex); held_ = false;
    }
  }
  CloudRequestGuard(const CloudRequestGuard&) = delete;
  CloudRequestGuard& operator=(const CloudRequestGuard&) = delete;
 private:
  bool held_ = false;
  uint32_t heldAt_ = 0;
};
