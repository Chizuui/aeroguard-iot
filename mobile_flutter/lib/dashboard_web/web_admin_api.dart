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

Future<Map<String, dynamic>> fetchBackups({
  required String baseUrl,
  required String token,
}) async {
  try {
    final res = await _authedDio(baseUrl, token).get('/api/v1/admin/backups');
    return Map<String, dynamic>.from(res.data as Map);
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Gagal memuat daftar backup.'));
  }
}

/// Backup manual / restore bisa makan waktu: timeout dilonggarkan ke 2 menit.
Future<Map<String, dynamic>> runBackupAction({
  required String baseUrl,
  required String token,
  String? restoreName,
}) async {
  final dio = _authedDio(baseUrl, token)
    ..options.receiveTimeout = const Duration(minutes: 2);
  try {
    final res = restoreName == null
        ? await dio.post('/api/v1/admin/backups')
        : await dio.post(
            '/api/v1/admin/backups/${Uri.encodeComponent(restoreName)}/restore',
            data: {'confirm': restoreName},
          );
    return Map<String, dynamic>.from(res.data as Map);
  } on DioException catch (e) {
    throw ApiException(_extractError(e, 'Proses backup gagal.'));
  }
}
