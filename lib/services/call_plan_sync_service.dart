import 'call_plan_local_db.dart';
import 'call_plan_service.dart';

/// One action's outcome from a sync batch, as the caller needs it: whether it's worth
/// re-fetching the plan (something actually changed server-side) and any message to surface.
class SyncOutcome {
  final int syncedCount;
  final List<String> failureMessages;
  final bool networkError;

  const SyncOutcome({this.syncedCount = 0, this.failureMessages = const [], this.networkError = false});

  bool get anythingSynced => syncedCount > 0;
}

/// Replays queued offline actions against POST /call-plans/sync, in order, idempotent by each
/// action's own clientUuid (see callPlans.service.js on the backend). Only one sync attempt
/// runs at a time - the trigger points (app resume, connectivity regained, right after an
/// action is queued, pull-to-refresh) can overlap, and there's nothing to gain from racing
/// two batches of the same queue against the server at once.
class CallPlanSyncService {
  final CallPlanLocalDb _db = CallPlanLocalDb.instance;
  final CallPlanService _service = CallPlanService();

  bool _syncing = false;

  Future<SyncOutcome> trySync() async {
    if (_syncing) return const SyncOutcome();
    _syncing = true;
    try {
      final actions = await _db.getPendingActions();
      if (actions.isEmpty) return const SyncOutcome();

      final result = await _service.syncActions(actions
          .map((a) => {
                'clientUuid': a.clientUuid,
                'type': a.type,
                if (a.visitId != null) 'visitId': a.visitId,
                'callPlanId': a.callPlanId,
                'payload': a.payload,
              })
          .toList());

      if (!result.success || result.data == null) {
        // Couldn't reach the server at all (or it errored outright) - leave every row
        // queued for the next trigger.
        return const SyncOutcome(networkError: true);
      }

      var syncedCount = 0;
      final failures = <String>[];

      for (final actionResult in result.data!) {
        final clientUuid = actionResult['clientUuid'] as String;
        if (actionResult['ok'] == true) {
          await _db.removeAction(clientUuid);
          syncedCount++;
        } else {
          // A rejection from the server is permanent (e.g. the visit was changed from
          // another session in between) - retrying it forever would never succeed, so drop
          // it from the queue and surface it instead of silently retrying every sync.
          final message = actionResult['message'] as String? ?? 'Sync failed';
          await _db.markAttempt(clientUuid, message);
          await _db.removeAction(clientUuid);
          failures.add(message);
        }
      }

      return SyncOutcome(syncedCount: syncedCount, failureMessages: failures);
    } catch (_) {
      return const SyncOutcome(networkError: true);
    } finally {
      _syncing = false;
    }
  }
}
