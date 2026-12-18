import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../models/telemetry.dart';

/// Thin REST client for Node A.
///
/// Endpoints are the ones implemented in `cloud/node-a-backend/src`.
class ApiClient {
  ApiClient({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(
    baseUrl: AppConfig.defaultRestUrl,
    connectTimeout: const Duration(seconds: 6),
    receiveTimeout: const Duration(seconds: 10),
    headers: {'User-Agent': 'Flutter/AeroGuard'},
  )) {
    // 401 pada permintaan bertoken = sesi habis. Satu tempat untuk semua endpoint,
    // supaya aplikasi kembali ke login alih-alih diam dengan token basi.
    _dio.interceptors.add(InterceptorsWrapper(onError: (e, handler) {
      if (e.response?.statusCode == 401 && _token != null) onUnauthorized?.call();
      handler.next(e);
    }));
  }

  /// Dipanggil saat server menolak token (kedaluwarsa / akun dinonaktifkan).
  Future<void> Function()? onUnauthorized;

  final Dio _dio;
  String _baseUrl = AppConfig.defaultRestUrl;
  String? _token;

  String get baseUrl => _baseUrl;
  bool get isAuthenticated => _token != null;

  void configure({required String baseUrl, String? token}) {
    _baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    if (token != null) _token = token;
    _dio.options
      ..baseUrl = _baseUrl
      ..connectTimeout = const Duration(seconds: 6)
      ..receiveTimeout = const Duration(seconds: 10);
  }

  /// Token login saat ini; juga dipakai sebagai password MQTT (broker memverifikasi JWT yang sama).
  String? get token => _token;

  void clearToken() => _token = null;

  void setToken(String token) => _token = token;

  Options get _authOptions => Options(
        headers: {if (_token != null) 'Authorization': 'Bearer $_token'},
      );

  /// Ambil profil pemilik token aktif (dipakai saat memulihkan sesi).
  Future<({String name, String role})> me() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/auth/me',
        options: _authOptions,
      );
      final data = res.data ?? const {};
      return (
        name: '${data['name'] ?? 'Teknisi'}',
        role: '${data['role'] ?? 'viewer'}',
      );
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  /// Daftar akun (khusus admin) dan ubah role.
  Future<List<Map<String, dynamic>>> adminUsers() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/admin/users',
        options: _authOptions,
      );
      final list = (res.data?['users'] as List?) ?? const [];
      return list.whereType<Map<String, dynamic>>().toList();
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  Future<void> setUserRole(String uid, String role) async {
    try {
      await _dio.patch(
        '/api/v1/admin/users/$uid/role',
        data: {'role': role},
        options: _authOptions,
      );
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await _dio.post(
        '/api/v1/auth/password',
        data: {'current_password': currentPassword, 'new_password': newPassword},
        options: _authOptions,
      );
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  Future<bool> ping() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/v1/health');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<List<TelemetryPoint>> history({String range = '24h', int limit = 300}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/telemetry/history',
        queryParameters: {'range': range, 'limit': limit},
        options: _authOptions,
      );
      final rows = (res.data?['data'] as List?) ?? const [];
      return rows
          .whereType<Map<String, dynamic>>()
          .map(TelemetryPoint.fromJson)
          .toList();
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  Future<HistorySummary> summary({String range = '24h'}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/telemetry/summary',
        queryParameters: {'range': range},
        options: _authOptions,
      );
      return HistorySummary.fromJson(res.data ?? const {});
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  /// Real bytes straight from the server — never a fabricated file.
  Future<List<int>> exportCsv({String range = '24h'}) async {
    try {
      final res = await _dio.get<List<int>>(
        '/api/v1/telemetry/export-csv',
        queryParameters: {'range': range},
        options: Options(
          responseType: ResponseType.bytes,
          headers: {if (_token != null) 'Authorization': 'Bearer $_token'},
        ),
      );
      return res.data ?? const [];
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  Future<void> setFan(String action) => _command('/api/v1/devices/fan', {'action': action});

  Future<void> testSiren({int seconds = 3}) =>
      _command('/api/v1/devices/siren', {'action': 'TEST', 'duration_sec': seconds});

  Future<void> _command(String path, Map<String, dynamic> body) async {
    try {
      await _dio.post(path, data: body, options: _authOptions);
    } on DioException catch (e) {
      throw ApiException(_message(e));
    }
  }

  String _message(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] != null) return '${data['message']}';
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.connectionError) {
      return 'Tidak dapat menghubungi server (${e.requestOptions.baseUrl})';
    }
    return e.message ?? 'Terjadi kesalahan jaringan';
  }
}

class HistorySummary {
  const HistorySummary({
    required this.peakSmoke,
    required this.avgSmoke,
    required this.avgTemperature,
    required this.sampleCount,
    required this.incidents,
  });

  final double peakSmoke;
  final double avgSmoke;
  final double avgTemperature;
  final int sampleCount;
  final List<IncidentLog> incidents;

  static const empty = HistorySummary(
    peakSmoke: 0,
    avgSmoke: 0,
    avgTemperature: 0,
    sampleCount: 0,
    incidents: [],
  );

  factory HistorySummary.fromJson(Map<String, dynamic> json) {
    double num_(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return HistorySummary(
      peakSmoke: num_(json['peak_smoke']),
      avgSmoke: num_(json['avg_smoke']),
      avgTemperature: num_(json['avg_temperature']),
      sampleCount: (json['sample_count'] as num?)?.toInt() ?? 0,
      incidents: ((json['incidents'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(IncidentLog.fromJson)
          .toList(),
    );
  }
}

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Small helper so screens can format values consistently.
String formatInt(num value) => value.round().toString();

String prettyTime(DateTime time) {
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Label sumbu waktu grafik: jam bila rentang data <= 1 hari, tanggal bila lebih.
String axisTimeLabel(DateTime time, Duration span) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return span > const Duration(days: 1) ? '${time.day} ${months[time.month - 1]}' : prettyTime(time);
}

String prettyDateTime(DateTime time) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return '${time.day} ${months[time.month - 1]} ${prettyTime(time)}';
}

String encodeJson(Map<String, dynamic> value) => jsonEncode(value);
