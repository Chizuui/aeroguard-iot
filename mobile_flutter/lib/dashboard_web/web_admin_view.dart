import 'package:flutter/material.dart';

import 'web_admin_users_view.dart';
import 'web_backup_view.dart';

/// Tab Admin: Kelola User + Backup & Restore. TabBar yang sama dipasang di
/// app bar kedua halaman sehingga header terlihat diam saat berpindah.
class WebAdminView extends StatelessWidget {
  const WebAdminView({super.key});

  static const _tabs = TabBar(
    tabs: [
      Tab(icon: Icon(Icons.manage_accounts_outlined), text: 'Pengguna'),
      Tab(icon: Icon(Icons.backup_outlined), text: 'Backup & Restore'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 2,
      child: TabBarView(
        physics: NeverScrollableScrollPhysics(),
        children: [
          WebAdminUsersView(bottom: _tabs),
          WebBackupView(bottom: _tabs),
        ],
      ),
    );
  }
}
