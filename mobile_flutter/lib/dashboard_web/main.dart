import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/auth/auth_service.dart';
import '../core/config/app_config.dart';
import '../core/models/telemetry.dart';
import '../core/state/app_scope.dart';
import '../core/state/app_state.dart';
import '../core/theme/aeroguard_theme.dart';
import 'desktop_dashboard_view.dart';
import 'web_admin_users_view.dart';
import 'web_alert_helper.dart';
import 'web_device_settings_view.dart';
import 'web_floorplan_view.dart';
import 'web_history_view.dart';
import 'web_login_view.dart';
import 'web_sos_overlay.dart';

/// AeroGuard — Web Dashboard (Revamp Total: Login, Monitoring, Alert SOS, Admin Users).
///
/// Entry point terpisah dari aplikasi mobile (`lib/main.dart`).
///   flutter build web --release -t lib/dashboard_web/main.dart --no-web-resources-cdn
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  runApp(AeroGuardWebApp(state: state));
  unawaited(_bootWebState(state));
}

Future<void> _bootWebState(AppState state) async {
  await state.boot();
  final prefs = await SharedPreferences.getInstance();
  const bootstrapKey = 'web_client_bootstrapped_v2';
  final bootstrapped = prefs.getBool(bootstrapKey) ?? false;
  final current = state.settings;

  var nextClientId = current.clientId;
  var changed = false;

  if (nextClientId.isEmpty || nextClientId == AppConfig.defaultClientId) {
    final suffix = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
    nextClientId = 'aeroguard-web-$suffix';
    changed = true;
  }

  var nextDemoMode = current.demoMode;
  if (!bootstrapped) {
    nextDemoMode = false;
    await prefs.setBool(bootstrapKey, true);
    changed = true;
  }

  if (changed) {
    await state.saveSettings(
      current.copyWith(
        clientId: nextClientId,
        demoMode: nextDemoMode,
      ),
    );
  }
}

class AeroGuardWebApp extends StatelessWidget {
  const AeroGuardWebApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          return MaterialApp(
            title: 'AeroGuard · Monitoring',
            debugShowCheckedModeBanner: false,
            theme: AeroGuardTheme.light,
            darkTheme: AeroGuardTheme.dark,
            themeMode: state.themeMode,
            home: state.isAuthenticated
                ? const _WebAppShell()
                : const WebLoginView(),
          );
        },
      ),
    );
  }
}

class _WebAppShell extends StatefulWidget {
  const _WebAppShell();

  @override
  State<_WebAppShell> createState() => _WebAppShellState();
}

class _WebAppShellState extends State<_WebAppShell> {
  int _index = 0;
  HazardLevel _lastSeen = HazardLevel.safe;
  bool _sosVisible = false;
  bool _browserNotifEnabled = false;
  bool _soundEnabled = true;

  @override
  void initState() {
    super.initState();
    _browserNotifEnabled = isBrowserNotificationGranted();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeEscalate(AppScope.of(context));
  }

