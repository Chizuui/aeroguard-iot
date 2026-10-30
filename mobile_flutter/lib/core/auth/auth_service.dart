import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

/// Hasil login yang dipakai seluruh layer UI.
class AuthSession {
  const AuthSession({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.photoUrl,
    required this.emailVerified,
    required this.provider,
  });

  final String uid;
  final String email;
  final String displayName;
  final String? photoUrl;
  final bool emailVerified;

  /// `email` | `google.com` | ...
  final String provider;

  bool get isGoogle => provider == 'google.com';
}

class AuthException implements Exception {
  const AuthException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Lapisan autentikasi: Firebase Auth untuk identitas, Google Sign-In untuk
/// tombol "Lanjutkan dengan Google".
///
/// Perbedaan platform yang ditangani di sini:
///  - Web: browser hanya bisa lewat popup, jadi `GoogleSignIn` tidak dipakai
///    sama sekali (memanggilnya tanpa `clientId` bikin halaman hang).
///  - Android: `google_sign_in` 7.x memakai `authenticate()` (bukan `signIn()`).
class AuthService {
  AuthService();

  /// Lazy: `FirebaseAuth.instance` melempar error kalau `Firebase.initializeApp`
  /// belum dipanggil — dan widget test tidak melakukan inisialisasi itu.
  FirebaseAuth get _auth => FirebaseAuth.instance;
  bool _googleReady = false;

  FirebaseAuth get firebase => _auth;

  /// Dipanggil sekali sebelum aplikasi berjalan.
  Future<void> initialize() async {
    if (kIsWeb) return;
    // Android: plugin google_sign_in_android membaca serverClientId dari
    // resource "default_web_client_id" yang dihasilkan google-services plugin
    // dari google-services.json — jadi tidak perlu hardcode client id.
    await GoogleSignIn.instance.initialize();
    _googleReady = true;
  }

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  // ---- Email / password ----------------------------------------------------
  Future<AuthSession> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(email: email, password: password);
      return _sessionOf(credential);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageFor(e), code: e.code);
    }
  }

  Future<AuthSession> registerWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(email: email, password: password);
      return _sessionOf(credential);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageFor(e), code: e.code);
    }
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageFor(e), code: e.code);
    }
  }

  // ---- Google ---------------------------------------------------------------
  Future<AuthSession> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        // Popup: satu-satunya opsi di browser, dan tidak butuh clientId manual.
        final credential = await _auth.signInWithPopup(GoogleAuthProvider());
        return _sessionOf(credential);
      }

      if (!_googleReady) await initialize();

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthException('Google tidak mengembalikan ID token.');
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      return _sessionOf(await _auth.signInWithCredential(credential));
    } on GoogleSignInException catch (e) {
      throw AuthException(_messageForGoogle(e), code: e.code.name);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageFor(e), code: e.code);
    }
  }
  // ---- Account Linking (Bind Google) ----------------------------------------
  bool get isGoogleLinked {
    final user = _auth.currentUser;
    if (user == null) return false;
    return user.providerData.any((p) => p.providerId == 'google.com');
  }

  Future<AuthSession> linkWithGoogle() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException('Tidak ada sesi pengguna aktif untuk ditautkan.');
    }

    try {
      if (kIsWeb) {
        final credential = await user.linkWithPopup(GoogleAuthProvider());
        return _sessionOf(credential);
      }

      if (!_googleReady) await initialize();

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthException('Google tidak mengembalikan ID token.');
      }
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final result = await user.linkWithCredential(credential);
      return _sessionOf(result);
    } on GoogleSignInException catch (e) {
      throw AuthException(_messageForGoogle(e), code: e.code.name);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use') {
        throw const AuthException('Akun Google ini sudah digunakan oleh akun lain.');
      }
      if (e.code == 'provider-already-linked') {
        throw const AuthException('Akun ini sudah ditautkan dengan Google.');
      }
      throw AuthException(_messageFor(e), code: e.code);
    }
  }

  // ---- Session --------------------------------------------------------------
  Future<void> signOut() async {
    if (!kIsWeb) {
      // Di web `GoogleSignIn` tidak diinisialisasi, memanggil signOut() akan crash.
      await GoogleSignIn.instance.signOut();
    }
    await _auth.signOut();
  }

  /// Token ID yang dipakai sebagai Bearer ke Node A.
  Future<String?> idToken() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    // getIdToken(true) memaksa refresh supaya claim role terbaru terbawa.
    return user.getIdToken(true);
  }

  AuthSession _sessionOf(UserCredential credential) {
    final user = credential.user;
    if (user == null) throw const AuthException('Login berhasil tetapi data user kosong.');
    return AuthSession(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ?? user.email?.split('@').first ?? 'Pengguna AeroGuard',
      photoUrl: user.photoURL,
      emailVerified: user.emailVerified,
      provider: credential.additionalUserInfo?.providerId ??
          (credential.credential?.providerId ?? 'firebase'),
    );
  }

  String _messageFor(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
        return 'Email atau kata sandi salah.';
      case 'user-disabled':
        return 'Akun ini dinonaktifkan administrator.';
      case 'email-already-in-use':
        return 'Email ini sudah terdaftar. Silakan masuk.';
      case 'weak-password':
        return 'Kata sandi terlalu lemah (minimal 6 karakter).';
      case 'too-many-requests':
        return 'Terlalu banyak percobaan. Coba lagi nanti.';
      case 'network-request-failed':
        return 'Koneksi jaringan gagal. Periksa koneksi internet.';
      case 'invalid-api-key':
        return 'Konfigurasi Firebase tidak valid. Cek google-services.json.';
      default:
        return e.message ?? 'Autentikasi gagal.';
    }
  }

  String _messageForGoogle(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
        return 'Login Google dibatalkan.';
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Konfigurasi Google Sign-In belum lengkap. Jalankan `flutterfire configure` lalu build ulang.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Tidak bisa menampilkan layar login Google. Coba lagi dari aplikasi.';
      case GoogleSignInExceptionCode.interrupted:
        return 'Login Google terputus. Coba lagi.';
      default:
        return e.description?.isNotEmpty == true
            ? e.description!
            : 'Login Google gagal.';
    }
  }
}
