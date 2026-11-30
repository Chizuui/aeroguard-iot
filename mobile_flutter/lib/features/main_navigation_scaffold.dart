import 'package:flutter/material.dart';

import '../core/models/telemetry.dart';
import '../core/services/app_updater.dart';
import '../core/state/app_scope.dart';
import '../core/state/app_state.dart';
import 'alert/presentation/alert_sos_bottom_sheet.dart';
import 'dashboard/presentation/dashboard_screen.dart';
import 'floorplan_3d/presentation/floorplan_view_screen.dart';
import 'history/presentation/history_analytics_screen.dart';
import 'settings_mqtt/presentation/device_settings_screen.dart';
/// Shell with the four Material 3 destinations.
/// Also owns the "danger escalation" behaviour: when the hazard becomes
/// BAHAYA it presents the SOS sheet once, and never repeats while snoozed.
class MainNavigationScaffold extends StatefulWidget {
  const MainNavigationScaffold({super.key, this.greeting = 'Teknisi'});

  final String greeting;

  @override
  State<MainNavigationScaffold> createState() => _MainNavigationScaffoldState();
}

class _MainNavigationScaffoldState extends State<MainNavigationScaffold>
    with WidgetsBindingObserver {
  int _index = 0;
  // Tab dibangun saat pertama dikunjungi (denah 3D memuat WebView yang berat); status tetap tersimpan.
  final Set<int> _visited = {0};
  HazardLevel _lastSeen = HazardLevel.safe;
  bool _sosVisible = false;
  BuildContext? _sosSheetContext;
  static const _screens = [
    DashboardScreen(),
    FloorplanViewScreen(),
    HistoryAnalyticsScreen(),
    DeviceSettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      checkAndPromptUpdate(context, AppScope.read(context).settings.restUrl);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final appState = AppScope.read(context);
    if (state == AppLifecycleState.resumed) {
      // Saat kembali ke aplikasi dari tombol Home, jika live mode dan terputus, hubungkan ulang secara bersih
      if (!appState.settings.demoMode && !appState.mqtt.isConnected) {
        appState.connectMqtt();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    _maybeEscalate(state);
  }
  void _maybeEscalate(AppState state) {
    final level = state.level;
    if (level == HazardLevel.danger &&
        _lastSeen != HazardLevel.danger &&
        !state.isSnoozed &&
        !_sosVisible) {
      _sosVisible = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showAlertSosSheet(
          context,
          onSheetContext: (sheetCtx) => _sosSheetContext = sheetCtx,
        );
        _sosVisible = false;
        _sosSheetContext = null;
      });
    } else if (level != HazardLevel.danger && _lastSeen == HazardLevel.danger) {
      // Dismiss SOS sheet automatically if open and cancel emergency notifications
      if (_sosVisible) {
        final sheetCtx = _sosSheetContext;
        if (sheetCtx != null && Navigator.of(sheetCtx).canPop()) {
          Navigator.of(sheetCtx).pop();
        }
        _sosVisible = false;
        _sosSheetContext = null;
      }
    }
    _lastSeen = level;
  }
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    // Re-run escalation checks on every state change delivered by the notifier.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeEscalate(state);
    });

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _screens.length; i++)
            _visited.contains(i) ? _screens[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _visited.add(i);
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.view_in_ar_outlined),
            selectedIcon: Icon(Icons.view_in_ar),
            label: 'Denah 3D',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Riwayat',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Perangkat',
          ),
        ],
      ),
    );
  }
}
