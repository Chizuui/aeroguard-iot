import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Local emergency notifications with a dedicated max-importance channel.
///
/// Push (FCM) is *not* wired in the Flutter client: no google-services.json is
/// shipped, so the app never claims remote push is active. The backend exposes
/// a hook in `cloud/node-a-backend/src/services/fcm.service.ts`.
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const AndroidNotificationChannel fireChannel = AndroidNotificationChannel(
    'aeroguard_fire_channel',
    'Peringatan Darurat Kebakaran',
    description: 'Channel prioritas tertinggi untuk sirine kebakaran dan gas pekat',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('custom_siren'),
    enableVibration: true,
  );

  static Future<void> initialize() async {
    if (kIsWeb) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings: settings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(fireChannel);
    // Android 13+ runtime permission.
    await androidPlugin?.requestNotificationsPermission();
    _ready = true;
  }

  static Future<void> triggerEmergencyAlert({
    required String title,
    required String body,
  }) async {
    if (!_ready) return;
    if (!kIsWeb && Platform.isAndroid) {
      await _plugin.show(
        id: 999,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            fireChannel.id,
            fireChannel.name,
            channelDescription: fireChannel.description,
            importance: Importance.max,
            priority: Priority.high,
            fullScreenIntent: true,
            playSound: true,
            ongoing: true,
            category: AndroidNotificationCategory.alarm,
          ),
        ),
      );
    }
  }

  static Future<void> cancelEmergencyAlert() async {
    if (!_ready) return;
    await _plugin.cancel(id: 999);
  }
}
