import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'alert_notifier.dart';

const _topic = 'aeroguard_alerts';

/// Dijalankan Android di isolate terpisah saat pesan datang dan aplikasi
/// tertutup / di latar, sehingga harus top-level dan memuat Firebase sendiri.
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  await _showAlarm(message);
}

Future<void> _showAlarm(RemoteMessage message) async {
  final body = message.data['body'] ?? '';
  switch (message.data['type']) {
    case 'FIRE_ALERT':
      await AlertNotifier().showDanger(body.isEmpty ? 'Bahaya kebakaran terdeteksi.' : body);
    case 'WARNING':
      await AlertNotifier().showWarning(body);
    case 'ALERT_CLEAR':
      await AlertNotifier().clear();
  }
}

/// Push FCM dari backend (topik `aeroguard_alerts`) sebagai jalur cadangan
/// saat koneksi MQTT aplikasi mati karena aplikasi ditutup Android.
///
/// Pesan berupa data-only (tanpa `notification`) supaya yang tampil adalah alarm
/// buatan [AlertNotifier] (suara alarm, tembus senyap/DND), bukan notifikasi biasa.
/// Tanpa `google-services.json` Firebase gagal dimuat dan push dilewati saja.
class PushService {
  static bool _ready = false;

  static Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_showAlarm);
      _ready = true;
    } catch (e) {
      debugPrint('Push FCM nonaktif (google-services.json belum dipasang?): $e');
    }
  }

  /// Hanya pengguna yang sudah masuk yang menerima alarm.
  static Future<void> subscribe() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.subscribeToTopic(_topic);
    } catch (e) {
      debugPrint('Gagal berlangganan topik push: $e');
    }
  }

  static Future<void> unsubscribe() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic(_topic);
    } catch (e) {
      debugPrint('Gagal berhenti berlangganan topik push: $e');
    }
  }
}
