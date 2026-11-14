import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/state/app_scope.dart';
import 'core/state/app_state.dart';
import 'core/theme/aeroguard_theme.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/main_navigation_scaffold.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Orientasi portrait hanya relevan di perangkat; browser tidak mendukung
  // setPreferredOrientations dan akan melempar error bila dipanggil.
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  final state = AppState();

  // Tampilkan UI seketika; inisialisasi sesi & notifikasi berjalan di latar.
  runApp(AeroGuardApp(state: state));

  state.boot();
}

class AeroGuardApp extends StatelessWidget {
  const AeroGuardApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          return MaterialApp(
            theme: AeroGuardTheme.light,
            darkTheme: AeroGuardTheme.dark,
            themeMode: state.themeMode,
            home: state.isAuthenticated
                ? MainNavigationScaffold(greeting: state.userName)
                : const LoginScreen(),
          );
        },
      ),
    );
  }
}
