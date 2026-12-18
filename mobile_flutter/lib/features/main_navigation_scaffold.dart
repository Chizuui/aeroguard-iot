import 'package:flutter/material.dart';

import '../core/models/telemetry.dart';
import '../core/services/app_updater.dart';
import '../core/state/app_scope.dart';
import '../core/state/app_state.dart';
import 'alert/presentation/alert_sos_bottom_sheet.dart';
import 'dashboard/presentation/dashboard_screen.dart';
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
      // Android membekukan socket di latar: status "connected" bisa basi, jadi
      // sambung ulang juga bila data terakhir sudah lama.
      if (!appState.settings.demoMode &&
          (!appState.mqtt.isConnected || appState.mqtt.last.isStale)) {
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
      extendBody: true, // konten mengalir di belakang pil, tanpa tepi terpotong
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _screens.length; i++)
            _visited.contains(i) ? _screens[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: _FloatingNavBar(
        index: _index,
        onSelected: (i) => setState(() {
          _index = i;
          _visited.add(i);
        }),
      ),
    );
  }
}

const _navItems = [
  (icon: Icons.shield_outlined, selected: Icons.shield, label: 'Dashboard'),
  (icon: Icons.bar_chart_outlined, selected: Icons.bar_chart, label: 'Riwayat'),
  (icon: Icons.settings_outlined, selected: Icons.settings, label: 'Perangkat'),
];

/// Pil melayang ala iOS dengan warna Material 3: ikon saja, dan item aktif
/// memunculkan label di sebelah kanan ikonnya.
class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: Center(
          heightFactor: 1,
          // Layar sempit atau teks sistem diperbesar: kecilkan pil, jangan terpotong.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Material(
            color: scheme.surfaceContainerHigh,
            elevation: 3,
            shadowColor: Colors.black54,
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _navItems.length; i++)
                    _NavPill(
                      item: _navItems[i],
                      selected: i == index,
                      onTap: () => onSelected(i),
                    ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

class _NavPill extends StatelessWidget {
  const _NavPill({required this.item, required this.selected, required this.onTap});

  final ({IconData icon, IconData selected, String label}) item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    const dur = Duration(milliseconds: 320);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: dur,
          curve: Curves.easeOutCubic,
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: selected ? scheme.secondaryContainer : Colors.transparent,
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ikon membal sedikit saat terpilih, lalu berganti ke versi terisi.
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 1, end: selected ? 1.18 : 1),
                duration: dur,
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Icon(selected ? item.selected : item.icon, color: color, size: 22),
              ),
              const SizedBox(width: 6),
              AnimatedDefaultTextStyle(
                duration: dur,
                curve: Curves.easeOutCubic,
                style: Theme.of(context).textTheme.labelMedium!.copyWith(
                      color: color,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                child: Text(item.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
