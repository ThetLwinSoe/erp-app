import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';
import '../models/call_plan.dart';
import '../models/call_plan_visit.dart';
import 'api_service.dart';
import 'location_service.dart';

class CallPlanService {
  final ApiService _api = ApiService();
  final LocationService _location = LocationService();

  Future<ApiResponse<CallPlan?>> getTodayPlan() async {
    try {
      final response = await _api.get('/call-plans/today');

      if (response.statusCode == 200) {
        final data = response.data['data'];
        return ApiResponse.success(data != null ? CallPlan.fromJson(data) : null);
      }

      return ApiResponse.error("Failed to load today's plan");
    } on DioException catch (e) {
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

      final response = await _api.get('/call-plans', queryParameters: queryParams);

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
        return ApiResponse.success(CallPlan.fromJson(response.data['data']), message: response.data['message']);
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
        return ApiResponse.success(CallPlan.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to update plan');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlan>> updateStatus(int id, String status, {String? reason}) async {
    try {
      final response = await _api.patch('/call-plans/$id/status', data: {
        'status': status,
        if (reason != null) 'reason': reason,
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlan.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to update plan status');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlanVisit>> addUnplannedVisit(
    int planId, {
    required int customerId,
    String? objective,
  }) async {
    try {
      final response = await _api.post('/call-plans/$planId/visits', data: {
        'customerId': customerId,
        if (objective != null && objective.isNotEmpty) 'objective': objective,
        'clientUuid': const Uuid().v4(),
      });

      if (response.statusCode == 201) {
        return ApiResponse.success(CallPlanVisit.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to add visit');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlanVisit>> checkIn(int visitId) async {
    try {
      final location = await _location.getCurrentPosition();
      final response = await _api.post('/call-plans/visits/$visitId/check-in', data: {
        'clientTime': DateTime.now().toIso8601String(),
        ...location.toJson(),
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlanVisit.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to check in');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlanVisit>> checkOut(int visitId, {String? outcome, String? notes}) async {
    try {
      final location = await _location.getCurrentPosition();
      final response = await _api.post('/call-plans/visits/$visitId/check-out', data: {
        'clientTime': DateTime.now().toIso8601String(),
        if (outcome != null && outcome.isNotEmpty) 'outcome': outcome,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        ...location.toJson(),
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlanVisit.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to check out');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  Future<ApiResponse<CallPlanVisit>> skipVisit(int visitId, {required String reason}) async {
    try {
      final response = await _api.post('/call-plans/visits/$visitId/skip', data: {
        'reason': reason,
        'clientTime': DateTime.now().toIso8601String(),
      });

      if (response.statusCode == 200) {
        return ApiResponse.success(CallPlanVisit.fromJson(response.data['data']), message: response.data['message']);
      }

      return ApiResponse.error('Failed to skip visit');
    } on DioException catch (e) {
      return ApiResponse.error(_getErrorMessage(e));
    } catch (e) {
      return ApiResponse.error('An unexpected error occurred');
    }
  }

  String _getErrorMessage(DioException e) => mapDioErrorMessage(e, statusMessages: const {
        401: 'Session expired. Please log in again.',
        403: 'Access denied',
        404: 'Call plan not found',
        409: 'This conflicts with the current state - pull to refresh and try again.',
        500: 'Server error. Please try again later.',
      });
}
