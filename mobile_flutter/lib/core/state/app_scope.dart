import 'package:flutter/widgets.dart';

import 'app_state.dart';

/// Exposes the single [AppState] to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope tidak ditemukan di atas context ini');
    return scope!.notifier!;
  }

  /// Non-listening access for callbacks that only need to send a command.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope tidak ditemukan di atas context ini');
    return scope!.notifier!;
  }
}
