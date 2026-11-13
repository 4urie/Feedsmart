#include "../FeedSmart_ESP32_1/motor_cutoff.h"
#include <cassert>
using namespace portion;
auto check(uint32_t now, double weight = 4900, bool valid = true,
                 bool emergency = false, uint32_t sampleAge = 0,
                 uint32_t progressAge = 0, uint32_t total = 150000) -> CutoffDecision {
    return cutoffDecision(now, 1000, 6000, 1000, total, emergency,
      valid, now - sampleAge, weight, 5000, 300, now - progressAge);
  }
int main() {
  // App enable state and scale readings are not inputs to local jogging.
  assert(localJogAllowed(false, false, true, true));
  assert(!localJogAllowed(true, false, true, true));
  assert(!localJogAllowed(false, true, true, true));
  assert(!localJogAllowed(false, false, false, true));
  assert(!localJogAllowed(false, false, true, false));
  assert(localJogBlockReason(false, false, true, true) == nullptr);
  assert(localJogBlockReason(true, false, true, true) != nullptr);
  assert(!localJogCutoff(60999, 1000, localJogMs, false).stop);
  assert(localJogCutoff(61000, 1000, localJogMs, false).stop);
  assert(localJogCutoff(59989, UINT32_MAX - 10, localJogMs, false).stop);
  assert(localJogCutoff(2000, 1000, localJogMs, true).fault == 3);
  assert(!check(6999).stop);
  // The owner may be blocked through 7489; cutoff runs at 7000 independently.
  assert(check(7000).stop && check(7000).fault == 0);
  assert(!motorTimingFault(6000, 7000 - 1000, 0));
  assert(motorTimingFault(6000, 7489 - 1000, 0));
  assert(check(1200, 4720).stop); // 280 g: stop early for falling feed.
  assert(!check(1200, 4720.1).stop);
  assert(check(1200, 4679).stop); // Overweight: never energize further.
  assert(check(1200, NAN).fault == 2);
  assert(check(1200, 4900, false).fault == 2);
  assert(check(1200, 4900, true, true).fault == 3);
  assert(check(1200, 4900, true, false, 750).fault == 2);
  assert(check(1200, 5100).fault == 5);
  assert(check(1200, -1).fault == 5);
  assert(check(1200, 4900, true, false, 0, 8000).fault == 6);
  assert(check(1200, 4900, true, false, 0, 0, 200).fault == 4);
  auto wrapped = cutoffDecision(9, UINT32_MAX - 10, 20,
    UINT32_MAX - 10, 1000, false, true, 9, 4900, 5000, 300, 9);
  assert(wrapped.stop && wrapped.fault == 0);
}