  Future<void> _toggleBrowserNotif() async {
    if (_browserNotifEnabled) {
      setState(() => _browserNotifEnabled = false);
      return;
    }
    final granted = await requestBrowserNotificationPermission();
    if (!mounted) return;
    setState(() => _browserNotifEnabled = granted);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          granted
              ? 'Notifikasi browser diaktifkan.'
              : 'Izin notifikasi ditolak atau tidak didukung browser.',
        ),
      ),
    );
  }

  void _openSosDialog() {
    if (_sosVisible) return;
    _sosVisible = true;
    showWebSosDialog(context).whenComplete(() {
      if (mounted) _sosVisible = false;
    });
  }

  void _maybeEscalate(AppState state) {
    final level = state.level;
    if (level == HazardLevel.danger &&
        _lastSeen != HazardLevel.danger &&
        !state.isSnoozed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_browserNotifEnabled) {
          showBrowserHazardNotification(
            title: 'PERINGATAN BAHAYA AeroGuard',
            body:
                'Asap ${state.live.smokePpm} PPM • Suhu ${state.live.temperature.toStringAsFixed(1)} °C',
          );
        }
        if (_soundEnabled) {
          playHazardBeep();
        }
        _openSosDialog();
      });
    }
    _lastSeen = level;
  }

  Future<void> _showChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final nextCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Kata Sandi'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Kata Sandi Saat Ini'),
                validator: (v) => (v ?? '').isEmpty ? 'Wajib diisi' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: nextCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Kata Sandi Baru'),
                validator: (v) => (v ?? '').length < 6 ? 'Minimal 6 karakter' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await AppScope.read(context).changePassword(
          currentPassword: currentCtrl.text,
          newPassword: nextCtrl.text,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kata sandi berhasil diperbarui.')),
        );
      } on AuthException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }

    currentCtrl.dispose();
    nextCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeEscalate(state);
    });

    final isRealAdmin = state.userRole == 'admin';
    final screens = <Widget>[
      DesktopDashboardView(
        browserNotifEnabled: _browserNotifEnabled,
        soundEnabled: _soundEnabled,
        onToggleBrowserNotif: _toggleBrowserNotif,
        onToggleSound: () => setState(() => _soundEnabled = !_soundEnabled),
      ),
      const WebFloorplanView(),
      const WebHistoryView(),
      const WebDeviceSettingsView(),
      if (isRealAdmin) const WebAdminUsersView(),
    ];

    final activeIndex = _index.clamp(0, screens.length - 1);
    final width = MediaQuery.sizeOf(context).width;
    final useSidebar = width >= 900;

    if (!useSidebar) {
      return Scaffold(
        body: Column(
          children: [
            WebSosBanner(onOpenDialog: _openSosDialog),
            Expanded(child: IndexedStack(index: activeIndex, children: screens)),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: activeIndex,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.shield_outlined),
              selectedIcon: Icon(Icons.shield),
              label: 'Monitoring',
            ),
            const NavigationDestination(
              icon: Icon(Icons.view_in_ar_outlined),
              selectedIcon: Icon(Icons.view_in_ar),
              label: 'Denah 3D',
            ),
            const NavigationDestination(
              icon: Icon(Icons.analytics_outlined),
              selectedIcon: Icon(Icons.analytics),
              label: 'Riwayat',
            ),
            const NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Perangkat',
            ),
            if (isRealAdmin)
              const NavigationDestination(
                icon: Icon(Icons.manage_accounts_outlined),
                selectedIcon: Icon(Icons.manage_accounts),
                label: 'User',
              ),
          ],
        ),
      );
    }

    final theme = Theme.of(context);
    return Scaffold(
      body: Row(
        children: [
          _DesktopSidebar(
            selectedIndex: activeIndex,
            isAdmin: isRealAdmin,
            state: state,
            onSelect: (i) => setState(() => _index = i),
            onChangePassword: _showChangePasswordDialog,
          ),
          VerticalDivider(width: 1, color: theme.colorScheme.outlineVariant),
          Expanded(
            child: Column(
              children: [
                WebSosBanner(onOpenDialog: _openSosDialog),
                Expanded(child: IndexedStack(index: activeIndex, children: screens)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.selectedIndex,
    required this.isAdmin,
    required this.state,
    required this.onSelect,
    required this.onChangePassword,
  });

  final int selectedIndex;
  final bool isAdmin;
  final AppState state;
  final ValueChanged<int> onSelect;
  final VoidCallback onChangePassword;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = <({IconData icon, IconData selectedIcon, String label})>[
      (icon: Icons.shield_outlined, selectedIcon: Icons.shield, label: 'Monitoring'),
      (icon: Icons.view_in_ar_outlined, selectedIcon: Icons.view_in_ar, label: 'Denah 3D'),
      (icon: Icons.analytics_outlined, selectedIcon: Icons.analytics, label: 'Riwayat'),
      (icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: 'Perangkat'),
      if (isAdmin)
        (
          icon: Icons.manage_accounts_outlined,
          selectedIcon: Icons.manage_accounts,
          label: 'Kelola User',
        ),
    ];

    return Container(
      width: 240,
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.shield, size: 22, color: theme.colorScheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppConfig.appName,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Web Dashboard',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                final selected = i == selectedIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ListTile(
                    selected: selected,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    selectedTileColor: theme.colorScheme.primaryContainer,
                    leading: Icon(
                      selected ? item.selectedIcon : item.icon,
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      item.label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                      ),
                    ),
                    onTap: () => onSelect(i),
                  ),
                );
              },
            ),
          ),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        (state.userName.isNotEmpty ? state.userName[0] : 'U').toUpperCase(),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.userName.isNotEmpty ? state.userName : 'Pengguna',
                            style: theme.textTheme.labelLarge,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            state.userEmail,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isAdmin
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      state.userRole.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: isAdmin
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Ganti Kata Sandi',
                      onPressed: onChangePassword,
                      icon: const Icon(Icons.lock_reset, size: 20),
                    ),
                    IconButton(
                      tooltip: state.darkMode ? 'Mode Terang' : 'Mode Gelap',
                      onPressed: () => state.setDarkMode(!state.darkMode),
                      icon: Icon(
                        state.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                        size: 20,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => state.logout(),
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text('Keluar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
