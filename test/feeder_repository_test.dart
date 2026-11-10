import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'support/feeder_test_backend.dart';

void main() {
  late FeederTestBackend backend;
  late FeederRepository repository;
  setUp(() async {
    backend = FeederTestBackend();
    repository = FeederRepository(backend.client);
    await backend.signIn();
  });
  tearDown(() async => backend.client.dispose());

  test(
    'reads the last settled amount separately from an unknown final amount',
    () async {
      backend.assignedId = 'feeder_2';
      backend.status = 'failed';
      backend.requestedGrams = 300;
      backend.lastSettledGrams = 148.6;
      final snapshot = await repository.fetchStatus(FeederTarget.all[1]);
      expect(snapshot.lastSettledGrams, 148.6);
      expect(snapshot.atTime(DateTime.now()).lastSettledGrams, 148.6);
      expect(snapshot.dispensedGrams, isNull);
      expect(snapshot.quantityResult, isNull);
    },
  );

  test(
    'reads the requested and measured amounts from the same command',
    () async {
      backend.status = 'failed';
      backend.requestedGrams = 300;
      backend.dispensedGrams = 267.4;
      backend.resultReason = 'no feed flow';
      final snapshot = await repository.fetchStatus(FeederTarget.all.first);
      expect(snapshot.requestedGrams, 300);
      expect(snapshot.dispensedGrams, 267.4);
      expect(snapshot.isPartial, isTrue);
    },
  );

  test('Feeder 1 requests half a kilo with a fixed safety deadline', () async {
    backend.assignedId = 'feeder1';
    await repository.enqueue(cageId: 'cage', grams: 500);
    expect(backend.inserts.single['grams'], 500);
    expect(backend.inserts.single['duration_seconds'], 30);
  });

  test('Feeder 1 rejects old firmware and invalid portions', () async {
    backend.assignedId = 'feeder1';
    backend.firmwareVersion = 'feedsmart-ap-1.2.2-cooling';
    await expectLater(
      repository.enqueue(cageId: 'cage', grams: 500),
      throwsFormatException,
    );
    backend.firmwareVersion = 'feedsmart-weight-1.0';
    for (final grams in [0, 19, 2001]) {
      await expectLater(
        repository.enqueue(cageId: 'cage', grams: grams),
        throwsFormatException,
      );
    }
    expect(backend.inserts, isEmpty);
  });

  test('Feeder 1 blocks portions until scale setup is saved', () async {
    backend.assignedId = 'feeder1';
    backend.calibrated = false;
    await expectLater(
      repository.enqueue(cageId: 'cage', grams: 500),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Scale setup required'),
        ),
      ),
    );
    expect(backend.inserts, isEmpty);
    backend.calibrated = true;
    await repository.enqueue(cageId: 'cage', grams: 500);
    expect(backend.inserts.single['grams'], 500);
  });

  for (final target in FeederTarget.all) {
    test('${target.label} command reaches only its assigned ESP32', () async {
      backend.assignedId = target.feederId;
      await repository.enqueue(
        cageId: 'selected-cage',
        expectedFeederId: target.feederId,
        grams: 75,
      );
      expect(backend.inserts.single['device_id'], target.deviceId);
      expect(backend.inserts.single['feeder_id'], target.feederId);
      expect(backend.inserts.single['cage_id'], 'selected-cage');
      expect(backend.inserts.single['grams'], 75);
      expect(backend.inserts.single['status'], 'pending');
      expect(backend.queriedDevices, everyElement('eq.${target.deviceId}'));
    });
  }

  for (final feeder in ['feeder_2', 'feeder_3']) {
    test('$feeder requires updated firmware for measured portions', () async {
      backend.assignedId = feeder;
      backend.firmwareVersion = 'single-feeder-cloud-1.2';
      await expectLater(
        repository.enqueue(cageId: 'cage', grams: 300),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Update Feeder'),
          ),
        ),
      );
      expect(backend.inserts, isEmpty);
    });

    test('$feeder exposes the measured quantity outcome', () async {
      backend.assignedId = feeder;
      backend.status = 'done';
      backend.requestedGrams = 300;
      backend.dispensedGrams = 280;
      final target = FeederTarget.fromId(feeder)!;
      expect((await repository.fetchStatus(target)).quantityResult, 'Success');
      backend.status = 'failed';
      backend.dispensedGrams = 321;
      expect((await repository.fetchStatus(target)).quantityResult, 'Overfed');
      backend.dispensedGrams = null;
      expect((await repository.fetchStatus(target)).quantityResult, isNull);
    });
  }

  test(
    'schedule without a supplied feeder ID resolves the saved cage assignment',
    () async {
      backend.assignedId = 'feeder_2';
      await repository.enqueue(cageId: 'scheduled-cage', grams: 400);
      expect(backend.inserts.single['device_id'], 'esp32_2');
    },
  );

  for (final feeder in ['feeder_2', 'feeder_3']) {
    test('$feeder requires calibration before a gram portion', () async {
      backend.assignedId = feeder;
      backend.calibrated = false;
      backend.mode = 'unset';
      await expectLater(
        repository.enqueue(cageId: 'cage', grams: 500),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Scale setup required'),
          ),
        ),
      );
      expect(backend.inserts, isEmpty);
      backend.calibrated = true;
      backend.mode = 'hopper';
      await repository.enqueue(cageId: 'cage', grams: 500);
      expect(backend.inserts.single['grams'], 500);
    });
  }

  test('unknown feeder never falls back to Feeder 1', () async {
    backend.assignedId = 'misspelled-feeder';
    await expectLater(
      repository.enqueue(cageId: 'cage'),
      throwsFormatException,
    );
    expect(backend.inserts, isEmpty);
  });

  test('changed assignment cannot silently run a different motor', () async {
    backend.assignedId = 'feeder_2';
    await expectLater(
      repository.enqueue(cageId: 'cage', expectedFeederId: 'feeder_3'),
      throwsFormatException,
    );
    expect(backend.inserts, isEmpty);
  });

  test(
    'offline, disarmed and unset calibrated scale cannot receive portions',
    () async {
      backend.online = false;
      await expectLater(
        repository.enqueue(cageId: 'cage'),
        throwsFormatException,
      );
      backend.online = true;
      backend.armed = false;
      await expectLater(
        repository.enqueue(cageId: 'cage'),
        throwsFormatException,
      );
      backend.armed = true;
      backend.mode = 'unset';
      await expectLater(
        repository.enqueue(cageId: 'cage'),
        throwsFormatException,
      );
      expect(backend.inserts, isEmpty);
    },
  );

  test(
    'second command is rejected until the previous command finishes',
    () async {
      await repository.enqueue(cageId: 'cage');
      await expectLater(
        repository.enqueue(cageId: 'cage'),
        throwsFormatException,
      );
      backend.status = 'done';
      await repository.enqueue(cageId: 'cage');
      expect(backend.inserts, hasLength(2));
    },
  );

  test('failed status fetch does not enqueue a command', () async {
    backend.statusFails = true;
    await expectLater(repository.enqueue(cageId: 'cage'), throwsA(anything));
    expect(backend.inserts, isEmpty);
  });

  test('portion outside firmware limits is rejected', () async {
    for (final grams in [0, 19, 2001]) {
      await expectLater(
        repository.enqueue(cageId: 'cage', grams: grams),
        throwsFormatException,
      );
    }
    expect(backend.inserts, isEmpty);
  });
}
