import 'package:dio/dio.dart';

import '../core/network/api_client.dart';

Dio _authedDio(String baseUrl, String token) {
  final cleanBase = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
  return Dio(BaseOptions(
    baseUrl: cleanBase,
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 10),
    headers: {'Authorization': 'Bearer $token'},
  ));
}

String _extractError(DioException e, String fallback) {
  final data = e.response?.data;
  if (data is Map && data['message'] is String) {
    return data['message'] as String;
  }
  return e.message ?? fallback;
}

Future<void> resetUserPassword({
  required String baseUrl,
  required String token,
  required String uid,
  required String newPassword,
}) async {
  try {
    await _authedDio(baseUrl, token).post(
      '/api/v1/admin/users/$uid/password',
      data: {'password': newPassword},
    );
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Gagal mengatur ulang kata sandi.'));
  }
}

Future<void> createAdminUser({
  required String baseUrl,
  required String token,
  required String email,
  required String password,
  required String name,
  required String role,
}) async {
  try {
    await _authedDio(baseUrl, token).post(
      '/api/v1/admin/users',
      data: {
        'email': email.trim().toLowerCase(),
        'password': password,
        'name': name.trim(),
        'role': role,
      },
    );
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Gagal membuat pengguna baru.'));
  }
}

Future<void> setAdminUserStatus({
  required String baseUrl,
  required String token,
  required String uid,
  required bool disabled,
}) async {
  try {
    await _authedDio(baseUrl, token).patch(
      '/api/v1/admin/users/$uid/status',
      data: {'disabled': disabled},
    );
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Gagal mengubah status pengguna.'));
  }
}

Future<void> deleteAdminUser({
  required String baseUrl,
  required String token,
  required String uid,
}) async {
  try {
    await _authedDio(baseUrl, token).delete('/api/v1/admin/users/$uid');
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Gagal menghapus pengguna.'));
  }
}
