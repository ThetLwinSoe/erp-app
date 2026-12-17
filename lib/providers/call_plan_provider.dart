import 'dart:async';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/call_plan.dart';
import '../models/customer.dart';
import '../services/call_plan_service.dart';
import '../services/call_plan_local_db.dart';
import '../services/call_plan_sync_service.dart';
import '../services/location_service.dart';

class CallPlanProvider with ChangeNotifier, WidgetsBindingObserver {
  final CallPlanService _service = CallPlanService();
  final CallPlanLocalDb _localDb = CallPlanLocalDb.instance;
  final CallPlanSyncService _syncService = CallPlanSyncService();
  final LocationService _location = LocationService();

  CallPlanProvider() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(_seedConnectivity());
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final offline = results.every((r) => r == ConnectivityResult.none);
      final wasOffline = _isOffline;
      _isOffline = offline;
      if (wasOffline && !offline) unawaited(trySync());
      notifyListeners();
    });
    unawaited(_refreshPendingCount());
  }

  // onConnectivityChanged (connectivity_plus 6.1.5) only emits on a change, not the state at
  // subscribe time - without this, a cold launch already offline would show the "online"
  // banner state until connectivity actually flips once.
  Future<void> _seedConnectivity() async {
    final results = await Connectivity().checkConnectivity();
    _isOffline = results.every((r) => r == ConnectivityResult.none);
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(trySync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySub?.cancel();
    super.dispose();
  }

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  CallPlan? _todayPlan;
  bool _isLoadingToday = false;
  String? _todayError;

  List<CallPlan> _plans = [];
  CallPlan? _selectedPlan;
  bool _isLoading = false;
  String? _errorMessage;
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalItems = 0;
  String? _dateFrom;
  String? _dateTo;
  String? _statusFilter;

  // Separate from the paginated list state above - the calendar always wants every plan
  // in the visible month in one shot, not a page of them, and switching List/Calendar
  // tabs shouldn't reset or race with the other tab's own loading state.
  List<CallPlan> _calendarPlans = [];
  bool _isLoadingCalendar = false;
  String? _calendarError;

  // Offline queue (Phase 3).
  int _pendingSyncCount = 0;
  bool _isOffline = false;
  String? _lastSyncError;

  CallPlan? get todayPlan => _todayPlan;
  bool get isLoadingToday => _isLoadingToday;
  String? get todayError => _todayError;

  List<CallPlan> get calendarPlans => _calendarPlans;
  bool get isLoadingCalendar => _isLoadingCalendar;
  String? get calendarError => _calendarError;

  List<CallPlan> get plans => _plans;
  CallPlan? get selectedPlan => _selectedPlan;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  int get currentPage => _currentPage;
  int get totalPages => _totalPages;
  int get totalItems => _totalItems;
  bool get hasNextPage => _currentPage < _totalPages;

  int get pendingSyncCount => _pendingSyncCount;
  bool get isOffline => _isOffline;

  /// Set from the most recent trySync() batch that had a permanent (or given-up-on) rejection
  /// in it, regardless of which trigger ran it - including the automatic ones (right after
  /// queuing an action, connectivity regained, app resume) that have no screen awaiting their
  /// result and would otherwise surface nothing. Left in place across a no-op/network-error
  /// batch so it isn't silently wiped before the rep has seen or dismissed it; cleared once a
  /// batch actually completes with something synced and no failures.
  String? get lastSyncError => _lastSyncError;

  void dismissSyncError() {
    _lastSyncError = null;
    notifyListeners();
  }

  Future<void> _refreshPendingCount() async {
    _pendingSyncCount = await _localDb.pendingActionCount();
    notifyListeners();
  }

  /// Re-queries the queue directly rather than trusting the last-known reactive count - used
  /// right before logout, where acting on a stale count would be the one place it matters.
  Future<int> refreshAndGetPendingCount() async {
    await _refreshPendingCount();
    return _pendingSyncCount;
  }

  /// Replays the offline queue against the server. Safe to call opportunistically (app
  /// resume, connectivity regained, right after an action is queued, pull-to-refresh,
  /// "Sync now") - CallPlanSyncService itself ignores a call that's already in flight.
  Future<SyncOutcome> trySync() async {
    final outcome = await _syncService.trySync();
    if (outcome.hasFailures) {
      _lastSyncError = outcome.failureMessages.join('\n');
    } else if (outcome.anythingSynced) {
      _lastSyncError = null;
    }
    await _refreshPendingCount();
    if ((outcome.anythingSynced || outcome.hasFailures) && _todayPlan != null) {
      // Reconcile with server truth now that something actually changed, or a queued
      // action was permanently rejected and its optimistic patch needs reverting - matches
      // the existing re-fetch-after-mutation pattern used everywhere else in this provider.
      await fetchTodayPlan();
    }
    return outcome;
  }

  Future<void> fetchTodayPlan() async {
    _isLoadingToday = true;
    _todayError = null;
    notifyListeners();

    final result = await _service.getTodayPlan();

    _isLoadingToday = false;
    if (result.success) {
      _todayPlan = result.data;
    } else {
      _todayError = result.message;
    }
    notifyListeners();
  }

  Future<void> fetchPlans({
    int page = 1,
    String? dateFrom,
    String? dateTo,
    String? status,
    bool refresh = false,
  }) async {
    if (refresh) {
      _plans = [];
      _currentPage = 1;
    }

    _isLoading = true;
    _errorMessage = null;
    _dateFrom = dateFrom;
    _dateTo = dateTo;
    _statusFilter = status;
    notifyListeners();

    final result = await _service.getPlans(
        page: page, dateFrom: dateFrom, dateTo: dateTo, status: status);

    if (result.success && result.data != null) {
      if (refresh || page == 1) {
        _plans = result.data!.data;
      } else {
        _plans.addAll(result.data!.data);
      }
      _currentPage = result.data!.currentPage;
      _totalPages = result.data!.totalPages;
      _totalItems = result.data!.totalItems;
    } else {
      _errorMessage = result.message;
    }

    _isLoading = false;
    notifyListeners();
  }

  // Backend's pagination validator hard-rejects any limit above 100 (see erp-system's
  // validate.js) - a padded month grid (max 6 weeks) never comes close to that many plans.
  static const int _kCalendarLimit = 100;

  Future<void> fetchCalendarPlans(
      {required String dateFrom, required String dateTo}) async {
    _isLoadingCalendar = true;
    _calendarError = null;
    notifyListeners();

    final result = await _service.getPlans(
        dateFrom: dateFrom, dateTo: dateTo, limit: _kCalendarLimit);

    _isLoadingCalendar = false;
    if (result.success && result.data != null) {
      _calendarPlans = result.data!.data;
    } else {
      _calendarError = result.message;
    }
    notifyListeners();
  }

  Future<void> loadNextPage() async {
    if (!hasNextPage || _isLoading) return;
    await fetchPlans(
        page: _currentPage + 1,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        status: _statusFilter);
  }

  Future<void> refreshPlans() async {
    await fetchPlans(
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        status: _statusFilter,
        refresh: true);
  }

  Future<bool> fetchPlanById(int id) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await _service.getPlanById(id);

    _isLoading = false;
    if (result.success && result.data != null) {
      _selectedPlan = result.data;
      notifyListeners();
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
  }

  Future<CallPlan?> createPlan({
    required String planDate,
    required List<Map<String, dynamic>> visits,
    String? notes,
    bool submit = false,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await _service.createPlan(
        planDate: planDate, visits: visits, notes: notes, submit: submit);

    _isLoading = false;
    if (result.success && result.data != null) {
      notifyListeners();
      return result.data;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return null;
    }
  }

  Future<CallPlan?> updatePlan(
    int id, {
    required String planDate,
    required List<Map<String, dynamic>> visits,
    String? notes,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await _service.updatePlan(id,
        planDate: planDate, visits: visits, notes: notes);

    _isLoading = false;
    if (result.success && result.data != null) {
      _selectedPlan = result.data;
      notifyListeners();
      return result.data;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return null;
    }
  }

  Future<CallPlan?> copyPlan(int id, {required String planDate}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final result = await _service.copyPlan(id, planDate: planDate);

    _isLoading = false;
    if (result.success && result.data != null) {
      notifyListeners();
      return result.data;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return null;
    }
  }

  Future<bool> updateStatus(int id, String status, {String? reason}) async {
    _errorMessage = null;
    final result = await _service.updateStatus(id, status, reason: reason);

    if (result.success && result.data != null) {
      if (_selectedPlan?.id == id) _selectedPlan = result.data;
      final index = _plans.indexWhere((p) => p.id == id);
      if (index != -1) _plans[index] = result.data!;

      // The status-update response is the bare plan with no `visits` include - assigning it
      // directly into _todayPlan would wipe the visit list the Today's Calls screen renders
      // (seen first-hand: "End day" made every visit card disappear). Re-fetch in full instead,
      // same reasoning as the check-in/out/skip/add-visit actions below.
      if (_todayPlan?.id == id) {
        await fetchTodayPlan();
      } else {
        notifyListeners();
      }
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
  }

  /// Reads back the day's plan exactly as last cached (see CallPlanService.getTodayPlan),
  /// applies [patch] to the matching visit (or appends a new one for an unplanned-visit
  /// patch, see [addUnplannedVisit]), and re-derives _todayPlan from the result - the same
  /// JSON shape the backend itself returns, so no separate mutable model is needed. A no-op
  /// if nothing is cached yet (shouldn't happen in practice: todayPlan is always fetched,
  /// and therefore cached, before the rep can reach a visit action).
  /// Best-effort: the queued action (see _queueAndSync) is what must not be lost, not this
  /// preview of it. If the local cache can't be read/written for any reason, the UI simply
  /// doesn't update instantly - fetchTodayPlan()'s next successful call reconciles it anyway.
  Future<void> _applyOptimisticVisitPatch(
      int visitId, Map<String, dynamic> patch) async {
    try {
      final cached = await _localDb.getLatestCachedPlan();
      if (cached == null) return;

      final visits = (cached['visits'] as List).cast<Map<String, dynamic>>();
      final index = visits.indexWhere((v) => v['id'] == visitId);
      if (index == -1) return;

      final updatedVisits = [...visits];
      updatedVisits[index] = {...visits[index], ...patch};
      final updatedPlan = {...cached, 'visits': updatedVisits};

      await _localDb.cachePlan(updatedPlan);
      _todayPlan = CallPlan.fromJson(updatedPlan);
    } catch (_) {
      // See doc comment above.
    }
  }

  Future<void> _appendOptimisticVisit(
      Customer customer, String? objective, String placeholderStatus) async {
    try {
      await _doAppendOptimisticVisit(customer, objective, placeholderStatus);
    } catch (_) {
      // See _applyOptimisticVisitPatch's doc comment.
    }
  }

  Future<void> _doAppendOptimisticVisit(
      Customer customer, String? objective, String placeholderStatus) async {
    final cached = await _localDb.getLatestCachedPlan();
    if (cached == null) return;

    final visits = (cached['visits'] as List).cast<Map<String, dynamic>>();
    final nextSequence = visits.isEmpty
        ? 1
        : (visits
                .map((v) => v['sequence'] as int? ?? 0)
                .reduce((a, b) => a > b ? a : b) +
            1);

    final placeholder = {
      // Negative id: clearly not a real server id, and never collides with one - replaced
      // wholesale once the real add_visit syncs and fetchTodayPlan() re-fetches.
      'id': -DateTime.now().millisecondsSinceEpoch,
      'callPlanId': cached['id'],
      'customerId': customer.id,
      'sequence': nextSequence,
      'plannedTime': null,
      'objective': objective,
      'isUnplanned': true,
      'status': placeholderStatus,
      'customer': {
        'id': customer.id,
        'name': customer.name,
        'customerCode': customer.customerCode,
        'phone': customer.phone,
        'address': customer.address,
        'city': customer.city,
      },
    };

    final updatedPlan = {
      ...cached,
      'visits': [...visits, placeholder],
    };

    await _localDb.cachePlan(updatedPlan);
    _todayPlan = CallPlan.fromJson(updatedPlan);
  }

  /// Unlike the optimistic cache patch, this one really must not silently fail - it's the
  /// queued action itself, the only record of what the rep just did until it syncs. A local
  /// storage failure here is surfaced as a real error rather than swallowed.
  Future<bool> _queueAndSync({
    required String type,
    int? visitId,
    required int callPlanId,
    required Map<String, dynamic> payload,
  }) async {
    try {
      await _localDb.enqueueAction(PendingAction(
        clientUuid: const Uuid().v4(),
        type: type,
        visitId: visitId,
        callPlanId: callPlanId,
        payload: payload,
        createdAt: DateTime.now(),
      ));
    } catch (_) {
      _errorMessage = 'Could not save this action - please try again';
      notifyListeners();
      return false;
    }
    await _refreshPendingCount();
    unawaited(trySync());
    return true;
  }

  Future<bool> addUnplannedVisit(int planId,
      {required Customer customer, String? objective}) async {
    _errorMessage = null;
    if (_todayPlan == null) return false;

    await _appendOptimisticVisit(customer, objective, 'planned');
    notifyListeners();

    return _queueAndSync(
      type: 'add_visit',
      callPlanId: planId,
      payload: {
        'customerId': customer.id,
        if (objective != null && objective.isNotEmpty) 'objective': objective
      },
    );
  }

  Future<bool> checkIn(int visitId) async {
    _errorMessage = null;
    if (_todayPlan == null) return false;

    final location = await _location.getCurrentPosition();
    // .toUtc() matters here: a bare (no offset/'Z') ISO string is what the backend's
    // assertClientTimeValid misparses as being in ITS OWN host timezone (UTC in production),
    // not the device's - for any rep east of Greenwich that reads as hours in the future and
    // gets permanently rejected ("clientTime cannot be in the future"), every single time.
    final clientTime = DateTime.now().toUtc().toIso8601String();

    await _applyOptimisticVisitPatch(
        visitId, {'status': 'checked_in', 'checkInAt': clientTime});
    notifyListeners();

    return _queueAndSync(
      type: 'check_in',
      visitId: visitId,
      callPlanId: _todayPlan!.id,
      payload: {'clientTime': clientTime, ...location.toJson()},
    );
  }

  Future<bool> checkOut(int visitId, {String? outcome, String? notes}) async {
    _errorMessage = null;
    if (_todayPlan == null) return false;

    final location = await _location.getCurrentPosition();
    // .toUtc() matters here: a bare (no offset/'Z') ISO string is what the backend's
    // assertClientTimeValid misparses as being in ITS OWN host timezone (UTC in production),
    // not the device's - for any rep east of Greenwich that reads as hours in the future and
    // gets permanently rejected ("clientTime cannot be in the future"), every single time.
    final clientTime = DateTime.now().toUtc().toIso8601String();

    await _applyOptimisticVisitPatch(visitId, {
      'status': 'completed',
      'checkOutAt': clientTime,
      if (outcome != null && outcome.isNotEmpty) 'outcome': outcome,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    });
    notifyListeners();

    return _queueAndSync(
      type: 'check_out',
      visitId: visitId,
      callPlanId: _todayPlan!.id,
      payload: {
        'clientTime': clientTime,
        if (outcome != null && outcome.isNotEmpty) 'outcome': outcome,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        ...location.toJson(),
      },
    );
  }

  Future<bool> skipVisit(int visitId, {required String reason}) async {
    _errorMessage = null;
    if (_todayPlan == null) return false;

    // .toUtc() matters here: a bare (no offset/'Z') ISO string is what the backend's
    // assertClientTimeValid misparses as being in ITS OWN host timezone (UTC in production),
    // not the device's - for any rep east of Greenwich that reads as hours in the future and
    // gets permanently rejected ("clientTime cannot be in the future"), every single time.
    final clientTime = DateTime.now().toUtc().toIso8601String();

    await _applyOptimisticVisitPatch(
        visitId, {'status': 'skipped', 'skipReason': reason});
    notifyListeners();

    return _queueAndSync(
      type: 'skip',
      visitId: visitId,
      callPlanId: _todayPlan!.id,
      payload: {'clientTime': clientTime, 'reason': reason},
    );
  }

  void clearSelectedPlan() {
    _selectedPlan = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
