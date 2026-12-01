import 'package:flutter/material.dart';
import '../models/call_plan.dart';
import '../services/call_plan_service.dart';

class CallPlanProvider with ChangeNotifier {
  final CallPlanService _service = CallPlanService();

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

    final result = await _service.getPlans(page: page, dateFrom: dateFrom, dateTo: dateTo, status: status);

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

  Future<void> fetchCalendarPlans({required String dateFrom, required String dateTo}) async {
    _isLoadingCalendar = true;
    _calendarError = null;
    notifyListeners();

    final result = await _service.getPlans(dateFrom: dateFrom, dateTo: dateTo, limit: _kCalendarLimit);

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
    await fetchPlans(page: _currentPage + 1, dateFrom: _dateFrom, dateTo: _dateTo, status: _statusFilter);
  }

  Future<void> refreshPlans() async {
    await fetchPlans(dateFrom: _dateFrom, dateTo: _dateTo, status: _statusFilter, refresh: true);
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

    final result = await _service.createPlan(planDate: planDate, visits: visits, notes: notes, submit: submit);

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

    final result = await _service.updatePlan(id, planDate: planDate, visits: visits, notes: notes);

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

  Future<bool> addUnplannedVisit(int planId, {required int customerId, String? objective}) async {
    _errorMessage = null;
    final result = await _service.addUnplannedVisit(planId, customerId: customerId, objective: objective);

    if (result.success) {
      await fetchTodayPlan();
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> checkIn(int visitId) async {
    _errorMessage = null;
    final result = await _service.checkIn(visitId);

    if (result.success) {
      await fetchTodayPlan();
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> checkOut(int visitId, {String? outcome, String? notes}) async {
    _errorMessage = null;
    final result = await _service.checkOut(visitId, outcome: outcome, notes: notes);

    if (result.success) {
      await fetchTodayPlan();
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> skipVisit(int visitId, {required String reason}) async {
    _errorMessage = null;
    final result = await _service.skipVisit(visitId, reason: reason);

    if (result.success) {
      await fetchTodayPlan();
      return true;
    } else {
      _errorMessage = result.message;
      notifyListeners();
      return false;
    }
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
