import 'package:aeroguard_mobile/core/models/telemetry.dart';
import 'package:aeroguard_mobile/core/services/local_storage.dart';
import 'package:aeroguard_mobile/core/state/app_scope.dart';
import 'package:aeroguard_mobile/core/state/app_state.dart';
import 'package:aeroguard_mobile/core/theme/aeroguard_theme.dart';
import 'package:aeroguard_mobile/features/auth/presentation/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('teks alarm tidak mengarang penyebab saat angka normal', () {
    const calm = TelemetrySnapshot(
        smokePpm: 15, airAqi: 0, temperature: 0, humidity: 0, level: HazardLevel.danger);
    expect(calm.dangerCause, 'Node sensor melaporkan status BAHAYA');
    expect(calm.readingsText, 'Asap 15 PPM • api 0% • suhu belum ada data');
    expect(calm.copyWith(airAqi: 80).dangerCause, 'Api terdeteksi (80%)');
  });

  group('Hazard classification', () {
    test('safe below warning thresholds', () {
      expect(
        TelemetrySnapshot.classify(smoke: 120, air: 10, temp: 28), // air = % Flame Sensor (waspada >= 30)
        HazardLevel.safe,
      );
    });

    test('warning between warning and danger thresholds', () {
      expect(
        TelemetrySnapshot.classify(smoke: 250, air: 40, temp: 28),
        HazardLevel.warning,
      );
      expect(
        TelemetrySnapshot.classify(smoke: 10, air: 10, temp: 40),
        HazardLevel.warning,
      );
    });

    test('danger above any danger threshold', () {
      expect(
        TelemetrySnapshot.classify(smoke: 350, air: 10, temp: 20),
        HazardLevel.danger,
      );
      expect(
        TelemetrySnapshot.classify(smoke: 10, air: 10, temp: 55),
        HazardLevel.danger,
      );
    });
  });

  group('Telemetry parsing', () {
    test('firmware status strings map to the shared model', () {
      expect(HazardLevel.fromStatus('BAHAYA'), HazardLevel.danger);
      expect(HazardLevel.fromStatus('WASPADA'), HazardLevel.warning);
      expect(HazardLevel.fromStatus('AMAN'), HazardLevel.safe);
      expect(HazardLevel.fromStatus(null), HazardLevel.safe);
    });

    test('raw readings drive the level when status is absent', () {
      final level = TelemetrySnapshot.classify(smoke: 900, air: 0, temp: 25);
      expect(level, HazardLevel.danger);
    });
  });

  testWidgets('login screen renders and validates an empty email', (tester) async {
    final state = AppState();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(theme: AeroGuardTheme.light, home: const LoginScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('AeroGuard'), findsOneWidget);
    expect(find.text('Masuk ke Sistem'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.tap(find.text('Masuk ke Sistem'));
    await tester.pump();

    expect(find.text('Email wajib diisi'), findsOneWidget);
  });

  test('connection settings default to demo mode', () async {
    const settings = ConnectionSettings(
      mqttHost: '10.0.2.2',
      mqttPort: 8083,
      clientId: '',
      restUrl: 'http://10.0.2.2:3000',
      demoMode: true,
    );
    expect(settings.demoMode, isTrue);
    expect(settings.hasBroker, isTrue);
  });
}
