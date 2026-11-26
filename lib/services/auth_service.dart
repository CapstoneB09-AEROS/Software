import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  // Singleton pattern
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final SupabaseClient _supabase = Supabase.instance.client;
  static const String _prefSessionTokenKey = 'aeros_session_token';

  StreamSubscription? _sessionSubscription;

  User? get currentUser => _supabase.auth.currentUser;
  Session? get currentSession => _supabase.auth.currentSession;
  Stream<AuthState> get onAuthStateChange => _supabase.auth.onAuthStateChange;

  /// Ambil token sesi yang tersimpan di perangkat lokal
  Future<String?> getLocalSessionToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefSessionTokenKey);
  }

  /// Simpan token sesi baru di perangkat lokal
  Future<void> _saveLocalSessionToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSessionTokenKey, token);
  }

  /// Buat token acak untuk sesi baru
  String _generateSessionToken() {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final randomPart = Random().nextInt(9999999);
    return 'sess_${timestamp}_$randomPart';
  }

  /// Daftarkan sesi unik baru ke database Supabase
  Future<void> registerNewSession() async {
    final user = currentUser;
    if (user == null) return;

    final newToken = _generateSessionToken();
    await _saveLocalSessionToken(newToken);

    try {
      await _supabase.from('user_sessions').upsert({
        'user_id': user.id,
        'session_token': newToken,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      debugPrint('Sesi baru berhasil didaftarkan: $newToken');
    } catch (e) {
      debugPrint(
        'Peringatan: Gagal menyimpan sesi ke tabel user_sessions (Pastikan tabel sudah dibuat di Supabase): $e',
      );
    }
  }

  /// Pantau perubahan sesi secara Realtime.
  /// Jika akun login di perangkat lain, session_token di server akan berubah
  /// dan perangkat ini otomatis ter-logout.
  void startSessionListener({required VoidCallback onForceLogout}) {
    stopSessionListener();
    final user = currentUser;
    if (user == null) return;

    try {
      _sessionSubscription = _supabase
          .from('user_sessions')
          .stream(primaryKey: ['user_id'])
          .eq('user_id', user.id)
          .listen(
        (List<Map<String, dynamic>> records) async {
          if (records.isNotEmpty) {
            final serverToken = records.first['session_token'];
            final localToken = await getLocalSessionToken();

            // Jika token di server berbeda dari token yang tersimpan di HP ini
            if (localToken != null &&
                serverToken != null &&
                serverToken != localToken) {
              debugPrint(
                'Akun telah login di perangkat lain! Menutup sesi perangkat ini...',
              );
              await signOut();
              onForceLogout();
            }
          }
        },
        onError: (error) {
          debugPrint('Error pada session listener: $error');
        },
      );
    } catch (e) {
      debugPrint('Gagal mengaktifkan session listener: $e');
    }
  }

  void stopSessionListener() {
    _sessionSubscription?.cancel();
    _sessionSubscription = null;
  }

  /// Login dengan Email dan Password
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _supabase.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );

    if (response.user != null) {
      await registerNewSession();
    }

    return response;
  }

  /// Registrasi akun baru dengan Email dan Password
  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    final response = await _supabase.auth.signUp(
      email: email.trim(),
      password: password,
    );

    if (response.session != null && response.user != null) {
      await registerNewSession();
    }

    return response;
  }

  /// Logout akun
  Future<void> signOut() async {
    stopSessionListener();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefSessionTokenKey);
    } catch (_) {}

    try {
      await _supabase.auth.signOut();
    } catch (e) {
      debugPrint('Error saat signOut: $e');
    }
  }
}
