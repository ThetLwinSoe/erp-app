import 'package:dio/dio.dart';
import '../models/call_plan.dart';
import 'api_service.dart';
import 'call_plan_local_db.dart';

class CallPlanService {
  final ApiService _api = ApiService();
  final CallPlanLocalDb _localDb = CallPlanLocalDb.instance;

  /// Caches the raw plan JSON on success (CallPlanProvider's offline queue reads it back to
  /// apply optimistic visit-action patches), and falls back to that same cache on a network
  /// failure so the rep can still see - and act on - their day with no signal. CallPlanLocalDb
  /// itself bounds every call with a timeout, so a broken local database can only ever delay
  /// this, never hang it - the try/catches below just stop that from surfacing as an error.
  Future<ApiResponse<CallPlan?>> getTodayPlan() async {
    try {
      final response = await _api.get('/call-plans/today');

      if (response.statusCode == 200) {
        final data = response.data['data'];
        if (data != null) {
          try {
            await _localDb.cachePlan(data as Map<String, dynamic>);
          } catch (_) {
            // Best-effort - a cache write failure shouldn't turn a successful fetch into
            // an error the rep sees.
          }
        }
        return ApiResponse.success(
            data != null ? CallPlan.fromJson(data) : null);
      }

      return ApiResponse.error("Failed to load today's plan");
    } on DioException catch (e) {
      try {
        final cached = await _localDb.getLatestCachedPlan();
        if (cached != null) {
          return ApiResponse.success(CallPlan.fromJson(cached));
        }
      } catch (_) {
        // Fall through to the network error below.
      }
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<PaginatedResponse<CallPlan>>> getPlans({
    int page = 1,
    int limit = 10,
    String? dateFrom,
    String? dateTo,
    String? status,
  }) async {
    try {
      final queryParams = <String, dynamic>{'page': page, 'limit': limit};
      if (dateFrom != null) queryParams['dateFrom'] = dateFrom;
      if (dateTo != null) queryParams['dateTo'] = dateTo;
      if (status != null && status.isNotEmpty) queryParams['status'] = status;

      final response =
          await _api.get('/call-plans', queryParameters: queryParams);

      if (response.statusCode == 200) {
        final items = response.data['data'] as List;
        final plans = items.map((json) => CallPlan.fromJson(json)).toList();

        final pagination = response.data['pagination'];
        final paginatedResponse = PaginatedResponse<CallPlan>(
          data: plans,
          currentPage: pagination['page'] ?? page,
          totalPages: pagination['totalPages'] ?? 1,
          totalItems: pagination['total'] ?? plans.length,
          itemsPerPage: pagination['limit'] ?? limit,
        );

        return ApiResponse.success(paginatedResponse);
      }

      return ApiResponse.error('Failed to fetch plans');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlan>> getPlanById(int id) async {
    try {
      final response = await _api.get('/call-plans/$id');

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']));
      }

      return ApiResponse.error('Failed to fetch plan details');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlan>> createPlan({
    required String planDate,
    required List<Map<String, dynamic>> visits,
    String? notes,
    bool submit = false,
  }) async {
    try {
      final response = await _api.post('/call-plans', data: {
        'planDate': planDate,
        'visits': visits,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        'submit': submit,
      });

      if (response.statusCode == 201) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']),
            message: response.data['message']);
      }

      return ApiResponse.error('Failed to create plan');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlan>> updatePlan(
    int id, {
    required String planDate,
    required List<Map<String, dynamic>> visits,
    String? notes,
  }) async {
    try {
      final response = await _api.put('/call-plans/$id', data: {
        'planDate': planDate,
        'visits': visits,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']),
            message: response.data['message']);
      }

      return ApiResponse.error('Failed to update plan');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  /// Copies this plan's customer list onto a brand-new draft for [planDate] - the mobile
  /// counterpart to the web's "Copy to new date" action (CallPlanDetails.jsx). The response
  /// is the bare new plan (no `visits` include), which is fine: the caller navigates straight
  /// to CreatePlanScreen(planId: ...), which re-fetches the full plan itself.
  Future<ApiResponse<CallPlan>> copyPlan(int id,
      {required String planDate}) async {
    try {
      final response =
          await _api.post('/call-plans/$id/copy', data: {'planDate': planDate});

      if (response.statusCode == 201) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']),
            message: response.data['message']);
      }

      return ApiResponse.error('Failed to copy plan');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlan>> updateStatus(int id, String status,
      {String? reason}) async {
    try {
      final response = await _api.patch('/call-plans/$id/status', data: {
        'status': status,
        if (reason != null) 'reason': reason,
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']),
            message: response.data['message']);
      }

      return ApiResponse.error('Failed to update plan status');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  /// Batch replay of queued offline visit actions (Phase 3) - check-in/check-out/skip/add-visit
  /// all go through this one endpoint now via CallPlanProvider's offline queue, instead of each
  /// having its own direct single-action call, so every action is idempotent by clientUuid and
  /// works the same way online or offline. See CallPlanSyncService for the queueing/retry logic.
  Future<ApiResponse<List<Map<String, dynamic>>>> syncActions(
      List<Map<String, dynamic>> actions) async {
    try {
      final response =
          await _api.post('/call-plans/sync', data: {'actions': actions});

      if (response.statusCode == 200) {
        return ApiResponse.success(
            (response.data['data'] as List).cast<Map<String, dynamic>>());
      }

      return ApiResponse.error('Failed to sync');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  String _getErrorMessage(DioException e) =>
      mapDioErrorMessage(e, statusMessages: const {
        401: 'Session expired. Please log in again.',
        403: 'Access denied',
        404: 'Call plan not found',
        409:
            'This conflicts with the current state - pull to refresh and try again.',
        500: 'Server error. Please try again later.',
      });
}
