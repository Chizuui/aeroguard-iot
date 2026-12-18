import 'package:dio/dio.dart';

import '../config/app_config.dart';

/// Hasil login yang dipakai seluruh layer UI.
class AuthSession {
  const AuthSession({
    required this.id,
    required this.email,
    required this.displayName,
    required this.role,
    required this.photoUrl,
  });

  final int id;
  final String email;
  final String displayName;

  /// `admin` | `viewer`
  final String role;
  final String? photoUrl;

  bool get isAdmin => role == 'admin';
}

class AuthException implements Exception {
  const AuthException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Autentikasi memakai backend sendiri (email + kata sandi, JWT).
///
/// Tidak ada lagi Firebase maupun Google Sign-In: satu jalur yang sama untuk
/// Android dan web, sehingga `flutter build web` tidak butuh plugin khusus.
class AuthService {
  AuthService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: AppConfig.defaultRestUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
            ));

  final Dio _dio;
  AuthSession? _session;

  AuthSession? get currentUser => _session;
  bool get isSignedIn => _session != null;

  void configure({required String baseUrl}) {
    _dio.options.baseUrl =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
  }

  /// Dipulihkan dari penyimpanan lokal saat aplikasi dibuka.
  void restore(AuthSession session) => _session = session;

  Future<({AuthSession session, String token})> signIn({
    required String email,
    required String password,
  }) =>
      _submit('/api/v1/auth/login', {
        'email': email.trim().toLowerCase(),
        'password': password,
      });

  Future<({AuthSession session, String token})> register({
    required String email,
    required String password,
    String? name,
  }) =>
      _submit('/api/v1/auth/register', {
        'email': email.trim().toLowerCase(),
        'password': password,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      });

  Future<({AuthSession session, String token})> _submit(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(path, data: body);
      final data = res.data ?? const {};
      final user = (data['user'] as Map?)?.cast<String, dynamic>() ?? const {};
      final session = AuthSession(
        id: (user['id'] as num?)?.toInt() ?? 0,
        email: '${user['email'] ?? body['email']}',
        displayName: '${user['name'] ?? ''}'.isEmpty
            ? '${body['email']}'.split('@').first
            : '${user['name']}',
        role: '${user['role'] ?? 'viewer'}',
        photoUrl: user['photo_url'] as String?,
      );
      _session = session;
      final token = '${data['token'] ?? ''}';
      if (token.isEmpty) throw const AuthException('Server tidak mengirim token.');
      return (session: session, token: token);
    } on DioException catch (e) {
      throw AuthException(_message(e), code: _code(e));
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String token,
  }) async {
    try {
      await _dio.post(
        '/api/v1/auth/password',
        data: {'current_password': currentPassword, 'new_password': newPassword},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw AuthException(_message(e), code: _code(e));
    }
  }

  Future<void> signOut() async => _session = null;

  static String _code(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['code'] != null) return '${data['code']}';
    return switch (e.response?.statusCode) {
      400 => 'invalid-input',
      401 => 'invalid-credentials',
      403 => 'disabled',
      409 => 'email-in-use',
      _ => 'unknown',
    };
  }

  static String _message(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) return data['message'] as String;
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return 'Tidak dapat menghubungi server. Periksa koneksi.';
    }
    return 'Autentikasi gagal. Coba lagi.';
  }
}
