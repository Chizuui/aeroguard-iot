import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/config/firebase_options.dart';
import 'core/services/notification_service.dart';
import 'core/state/app_scope.dart';
import 'core/state/app_state.dart';
import 'core/theme/aeroguard_theme.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/main_navigation_scaffold.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // Firebase Auth adalah sumber identitas — tanpa ini login tidak bisa jalan.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  final state = AppState();

  // Tampilkan splash / UI langsung seketika (Instant Launch)
  runApp(AeroGuardApp(state: state));

  // Inisialisasi background secara asynchronous (Non-blocking)
  state.auth.initialize().then((_) async {
    try {
      await NotificationService.initialize();
    } catch (err) {
      debugPrint('Notifikasi tidak tersedia: $err');
    }
    await state.boot();
  });
}

class AeroGuardApp extends StatelessWidget {
  const AeroGuardApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        theme: AeroGuardTheme.light,
        themeMode: ThemeMode.light,
        home: AnimatedBuilder(
          animation: state,
          builder: (context, _) {
            return state.isAuthenticated
                ? MainNavigationScaffold(greeting: state.userName)
                : const LoginScreen();
          },
        ),
      ),
    );
  }
}
