import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/state/app_scope.dart';
import '../../core/theme/aeroguard_theme.dart';
import '../../features/profile/presentation/profile_dialog.dart';
/// Shared top bar: brand, room subtitle, connection chip, avatar.
/// Every tab uses this so the four destinations stay visually uniform.
class AeroGuardAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AeroGuardAppBar({
    super.key,
    this.title = AppConfig.appName,
    this.subtitle = AppConfig.roomLabel,
    this.showBack = false,
    this.actions,
    this.bottom,
  });

  final String title;
  final String subtitle;
  final bool showBack;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize =>
      Size.fromHeight(72 + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);

    return AppBar(
      toolbarHeight: 72,
      bottom: bottom,
      leading: showBack
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Kembali',
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : null,
      automaticallyImplyLeading: false,
      titleSpacing: showBack ? 0 : 16,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: theme.appBarTheme.titleTextStyle),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        ...?actions,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConnectionChip(label: state.connectionLabel, live: state.isLive),
              const SizedBox(width: 8),
              _Avatar(
                name: state.userName,
                role: state.userRole,
                photoUrl: state.userPhotoUrl,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ConnectionChip extends StatelessWidget {
  const ConnectionChip({super.key, required this.label, required this.live});

  final String label;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final safety = context.safety;
    final color = live ? safety.safe : context.safety.warning;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: live ? safety.safeContainer : safety.warningContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.role, this.photoUrl});

  final String name;
  final String role;
  final String? photoUrl;

  Widget _buildAvatarContent(BuildContext context, String initials) {
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      if (photoUrl == 'preset:shield') {
        return const Icon(Icons.shield, size: 20, color: Colors.white);
      }
      if (photoUrl == 'preset:engineering') {
        return const Icon(Icons.engineering, size: 20, color: Colors.white);
      }
      if (photoUrl == 'preset:fire') {
        return const Icon(Icons.local_fire_department, size: 20, color: Colors.white);
      }
      if (photoUrl == 'preset:security') {
        return const Icon(Icons.security, size: 20, color: Colors.white);
      }
      if (photoUrl!.startsWith('http')) {
        return ClipOval(
          child: Image.network(
            photoUrl!,
            width: 36,
            height: 36,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Text(
              initials,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
            ),
          ),
        );
      }
    }
    return Text(
      initials,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? 'AG'
        : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0]).join().toUpperCase();
    final safety = context.safety;
    final isAdmin = role == 'admin';

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => ProfileDialog.show(context),
      child: Tooltip(
        message: 'Profil Pengguna (${isAdmin ? 'Admin' : 'Viewer'})',
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: _buildAvatarContent(context, initials),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: isAdmin ? safety.safe : safety.warning,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  isAdmin ? 'A' : 'V',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
