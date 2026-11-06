#pragma once
#include <freertos/FreeRTOS.h>
#include <freertos/semphr.h>

// Bound concurrent TLS memory use; never used by the pump-control task.
static SemaphoreHandle_t cloudRequestMutex = nullptr;
class CloudRequestGuard {
 public:
  CloudRequestGuard() { acquire(); }
  ~CloudRequestGuard() { release(); }
  bool acquire() {
    if (!held_ && cloudRequestMutex) {
      held_ = xSemaphoreTake(cloudRequestMutex, portMAX_DELAY) == pdTRUE;
    }
    return held_;
  }
  explicit operator bool() const { return held_; }
  void release() {
    if (held_) { xSemaphoreGive(cloudRequestMutex); held_ = false; }
  }
  CloudRequestGuard(const CloudRequestGuard&) = delete;
  CloudRequestGuard& operator=(const CloudRequestGuard&) = delete;
 private:
  bool held_ = false;
};
