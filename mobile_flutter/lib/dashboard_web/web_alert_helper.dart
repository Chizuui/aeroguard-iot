import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Unduh bytes CSV langsung melalui browser tanpa plugin tambahan.
void downloadCsvBytes(List<int> bytes, String filename) {
  try {
    final encoded = Uri.encodeComponent(utf8.decode(bytes, allowMalformed: true));
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = 'data:text/csv;charset=utf-8,$encoded';
    anchor.download = filename;
    web.document.body?.appendChild(anchor);
    anchor.click();
    web.document.body?.removeChild(anchor);
  } catch (e) {
    debugPrint('Gagal mengunduh CSV: $e');
  }
}

/// Cek apakah browser mendukung Web Notification API dan izinnya sudah granted.
bool isBrowserNotificationGranted() {
  try {
    return web.Notification.permission == 'granted';
  } catch (_) {
    return false;
  }
}

/// Minta izin Web Notification ke pengguna browser.
Future<bool> requestBrowserNotificationPermission() async {
  try {
    if (web.Notification.permission == 'granted') return true;
    final result = await web.Notification.requestPermission().toDart;
    return result.toDart == 'granted';
  } catch (e) {
    debugPrint('Browser notification tidak tersedia: $e');
    return false;
  }
}

/// Tampilkan notifikasi desktop browser saat status BAHAYA terdeteksi.
void showBrowserHazardNotification({
  required String title,
  required String body,
}) {
  try {
    if (web.Notification.permission != 'granted') return;
    web.Notification(
      title,
      web.NotificationOptions(
        body: body,
        tag: 'aeroguard-hazard',
        renotify: true,
      ),
    );
  } catch (e) {
    debugPrint('Gagal menampilkan notifikasi browser: $e');
  }
}

/// Bunyikan nada peringatan singkat via Web Audio API.
void playHazardBeep() {
  try {
    final ctx = web.AudioContext();
    final osc = ctx.createOscillator();
    final gain = ctx.createGain();
    osc.type = 'square';
    osc.frequency.value = 880;
    gain.gain.value = 0.08;
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + 0.25);
  } catch (e) {
    debugPrint('Gagal memutar audio alarm: $e');
  }
}
