# SwineSense IT411 widget test revision report

On 4 December 2026 (Singapore), the SwineSense Flutter suite reproduced the previously reported 206 passes and 5 failures. All five came from outdated widget test expectations. After correcting two test files, the same full-suite command passed all 211 tests. The results cover Flutter widget rendering with mock telemetry. Physical hopper capacity and live ESP32 readings were outside this run.

## Execution evidence

The working tree was based on Git revision `bb9440f`. Tests ran on Windows with Flutter 3.50.0 stable and Dart 3.14.0. The original historical totals were supplied by the project team. The before log below is an independent reproduction on this checkout.

| Run | Command | Final expanded reporter output | Exit |
| --- | --- | --- | --- |
| Full suite before corrections | `flutter test --reporter expanded` | `00:34 +206 -5: Some tests failed.` | 1 |
| Targeted retest after corrections | `flutter test --reporter expanded test/cage_feed_level_test.dart test/farm_art_test.dart` | `00:02 +11: All tests passed!` | 0 |
| Full suite after corrections | `flutter test --reporter expanded` | `00:34 +211: All tests passed!` | 0 |

[Full baseline output](before.txt) · [Targeted retest output](targeted.txt) · [Full retest output](after.txt)

## Original failed records

Letters A through E identify individual widget tests within the instructor's two case IDs. Locations below identify the first failed assertion in the baseline source. Each assertion required exactly one matching text widget. Flutter stopped that test at the first failed assertion.

| Record | Original status | Exact test name | File and baseline line | Expected text at first failure | Actual finder result |
| --- | --- | --- | --- | --- | --- |
| A · IT411-22 | FAILED | offline feeder hides cached weight and recovers on its heartbeat | `test/cage_feed_level_test.dart:87` | `4.50 / 9 kg  (50%)` after a fresh heartbeat | 0 matches |
| B · IT411-22 | FAILED | each assigned feeder shows its own weight and capacity | `test/cage_feed_level_test.dart:234` | `Feed: 4.50 / 9 kg (50%)` for Feeder 1 | 0 matches |
| C · IT411-22 | FAILED | cage card uses live hopper weight and updates | `test/cage_feed_level_test.dart:279` | `Feed: 4.50 / 9 kg (50%)` after a fresh 4.5 kg sample | 0 matches |
| D · IT411-22 | FAILED | detail shows real weight and flags readings over capacity | `test/cage_feed_level_test.dart:312` | `10.00 / 9 kg  (100%)` on the detail card | 0 matches |
| E · IT411-23 | FAILED | illustrated sensor tiles retain readings at 320px | `test/farm_art_test.dart:43` | standalone `80%` | 0 matches |

## Root causes and corrective actions

The feeder domain changed in commit `7819231`. It replaced the 9 kg capacity for Feeders 1 and 2 and the 5 kg capacity for Feeder 3 with a common 8 kg capacity. The cage list and detail card both use that domain value. The detail card retains the measured weight even when the progress indicator reaches its 100% limit. [Feeder capacity](../../lib/features/feeding/domain/feeder_target.dart) · [Cage list](../../lib/features/cages/presentation/cages_screen.dart) · [Feeder card](../../lib/features/cages/presentation/feeder1_level.dart)

| Record | Classification | Correction and rationale |
| --- | --- | --- |
| A | Incorrect test expectation | Updated the offline exclusion and recovery label to the current capacity. A fresh heartbeat restores 4.50 kg, which rounds from 56.25% to 56%. The offline message, hidden bar and null fraction checks still run. |
| B | Incorrect test expectation | Recalculated each assigned feeder independently. The three samples are 4.50, 2.25 and 2.50 kg. Against 8 kg they round to 56%, 28% and 31%. The Feeder 3 progress value must equal exactly 0.3125. |
| C | Incorrect test expectation and full-hopper fixture | Updated the first weight label and changed the full-hopper sample from 9 kg to 8 kg to keep testing the exact full boundary. Retained the stale-sample transition. |
| D | Incorrect test expectation | Kept the 10 kg sample. Updated the capacity in the detail label and warning to 8 kg. Both cage assignments must still display the actual 10 kg reading and a capped percentage. |
| E | Incorrect test expectation and telemetry fixture | The original fixture supplied 80 as the generic sensor feed percentage and explicitly supplied a null hopper weight. The hub obtains feeder levels from fresh hopper weights and renders the percentage inside the weight label. The original fixture therefore produced “Feed level unavailable.” Supplied a fresh 6.4 kg reading and a deliberately different generic value of 17. Fixed the missing-water input and asserted its current message. Kept the 320 × 640 viewport and checked that each required label is hit-testable, scrolling to the hopper label. |

The sensor screen uses separate sources for shared water, temperature and feed. A null live-water value with no offline indication yields “No water reading.” The temperature fixture yields “25.0 C.” [Sensor hub](../../lib/features/sensors/presentation/sensors_hub_screen.dart) · [Telemetry providers](../../lib/features/iot/iot_providers.dart)

## Separate retesting records

Each result below comes from the targeted run. The full suite then ran the same five tests again.

| Retest | Original record | Verified output and behavior | New status |
| --- | --- | --- | --- |
| RT-A | A · IT411-22 | Offline hides the cached weight and bar. A fresh heartbeat restores `4.50 / 8 kg  (56%)` and clears the offline indication. | PASSED |
| RT-B | B · IT411-22 | The three cage rows show `4.50 / 8 kg (56%)`, `2.25 / 8 kg (28%)` and `2.50 / 8 kg (31%)`, each with the Feed prefix. Feeder 3 detail shows the corresponding reading and a 0.3125 progress fraction. | PASSED |
| RT-C | C · IT411-22 | Cage label updates from `Feed: 4.50 / 8 kg (56%)` to `Feed: 8.00 / 8 kg (100%)`. A sample two minutes old yields `Feed: Unavailable`. | PASSED |
| RT-D | D · IT411-22 | Detail shows `10.00 / 8 kg  (100%)` and `Reading exceeds the 8 kg capacity.`. The reading also appears after reassigning Feeder 1 to cage 2. | PASSED |
| RT-E | E · IT411-23 | At 320 logical pixels wide, `No water reading`, `25.0 C` and `6.40 / 8 kg  (80%)` are hit-testable in their checked scroll positions. The framework exception check passes. | PASSED |

## Modified files and screenshots

The two source edits are in [cage_feed_level_test.dart](../../test/cage_feed_level_test.dart) and [farm_art_test.dart](../../test/farm_art_test.dart). All expectations use literal reference values so an incorrect capacity or percentage in application code can still fail the suite. The added evidence files are this report, three expanded reporter logs and two PNGs.

The screenshots are actual Flutter widget renders from separate capture runs using the baseline and corrected sensor fixtures. Both use a 320 × 640 logical viewport at pixel ratio 1 and a readable text font for capture. The corrected view is scrolled to the feed card. Some app-bar and icon glyphs use the test renderer's placeholders. The images document the sensor case. The cage cases have assertion and reporter evidence. All requested automated retests are verified.

**Original sensor fixture**

![Baseline sensor hub at 320 pixels](sensor-before.png)

**Corrected sensor fixture**

![Retested sensor hub at 320 pixels](sensor-after.png)
