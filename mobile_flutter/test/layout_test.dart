import 'package:aeroguard_mobile/core/state/app_scope.dart';
import 'package:aeroguard_mobile/core/state/app_state.dart';
import 'package:aeroguard_mobile/core/theme/aeroguard_theme.dart';
import 'package:aeroguard_mobile/features/main_navigation_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders every tab at a few phone sizes and fails on any overflow or
/// layout exception. Run with: flutter test test/layout_test.dart
void main() {
  final sizes = <String, Size>{
    '412x915 (referensi Figma)': const Size(412, 915),
    '360x640 (ponsel kecil)': const Size(360, 640),
    '320x568 (paling sempit)': const Size(320, 568),
  };

  for (final entry in sizes.entries) {
    testWidgets('tidak overflow di ${entry.key}', (tester) async {
      // Mode Demo: tanpa sambungan MQTT/REST sungguhan (default aplikasi sekarang Live).
      SharedPreferences.setMockInitialValues(<String, Object>{'demo_mode': true});
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = AppState();
      await state.boot();

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: AeroGuardTheme.light,
            home: const MainNavigationScaffold(greeting: 'Teknisi'),
          ),
        ),
      );
      // Let the demo generator push a first snapshot.
      await tester.pump(const Duration(seconds: 2));

      // Tab 'Denah 3D' tidak diuji di sini: ModelViewer memakai WebView yang tidak
      // tersedia di lingkungan unit test (diverifikasi manual di perangkat/emulator).
      for (final label in const ['Dashboard', 'Riwayat', 'Perangkat']) {
        await tester.tap(find.text(label).last);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: 'Tab $label overflow');
      }

      // Cancel the periodic timers before the test framework checks for leaks.
      state.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
