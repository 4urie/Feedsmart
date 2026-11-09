#include "../FeedSmart_ESP32_1/portion_control.h"
#include <cassert>
#include <cstring>

int main() {
  using namespace portion;
  assert(validate(7000, 500) == nullptr);
  assert(validate(500, 500) != nullptr);
  assert(validate(NAN, 500) != nullptr);
  assert(validate(7000, 0) != nullptr);
  assert(validate(7000, 2001) != nullptr);
  assert(validate(10000, 500) != nullptr);
  assert(fault(7000, 6500, 10000, 100) == nullptr);
  assert(!strcmp(fault(7000, NAN, 1000, 0), "scale unavailable"));
  assert(!strcmp(fault(7000, 6900, 30000, 0), "time limit reached"));
  assert(!strcmp(fault(7000, 7100, 1000, 0), "weight increased during feeding"));
  assert(!strcmp(fault(7000, 7000, 8000, 8000), "no feed flow"));
  assert(fault(7000, -1, 1000, 0) != nullptr);
  assert(pulseMs(500) == 200);
  assert(pulseMs(100) == 60);
}
