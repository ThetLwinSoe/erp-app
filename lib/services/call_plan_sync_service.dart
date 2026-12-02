import 'call_plan_local_db.dart';
import 'call_plan_service.dart';

/// The backend's fixed fallback message for a non-operational sync error (see
/// CallPlansService.processSyncActions) - unlike a fail()-thrown rejection's own specific
/// message (e.g. "already checked in"), this one can be transient (a DB hiccup, a race),
/// and it's the only signal the API gives the client to tell the two apart.
const _kTransientFailureMessage = 'This action could not be processed';

/// Ceiling on retries for a rejection that keeps matching [_kTransientFailureMessage] - if the
/// underlying cause isn't actually transient (a deterministic bug the backend's catch-all
/// happens to also stringify this way), retrying it forever would otherwise leave it "pending"
/// indefinitely with no visible explanation. Once hit, the action is dropped and surfaced like
/// any other permanent rejection instead of kept queued.
const _kMaxTransientAttempts = 5;

/// One action's outcome from a sync batch, as the caller needs it: whether it's worth
/// re-fetching the plan (something actually changed server-side, or a queued action was
/// permanently rejected and its optimistic patch needs reconciling) and any message to surface.
class SyncOutcome {
  final int syncedCount;
  final List<String> failureMessages;
  final bool networkError;

  const SyncOutcome({this.syncedCount = 0, this.failureMessages = const [], this.networkError = false});

  bool get anythingSynced => syncedCount > 0;
  bool get hasFailures => failureMessages.isNotEmpty;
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

      // So the transient-retry ceiling below can read each action's attempt count as it stood
      // *before* this batch's markAttempt calls increment it.
      final actionsByUuid = {for (final a in actions) a.clientUuid: a};

      var syncedCount = 0;
      final failures = <String>[];

      for (final actionResult in result.data!) {
        final clientUuid = actionResult['clientUuid'] as String;
        if (actionResult['ok'] == true) {
          await _db.removeAction(clientUuid);
          syncedCount++;
          continue;
        }

        final message = actionResult['message'] as String? ?? 'Sync failed';
        await _db.markAttempt(clientUuid, message);

        if (message == _kTransientFailureMessage) {
          final attemptsSoFar = (actionsByUuid[clientUuid]?.attempts ?? 0) + 1;
          if (attemptsSoFar < _kMaxTransientAttempts) {
            // The backend couldn't tell us why (a non-operational error) - may be transient,
            // so keep it queued for the next trigger (app resume, connectivity regained,
            // pull-to-refresh) instead of silently dropping a real pending action.
            continue;
          }
          // Kept failing the same way for $_kMaxTransientAttempts attempts straight - not
          // actually transient, so stop retrying forever and surface it like a permanent
          // rejection instead of leaving it invisibly "pending".
          await _db.removeAction(clientUuid);
          failures.add('This action kept failing and was given up on: $message');
          continue;
        }

        // A fail()-thrown rejection carries its own specific, intentional message (e.g.
        // "already checked in") and is permanent - retrying it forever would never
        // succeed, so drop it from the queue and surface it instead.
        await _db.removeAction(clientUuid);
        failures.add(message);
      }

      return SyncOutcome(syncedCount: syncedCount, failureMessages: failures);
    } catch (_) {
      return const SyncOutcome(networkError: true);
    } finally {
      _syncing = false;
    }
  }
}
