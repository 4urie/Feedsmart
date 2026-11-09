#pragma once
#include <stdint.h>
#include <math.h>

namespace scaleSettings {
constexpr uint32_t version = 0x53430101;
struct Record {
  uint32_t format;
  int32_t offset;
  float factor;
  uint32_t checksum;
};
static_assert(sizeof(Record) == 16, "Scale record layout changed");
inline uint32_t checksum(const Record& record) {
  const auto* bytes = reinterpret_cast<const uint8_t*>(&record);
  uint32_t value = 2166136261u;
  for (unsigned i = 0; i < 12; ++i) value = (value ^ bytes[i]) * 16777619u;
  return value;
}
inline Record make(int32_t offset, float factor) {
  Record record{version, offset, factor, 0};
  record.checksum = checksum(record);
  return record;
}
inline bool valid(const Record& record) {
  return record.format == version && record.checksum == checksum(record) &&
    record.offset >= -8388608 && record.offset <= 8388607 &&
    isfinite(record.factor) && fabs(record.factor) >= 0.001 &&
    fabs(record.factor) <= 1000000;
}
}
