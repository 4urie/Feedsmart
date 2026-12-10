# SwineSense Flutter QA evidence

4 December 2026, Singapore. Baseline commit `bb9440fae7d2821f0395540b7934e3c3aa2b4894`. Windows, Flutter 3.50.0, Dart 3.14.0, Playwright with desktop Chrome (Chromium 158.0.8127.37), device scale factor 1.

## 1. Reproduce the baseline

A detached checkout used the committed tests, offline package restore, a local placeholder .env and mock data. The complete run of `flutter test --no-pub --reporter expanded` exited 1 with **206 passed and 5 failed**. Four failures were cage checks. The fifth was the separate 320 px sensor check. This is a new reproduction of the original tests. [Complete terminal output](before/flutter-test.txt)

## 2. Inspect the browser checkpoints

The local development server served a debug Flutter web build on 127.0.0.1. A dedicated entry point mounted the application's real widgets with in-memory preferences and controlled Riverpod inputs. No cloud initialization ran. Playwright blocked external requests. Each capture used a new browser context. Cage screenshots show the state at the first failed assertion. The widget tests exercise the transitions leading into and out of those states.

| Checkpoint | Viewport | Baseline | Retest |
| --- | --- | --- | --- |
| Feeder 2 after heartbeat recovery | 800 x 600 | [Before](before/A.png) | [After](after/A.png) |
| Assigned cage rows | 320 x 700 | [Before](before/B.png) | [After](after/B.png) |
| Cage after fresh 4.5 kg sample | 800 x 600 | [Before](before/C.png) | [After](after/C.png) |
| Detail with 10 kg sample | 800 x 600 | [Before](before/D.png) | [After](after/D.png) |
| Sensor, null hopper weight and generic 80 | 320 x 640 | [Before](before/sensor-null.png) | [After](after/sensor-null.png) |
| Sensor, fresh 6.4 kg and generic 17 | 320 x 640 | [Before](before/sensor-weight.png) | [After](after/sensor-weight.png) |

Both sensor captures scroll 250 CSS pixels into the feed section. With no weight, the first card reads **Feed level unavailable**. With 6.4 kg, **6.40 / 8 kg (80%)** is visible in both phases. A width-induced disappearance could not be reproduced. Before and after use the same input for each row. The controlled fresh-weight row additionally verifies the original app already rendered the percentage.

[Baseline browser observations](before/browser-observations.json) ? [Retest browser observations](after/browser-observations.json) ? [Flutter fixture](source_corrections/qa_fixture.dart) ? [Playwright capture script](source_corrections/capture.cjs)

## 3. Diagnose and correct the source



Letters A through E identify individual widget tests within the instructor's two case IDs. Locations below identify the first failed assertion in the baseline source. Each assertion required exactly one matching text widget. Flutter stopped that test at the first failed assertion.

| Record | Original status | Exact test name | File and baseline line | Expected text at first failure | Actual finder result |
| --- | --- | --- | --- | --- | --- |
| A · IT411-22 | FAILED | offline feeder hides cached weight and recovers on its heartbeat | `test/cage_feed_level_test.dart:87` | `4.50 / 9 kg  (50%)` after a fresh heartbeat | 0 matches |
| B · IT411-22 | FAILED | each assigned feeder shows its own weight and capacity | `test/cage_feed_level_test.dart:234` | `Feed: 4.50 / 9 kg (50%)` for Feeder 1 | 0 matches |
| C · IT411-22 | FAILED | cage card uses live hopper weight and updates | `test/cage_feed_level_test.dart:279` | `Feed: 4.50 / 9 kg (50%)` after a fresh 4.5 kg sample | 0 matches |
| D · IT411-22 | FAILED | detail shows real weight and flags readings over capacity | `test/cage_feed_level_test.dart:312` | `10.00 / 9 kg  (100%)` on the detail card | 0 matches |
| E · IT411-23 | FAILED | illustrated sensor tiles retain readings at 320px | `test/farm_art_test.dart:43` | standalone `80%` | 0 matches |

## Root causes and corrective actions

The feeder domain changed in commit `7819231`. It replaced the 9 kg capacity for Feeders 1 and 2 and the 5 kg capacity for Feeder 3 with a common 8 kg capacity. The cage list and detail card both use that domain value. The detail card retains the measured weight even when the progress indicator reaches its 100% limit. [Feeder capacity](../lib/features/feeding/domain/feeder_target.dart) · [Cage list](../lib/features/cages/presentation/cages_screen.dart) · [Feeder card](../lib/features/cages/presentation/feeder1_level.dart)

