#include "../FeedSmart_ESP32_1/scale_settings.h"
#include <cassert>
#include <cstring>
#include <limits>

int main() {
  using namespace scaleSettings;
  const auto saved = make(123456, 210.71f);
  assert(valid(saved));
  // Restore serialized settings while a 1.1 kg load is still present.
  unsigned char flash[sizeof(Record)];
  memcpy(flash, &saved, sizeof(saved));
  Record rebooted{};
  memcpy(&rebooted, flash, sizeof(rebooted));
  assert(valid(rebooted));
  const double loadedRaw = saved.offset + 1100 * saved.factor;
  const double restoredGrams = (loadedRaw - rebooted.offset) / rebooted.factor;
  assert(fabs(restoredGrams - 1100) < 0.001);
  // Every single-byte corruption must fail, including in the checksum.
  for (unsigned i = 0; i < sizeof(Record); ++i) {
    auto corrupted = saved;
    reinterpret_cast<unsigned char*>(&corrupted)[i] ^= 1;
    assert(!valid(corrupted));
  }
  assert(!valid(Record{}));
  auto unknown = saved;
  unknown.format++;
  unknown.checksum = checksum(unknown);
  assert(!valid(unknown));
  assert(!valid(make(0, 0)));
  assert(!valid(make(0, std::numeric_limits<float>::quiet_NaN())));
  assert(!valid(make(0, std::numeric_limits<float>::infinity())));
  assert(!valid(make(8388608, 210.71f)));
  assert(valid(make(-1000, -210.71f)));
}
