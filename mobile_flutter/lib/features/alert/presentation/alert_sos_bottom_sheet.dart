import 'package:flutter/material.dart';

import 'alert_sos_screen.dart';

/// Convenience wrapper so the SOS view can be presented as a sheet.
class AlertSosBottomSheet extends StatelessWidget {
  const AlertSosBottomSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return const AlertSosScreen(asBottomSheet: true);
  }
}

/// Shows the SOS sheet. Resolves when the sheet is dismissed.
Future<void> showAlertSosSheet(
  BuildContext context, {
  void Function(BuildContext)? onSheetContext,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      onSheetContext?.call(sheetContext);
      return const FractionallySizedBox(
        heightFactor: 0.92,
        child: AlertSosBottomSheet(),
      );
    },
  );
}
