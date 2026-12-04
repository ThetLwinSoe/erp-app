// Exercises CallPlanLocalDb's sqflite-backed offline queue + plan cache (Call Plan Phase 3)
// against the VM ffi implementation - a real SQLite database, just not a platform channel one
// - rather than a browser/device, since that's what sqflite's own docs recommend for testing
// this kind of code under `flutter test`.

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:erp_sales_app/services/call_plan_local_db.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late CallPlanLocalDb db;

  setUp(() async {
    // A fresh in-memory database per test - CallPlanLocalDb is a singleton, so reset its
    // cached handle too, otherwise the second test would reuse the first test's closed db.
    db = CallPlanLocalDb.instance;
    await db.clearAll();
  });

  group('pending_actions queue', () {
    test('enqueue, list, and remove a round trip', () async {
      await db.enqueueAction(PendingAction(
        clientUuid: 'uuid-1',
        type: 'check_in',
        visitId: 11,
        callPlanId: 5,
        payload: {'clientTime': '2026-12-02T00:00:00.000Z', 'locationStatus': 'ok'},
        createdAt: DateTime(2026, 12, 2),
      ));

      final pending = await db.getPendingActions();
      expect(pending, hasLength(1));
      expect(pending.first.clientUuid, 'uuid-1');
      expect(pending.first.payload['locationStatus'], 'ok');
      expect(await db.pendingActionCount(), 1);

      await db.removeAction('uuid-1');
      expect(await db.getPendingActions(), isEmpty);
      expect(await db.pendingActionCount(), 0);
    });

    test('preserves queue order across multiple actions', () async {
      for (final uuid in ['a', 'b', 'c']) {
        await db.enqueueAction(PendingAction(
          clientUuid: uuid,
          type: 'skip',
          visitId: 1,
          callPlanId: 5,
          payload: {'reason': uuid},
          createdAt: DateTime(2026, 12, 2),
        ));
      }

      final pending = await db.getPendingActions();
      expect(pending.map((a) => a.clientUuid).toList(), ['a', 'b', 'c']);
    });

    test('a duplicate clientUuid is ignored, not double-queued', () async {
      final action = PendingAction(
        clientUuid: 'dup',
        type: 'check_in',
        visitId: 11,
        callPlanId: 5,
        payload: {},
        createdAt: DateTime(2026, 12, 2),
      );
      await db.enqueueAction(action);
      await db.enqueueAction(action);

      expect(await db.pendingActionCount(), 1);
    });

    test('markAttempt records the error without removing the row', () async {
      await db.enqueueAction(PendingAction(
        clientUuid: 'uuid-err',
        type: 'check_in',
        visitId: 11,
        callPlanId: 5,
        payload: {},
        createdAt: DateTime(2026, 12, 2),
      ));

      await db.markAttempt('uuid-err', 'network unreachable');

      final pending = await db.getPendingActions();
      expect(pending, hasLength(1));
      expect(pending.first.attempts, 1);
      expect(pending.first.lastError, 'network unreachable');
    });
  });

  group('cached_plans', () {
    test('cachePlan then getLatestCachedPlan round trips the same JSON', () async {
      final planJson = {
        'id': 5,
        'planNumber': 'CP-5-20261202-0001',
        'planDate': '2026-12-02',
        'status': 'approved',
        'visits': [
          {'id': 11, 'customerId': 66, 'sequence': 1, 'status': 'planned'},
        ],
      };

      await db.cachePlan(planJson);
      final cached = await db.getLatestCachedPlan();

      expect(cached, isNotNull);
      expect(cached!['id'], 5);
      expect(cached['status'], 'approved');
      expect((cached['visits'] as List), hasLength(1));
    });

    test('caching a plan again replaces the previous cached copy for the same id', () async {
      await db.cachePlan({'id': 5, 'planDate': '2026-12-02', 'status': 'approved', 'visits': []});
      await db.cachePlan({'id': 5, 'planDate': '2026-12-02', 'status': 'in_progress', 'visits': []});

      final cached = await db.getLatestCachedPlan();
      expect(cached!['status'], 'in_progress');
    });

    test('clearAll empties both tables', () async {
      await db.enqueueAction(PendingAction(
        clientUuid: 'uuid-clear',
        type: 'skip',
        visitId: 1,
        callPlanId: 5,
        payload: {},
        createdAt: DateTime(2026, 12, 2),
      ));
      await db.cachePlan({'id': 5, 'planDate': '2026-12-02', 'status': 'approved', 'visits': []});

      await db.clearAll();

      expect(await db.pendingActionCount(), 0);
      expect(await db.getLatestCachedPlan(), isNull);
    });
  });
}