| Record | Classification | Correction and rationale |
| --- | --- | --- |
| A | Incorrect test expectation | Updated the offline exclusion and recovery label to the current capacity. A fresh heartbeat restores 4.50 kg, which rounds from 56.25% to 56%. The offline message, hidden bar and null fraction checks still run. |
| B | Incorrect test expectation | Recalculated each assigned feeder independently. The three samples are 4.50, 2.25 and 2.50 kg. Against 8 kg they round to 56%, 28% and 31%. The Feeder 3 progress value must equal exactly 0.3125. |
| C | Incorrect test expectation and full-hopper fixture | Updated the first weight label and changed the full-hopper sample from 9 kg to 8 kg to keep testing the exact full boundary. Retained the stale-sample transition. |
| D | Incorrect test expectation | Kept the 10 kg sample. Updated the capacity in the detail label and warning to 8 kg. Both cage assignments must still display the actual 10 kg reading and a capped percentage. |
| E | Incorrect test expectation and telemetry fixture | The original fixture supplied 80 as the generic sensor feed percentage and explicitly supplied a null hopper weight. The hub obtains feeder levels from fresh hopper weights and renders the percentage inside the weight label. The original fixture therefore produced “Feed level unavailable.” Supplied a fresh 6.4 kg reading and a deliberately different generic value of 17. Fixed the missing-water input and asserted its current message. Kept the 320 × 640 viewport and checked that each required label is hit-testable, scrolling to the hopper label. |

The sensor screen uses separate sources for shared water, temperature and feed. A null live-water value with no offline indication yields “No water reading.” The temperature fixture yields “25.0 C.” [Sensor hub](../lib/features/sensors/presentation/sensors_hub_screen.dart) · [Telemetry providers](../lib/features/iot/iot_providers.dart)

## Separate retesting records

The fresh full-suite retest included all five cases.

| Retest | Original record | Verified output and behavior | New status |
| --- | --- | --- | --- |
| RT-A | A · IT411-22 | Offline hides the cached weight and bar. A fresh heartbeat restores `4.50 / 8 kg  (56%)` and clears the offline indication. | PASSED |
| RT-B | B · IT411-22 | The three cage rows show `4.50 / 8 kg (56%)`, `2.25 / 8 kg (28%)` and `2.50 / 8 kg (31%)`, each with the Feed prefix. Feeder 3 detail shows the corresponding reading and a 0.3125 progress fraction. | PASSED |
| RT-C | C · IT411-22 | Cage label updates from `Feed: 4.50 / 8 kg (56%)` to `Feed: 8.00 / 8 kg (100%)`. A sample two minutes old yields `Feed: Unavailable`. | PASSED |
| RT-D | D · IT411-22 | Detail shows `10.00 / 8 kg  (100%)` and `Reading exceeds the 8 kg capacity.`. The reading also appears after reassigning Feeder 1 to cage 2. | PASSED |
| RT-E | E · IT411-23 | At 320 logical pixels wide, `No water reading`, `25.0 C` and `6.40 / 8 kg  (80%)` are hit-testable in their checked scroll positions. The framework exception check passes. | PASSED |


### Source locations and exact changes

The capacity constant and getter are in `lib/features/feeding/domain/feeder_target.dart:16-17`. A and D use `lib/features/cages/presentation/feeder1_level.dart:52-55,117-125`. B and C use `lib/features/cages/presentation/cages_screen.dart:126-129,226`. E mounts the same feeder card at `lib/features/sensors/presentation/sensors_hub_screen.dart:132`. The provider selection is in `lib/features/iot/iot_providers.dart:383`, and the card's unavailable and weight labels are in `feeder1_level.dart:113-117`.

The working project already contained corrections to the two test files. After baseline tests and browser captures finished, those corrections were applied to the isolated checkout. The exact original and corrected snippets are paired as removed and added lines in the [source diff](source_corrections/widget-tests.diff). The full suite retained 211 tests. The corrected checks still require exact labels, a precise progress fraction, offline and stale states, and visible sensor readings.

## 4. Retest

The same full-suite command exited 0 with **211 passed**. Playwright then captured every scene again from the same web build. Only test source changed, so that build contains the applicable runtime code for both phases. All screenshots are browser captures of the running Flutter widgets. [Complete retest output](after/flutter-test.txt)
