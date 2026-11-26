
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'pages/home_page.dart';
import 'pages/auth_gate.dart';

// Plugin notifikasi lokal
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
FlutterLocalNotificationsPlugin();

bool localNotificationsReady = false;

// Channel notifikasi Android
const AndroidNotificationChannel dangerChannel =
AndroidNotificationChannel(
  'aeros_danger_channel',
  'AEROS - Peringatan Bahaya',
  description: 'Notifikasi ketika kondisi gas mencapai tingkat bahaya',
  importance: Importance.max,
  playSound: true,
);

// Menangani notifikasi ketika aplikasi berada di background
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
    RemoteMessage message,
    ) async {
  await Firebase.initializeApp();

  debugPrint('Background notification: ${message.messageId}');
}

// Inisialisasi notifikasi lokal
Future<void> initializeLocalNotifications() async {
  try {
    const AndroidInitializationSettings androidSettings =
    AndroidInitializationSettings('ic_launcher');

    const InitializationSettings initializationSettings =
    InitializationSettings(android: androidSettings);

    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
    );

    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(dangerChannel);

    localNotificationsReady = true;
    debugPrint('Local notifications initialized successfully');
  } catch (e) {
    localNotificationsReady = false;
    debugPrint('Local notification initialization failed: $e');
  }
}

// Menyimpan token FCM ke Supabase
Future<void> saveFcmToken([String? newToken]) async {
  String? token;

  // Tahap 1: Mengambil token FCM
  try {
    token = newToken ?? await FirebaseMessaging.instance.getToken();

    if (token == null || token.isEmpty) {
      debugPrint('TAHAP 1 GAGAL: Token FCM kosong atau null');
      return;
    }

    debugPrint('TAHAP 1 BERHASIL: Token FCM berhasil didapatkan');
  } catch (e) {
    debugPrint('TAHAP 1 GAGAL: Tidak bisa mengambil token FCM: $e');
    return;
  }

  // Tahap 2: Menyimpan token ke Supabase
  try {
    final response = await Supabase.instance.client
        .from('device_token')
        .upsert(
      {
        'device_id': 'AEROS_01',
        'fcm_token': token,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'fcm_token',
    )
        .select();

    debugPrint('TAHAP 2 BERHASIL: Token tersimpan ke Supabase');
    debugPrint('RESPONS SUPABASE: $response');
  } catch (e) {
    debugPrint('TAHAP 2 GAGAL: Tidak bisa menyimpan token: $e');
  }
}

// Memantau perubahan token FCM
void listenFcmTokenRefresh() {
  FirebaseMessaging.instance.onTokenRefresh.listen(
        (newToken) async {
      debugPrint('FCM token berubah');

      await saveFcmToken(newToken);
    },
    onError: (error) {
      debugPrint('FCM token refresh error: $error');
    },
  );
}

// Menampilkan pop-up notifikasi bahaya saat aplikasi terbuka
Future<void> showDangerNotification(RemoteMessage message) async {
  if (!localNotificationsReady) {
    debugPrint('Local notification is not ready');
    return;
  }

  try {
    const AndroidNotificationDetails androidDetails =
    AndroidNotificationDetails(
      'aeros_danger_channel',
      'AEROS - Peringatan Bahaya',
      channelDescription:
      'Notifikasi ketika kondisi gas mencapai tingkat bahaya',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
    );

    const NotificationDetails notificationDetails =
    NotificationDetails(android: androidDetails);

    final String title = message.notification?.title ??
        message.data['title']?.toString() ??
        'PERINGATAN BAHAYA AEROS';

    final String body = message.notification?.body ??
        message.data['body']?.toString() ??
        'Terdeteksi kondisi gas dalam tingkat bahaya. Segera lakukan tindakan pengamanan.';

    await flutterLocalNotificationsPlugin.show(
      id: DateTime.now()
          .millisecondsSinceEpoch
          .remainder(2147483647),
      title: title,
      body: body,
      notificationDetails: notificationDetails,
    );
  } catch (e) {
    debugPrint('Failed to show local notification: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inisialisasi Firebase
  await Firebase.initializeApp();

  // Handler notifikasi background
  FirebaseMessaging.onBackgroundMessage(
    firebaseMessagingBackgroundHandler,
  );

  // Inisialisasi Supabase
  await Supabase.initialize(
    url: 'https://etgvxjjthlnepdoitcxw.supabase.co',
    publishableKey: 'sb_publishable_1AViUfhp-i8F08g8RbygOg_xH2GOGkM',
  );

  // Inisialisasi notifikasi lokal
  await initializeLocalNotifications();

  // Meminta izin notifikasi
  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );

  // Meminta izin notifikasi Android 13 ke atas
  try {
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  } catch (e) {
    debugPrint('Notification permission request failed: $e');
  }

  // Mengambil dan menyimpan token FCM
  await saveFcmToken();

  // Memantau perubahan token FCM
  listenFcmTokenRefresh();

  // Menangani notifikasi saat aplikasi terbuka
  FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
    debugPrint('Foreground notification received');

    final String status = (
        message.data['status'] ??
            message.data['tingkat'] ??
            message.data['alert_type'] ??
            ''
    ).toString().toLowerCase();

    debugPrint('Notification status: $status');

    // Pop-up hanya muncul jika status Bahaya
    if (status == 'bahaya') {
      await showDangerNotification(message);
    }
  });

  // Jalankan aplikasi
  runApp(const MonitoringApp());
}

class MonitoringApp extends StatelessWidget {
  const MonitoringApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AEROS',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFFF8F9FC),
      ),
      home: const AuthGate(),
    );
  }
}
