import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseService {
  final SupabaseClient _supabase = Supabase.instance.client;

  static const String deviceId = 'AEROS_01';

  // Mengambil kondisi terkini perangkat.
  Future<Map<String, dynamic>?> getDeviceState() async {
    final state = await _supabase
        .from('device_state')
        .select(
      'device_id, status, buzzer_state, window_status, '
          'connection_status, active_alert_id, updated_at, '
          'last_seen_at, last_co_ppm, last_co2_ppm',
    )
        .eq('device_id', deviceId)
        .maybeSingle();

    if (state == null) {
      return null;
    }

    return {
      ...state,
      'last_co_ppm': state['last_co_ppm'] ?? 0,
      'last_co2_ppm': state['last_co2_ppm'] ?? 0,
    };
  }

  // Mengambil riwayat pembacaan sensor untuk grafik.
  Future<List<Map<String, dynamic>>> getSensorReadings({
    int limit = 50,
  }) async {
    final response = await _supabase
        .from('sensor_readings')
        .select(
      'device_id, co_ppm, co2_ppm, status, '
          'measured_at, received_at, co_peak_ppm, '
          'co2_peak_ppm, co_peak_second, co2_peak_second, '
          'co_level, co2_level, window_status, buzzer_state, event_id',
    )
        .eq('device_id', deviceId)
        .order('measured_at', ascending: false)
        .limit(limit);

    return List<Map<String, dynamic>>.from(response);
  }

  // Mengambil riwayat peringatan.
  Future<List<Map<String, dynamic>>> getAlerts({
    int limit = 50,
  }) async {
    final response = await _supabase
        .from('v_alerts')
        .select(
      'id, device_id, created_at, resolved_at, tingkat, gas',
    )
        .eq('device_id', deviceId)
        .order('created_at', ascending: false)
        .limit(limit);

    return List<Map<String, dynamic>>.from(response);
  }

  // Mengambil detail gas berdasarkan ID peringatan.
  Future<List<Map<String, dynamic>>> getAlertGas(
      String alertId,
      ) async {
    final response = await _supabase
        .from('v_alert_gas')
        .select(
      'alert_id, gas, tingkat_maks, puncak_ppm, mulai_at',
    )
        .eq('alert_id', alertId);

    return List<Map<String, dynamic>>.from(response);
  }
}
