import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notifikasi darurat Android (status BAHAYA).
///
/// Dibuat sebagai alarm, bukan notifikasi biasa, supaya tetap berbunyi saat
/// ponsel mode senyap / Jangan Ganggu:
///  * kategori ALARM + `AudioAttributesUsage.alarm` -> memakai volume alarm,
///    yang tidak ikut senyap dan lolos pengecualian "Alarm" di mode DND;
///  * `fullScreenIntent` -> layar menyala dan aplikasi terbuka di layar kunci;
///  * `bypassDnd` -> menembus DND penuh, hanya bila pengguna memberi
///    "Akses Jangan Ganggu" (Android tidak mengizinkan aplikasi memberinya sendiri).
///
/// Di web dan platform lain semua method tidak melakukan apa-apa.
class AlertNotifier {
  // Setelan channel Android tidak bisa diubah dari kode setelah dibuat, jadi
  // varian dengan/ tanpa bypassDnd memakai id berbeda.
  static const _channelStd = 'aeroguard_alarm';
  static const _channelDnd = 'aeroguard_alarm_dnd';
  static const _channelWarn = 'aeroguard_warning';
  static const _notificationId = 1001; // satu id: WASPADA/BAHAYA saling menggantikan

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    if (!_supported || _ready) return;
    // Dipanggil dari AppState.boot(): kegagalan plugin notifikasi tidak boleh
    // menggagalkan pemulihan sesi dan sambungan MQTT sesudahnya.
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      await _createChannels();
      _ready = true;
    } catch (e) {
      debugPrint('Notifikasi alarm tidak tersedia: $e');
    }
  }

  Future<void> _createChannels() async {
    final android = _android;
    if (android == null) return;
    await android.createNotificationChannel(const AndroidNotificationChannel(
      _channelWarn,
      'Peringatan Waspada',
      description: 'Status WASPADA dari sensor AeroGuard',
      importance: Importance.high,
    ));
    for (final dnd in [false, true]) {
      await android.createNotificationChannel(AndroidNotificationChannel(
        dnd ? _channelDnd : _channelStd,
        dnd ? 'Alarm Kebakaran (tembus DND)' : 'Alarm Kebakaran',
        description: 'Peringatan BAHAYA dari sensor AeroGuard',
        importance: Importance.max,
        bypassDnd: dnd,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
        enableVibration: true,
        vibrationPattern: _vibration,
      ));
    }
  }

  static final _vibration = Int64List.fromList([0, 800, 400, 800, 400, 800]);

  /// Izin dasar: tampilkan notifikasi + layar penuh di layar kunci.
  Future<void> requestPermissions() async {
    if (!_supported) return;
    await init();
    if (!_ready) return;
    final android = _android;
    await android?.requestNotificationsPermission();
    await android?.requestFullScreenIntentPermission();
  }

  /// Apakah aplikasi sudah boleh menembus Jangan Ganggu.
  Future<bool> get dndAccessGranted async =>
      _supported && (await _android?.hasNotificationPolicyAccess() ?? false);

  /// Membuka layar pengaturan sistem "Akses Jangan Ganggu" (pengguna yang mengaktifkan).
  Future<void> requestDndAccess() async {
    if (!_supported) return;
    await _android?.requestNotificationPolicyAccess();
  }

  Future<void> showDanger(String body) async {
    if (!_supported) return;
    await init();
    if (!_ready) return;
    final channel = await dndAccessGranted ? _channelDnd : _channelStd;
    await _plugin.show(
      id: _notificationId,
      title: 'BAHAYA KEBAKARAN TERDETEKSI',
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          channel == _channelDnd ? 'Alarm Kebakaran (tembus DND)' : 'Alarm Kebakaran',
          channelDescription: 'Peringatan BAHAYA dari sensor AeroGuard',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          visibility: NotificationVisibility.public,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          // FLAG_INSISTENT: suara berulang sampai notifikasi dibuka / digeser.
          additionalFlags: Int32List.fromList([4]),
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  /// Notifikasi biasa (bukan alarm) untuk status WASPADA.
  Future<void> showWarning(String body) async {
    if (!_supported) return;
    await init();
    if (!_ready) return;
    await _plugin.cancel(id: _notificationId); // hentikan suara alarm bila sebelumnya BAHAYA
    await _plugin.show(
      id: _notificationId,
      title: 'WASPADA: pantau kondisi ruangan',
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelWarn,
          'Peringatan Waspada',
          channelDescription: 'Status WASPADA dari sensor AeroGuard',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  /// Dipanggil saat kondisi kembali normal. init() dulu karena push latar
  /// berjalan di isolate baru yang belum menginisialisasi plugin.
  Future<void> clear() async {
    if (!_supported) return;
    await init();
    if (!_ready) return;
    await _plugin.cancel(id: _notificationId);
  }
}
