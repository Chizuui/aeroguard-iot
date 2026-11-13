import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Login Firebase untuk dashboard web.
///
/// Memakai REST Identity Toolkit langsung (tanpa Firebase JS SDK) supaya:
/// - tidak menambah dependensi baru,
/// - token yang dihasilkan identik dengan yang dibuat aplikasi mobile,
/// - backend cukup memverifikasi signature seperti biasa.
///
/// API key adalah kunci publik Firebase (tertanam di setiap aplikasi Firebase),
/// bukan rahasia.
const String kFirebaseApiKey = String.fromEnvironment(
  'FIREBASE_API_KEY',
  defaultValue: 'AIzaSyC7xb-xZXzuRHO2X3XmSMJyGeJ76Uh5IGI',
);

const String kBackendBase = String.fromEnvironment(
  'BACKEND_URL',
  defaultValue: 'https://api.chizuui.com',
);

/// Hasil login: token + profil dari backend.
class WebSession {
  WebSession({required this.idToken, required this.email, required this.role});

  final String idToken;
  final String email;
  final String role;

  bool get isAdmin => role == 'admin';
}

class WebAuth {
  /// Kirim email+password ke Firebase, lalu tukar token ke backend.
  /// Mengembalikan pesan error (Indonesia) bila gagal.
  static Future<({WebSession? session, String? error})> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$kFirebaseApiKey',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        return (session: null, error: _message(body));
      }

      final idToken = '${body['idToken']}';

      // Tukar token ke backend untuk mendapat role efektif.
      final me = await http
          .get(
            Uri.parse('$kBackendBase/api/v1/auth/me'),
            headers: {'Authorization': 'Bearer $idToken'},
          )
          .timeout(const Duration(seconds: 10));

      if (me.statusCode != 200) {
        return (
          session: null,
          error: 'Backend menolak token (HTTP ${me.statusCode}).'
        );
      }

      final profile = jsonDecode(me.body) as Map<String, dynamic>;
      return (
        session: WebSession(
          idToken: idToken,
          email: '${profile['email'] ?? email}',
          role: '${profile['role'] ?? 'viewer'}',
        ),
        error: null,
      );
    } catch (_) {
      return (session: null, error: 'Tidak dapat menghubungi server.');
    }
  }

  static String _message(Map<String, dynamic> body) {
    final err = body['error'];
    final code = err is Map ? '${err['message'] ?? ''}' : '';
    switch (code) {
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_PASSWORD':
        return 'Email atau password salah.';
      case 'USER_DISABLED':
        return 'Akun ini dinonaktifkan.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Terlalu banyak percobaan. Coba lagi nanti.';
      case 'OPERATION_NOT_ALLOWED':
        return 'Login email/password belum diaktifkan di Firebase.';
      default:
        return code.isEmpty ? 'Login gagal.' : code;
    }
  }
}

/// Simpan / baca token di localStorage browser.
class TokenStore {
  static const _key = 'aeroguard_token';

  static String? read() {
    final v = web.window.localStorage.getItem(_key);
    return (v == null || v.isEmpty) ? null : v;
  }

  static void write(String token) =>
      web.window.localStorage.setItem(_key, token);

  static void clear() => web.window.localStorage.removeItem(_key);
}

/// Dialog login: email + password, tanpa field token manual.
Future<({String token, String email, String role})?> showLoginDialog(
  BuildContext context,
) {
  return showDialog<({String token, String email, String role})>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => const _LoginDialog(),
  );
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog();

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await WebAuth.signIn(
      email: _email.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    if (result.error != null || result.session == null) {
      setState(() {
        _busy = false;
        _error = result.error;
      });
      return;
    }
    TokenStore.write(result.session!.idToken);
    Navigator.pop(context, (
      token: result.session!.idToken,
      email: result.session!.email,
      role: result.session!.role,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Masuk ke AeroGuard', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Gunakan akun AeroGuard yang sama dengan aplikasi mobile. '
              'Kartu sensor tetap tampil tanpa login; riwayat, grafik, dan '
              'kontrol aktuator memerlukan akun.',
              style: TextStyle(fontSize: 12, height: 1.45),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'teknisi@aeroguard.id',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              onSubmitted: (_) => _busy ? null : _submit(),
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Masuk'),
        ),
      ],
    );
  }
}
