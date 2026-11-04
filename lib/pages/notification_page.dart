import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationPage extends StatefulWidget {
  const NotificationPage({super.key});

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage> {
  final SupabaseClient _supabase = Supabase.instance.client;

  List<NotificationItem> notifications = [];

  bool isLoading = true;
  String? errorMessage;

  Timer? _refreshTimer;
  final Set<String> _shownPopupIds = {};
  bool _hasCompletedInitialLoad = false;
  bool _isFetching = false;

  @override
  void initState() {
    super.initState();

    _loadNotifications();

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 5),
          (_) => _loadNotifications(showLoading: false),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  // AMBIL DATA NOTIFIKASI

  Future<void> _loadNotifications({
    bool showLoading = true,
  }) async {
    if (_isFetching) return;
    _isFetching = true;

    if (showLoading && mounted) {
      setState(() {
        isLoading = true;
        errorMessage = null;
      });
    }

    try {
      // Ambil data alert dari view v_alerts
      final alertResponse = await _supabase
          .from('v_alerts')
          .select(
        'id, device_id, created_at, resolved_at, tingkat, gas',
      )
          .eq('device_id', 'AEROS_01')
          .order('created_at', ascending: false)
          .limit(50);

      // Ambil nilai sensor terakhir dari device_state
      final deviceResponse = await _supabase
          .from('device_state')
          .select('last_co_ppm, last_co2_ppm')
          .eq('device_id', 'AEROS_01')
          .maybeSingle();

      final double? coValue = _toDouble(
        deviceResponse?['last_co_ppm'],
      );

      final double? co2Value = _toDouble(
        deviceResponse?['last_co2_ppm'],
      );

      final data = List<Map<String, dynamic>>.from(alertResponse);
      final List<NotificationItem> result = [];

      for (final item in data) {
        final alertId = item['id']?.toString() ?? '';

        final String tingkat =
            item['tingkat']?.toString().toLowerCase().trim() ?? '';

        final String gasInfo = _formatGas(item['gas']);

        final createdAt = DateTime.tryParse(
          item['created_at']?.toString() ?? '',
        );

        final resolvedAt = DateTime.tryParse(
          item['resolved_at']?.toString() ?? '',
        );

        // NOTIFIKASI WASPADA / BAHAYA

        if (createdAt != null &&
            (tingkat == 'waspada' || tingkat == 'bahaya')) {
          final notification = _createWarningNotification(
            status: tingkat,
            gasInfo: gasInfo,
            coValue: coValue,
            co2Value: co2Value,
            createdAt: createdAt,
            notificationId: alertId,
          );

          result.add(notification);

          // POPUP HANYA UNTUK KONDISI BAHAYA

          final popupKey = '$alertId:$tingkat';

          if (alertId.isNotEmpty) {
            if (tingkat == 'bahaya' &&
                _hasCompletedInitialLoad &&
                _shownPopupIds.add(popupKey)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  _showWarningPopup(notification);
                }
              });
            } else {
              _shownPopupIds.add(popupKey);
            }
          }
        }

        // NOTIFIKASI KEMBALI NORMAL

        if (resolvedAt != null) {
          result.add(
            NotificationItem(
              id: '${alertId}_resolved',
              type: NotificationType.normal,
              title: 'Kembali normal',
              subtitle: 'Episode peringatan telah selesai',
              time: _formatTime(resolvedAt),
              dateTime: resolvedAt,
            ),
          );
        }
      }

      result.sort(
            (a, b) => b.dateTime.compareTo(a.dateTime),
      );

      if (!mounted) return;

      setState(() {
        notifications = result;
        isLoading = false;
        errorMessage = null;
        _hasCompletedInitialLoad = true;
      });
    } catch (e) {
      debugPrint('Gagal mengambil data notifikasi: $e');

      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage = 'Gagal mengambil data notifikasi.\n$e';
      });
    } finally {
      _isFetching = false;
    }
  }

  // MEMBUAT NOTIFIKASI

  NotificationItem _createWarningNotification({
    required String status,
    required String gasInfo,
    required double? coValue,
    required double? co2Value,
    required DateTime createdAt,
    required String notificationId,
  }) {
    final bool isDanger = status == 'bahaya';

    final String title = isDanger
        ? 'BAHAYA: $gasInfo'
        : 'WASPADA: $gasInfo';

    final String coDescription = coValue == null
        ? 'CO: Belum tersedia'
        : 'CO: ${_formatValue(coValue)} ppm';

    final String co2Description = co2Value == null
        ? 'CO₂: Belum tersedia'
        : 'CO₂: ${_formatValue(co2Value)} ppm';

    return NotificationItem(
      id: notificationId,
      type: isDanger
          ? NotificationType.alert
          : NotificationType.warning,
      title: title,
      subtitle: '$coDescription • $co2Description',
      time: _formatTime(createdAt),
      dateTime: createdAt,
    );
  }

  // POPUP PERINGATAN BAHAYA

  void _showWarningPopup(NotificationItem notification) {
    if (!mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          icon: const Icon(
            Icons.warning_rounded,
            size: 48,
            color: Color(0xFFE53935),
          ),
          title: const Text(
            'BAHAYA!',
            textAlign: TextAlign.center,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                notification.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                notification.subtitle,
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Mengerti'),
            ),
          ],
        );
      },
    );
  }

  // FORMAT JENIS GAS

  String _formatGas(dynamic gas) {
    if (gas == null) return 'Gas tidak diketahui';

    if (gas is List) {
      if (gas.isEmpty) return 'Gas tidak diketahui';

      return gas
          .map((item) => item.toString())
          .join(', ');
    }

    return gas.toString();
  }

  // KONVERSI NILAI

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    return double.tryParse(value.toString());
  }

  // FORMAT ANGKA

  String _formatValue(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toStringAsFixed(2);
  }

  // FORMAT WAKTU

  String _formatTime(DateTime dateTime) {
    final localTime = dateTime.toLocal();

    return '${localTime.hour.toString().padLeft(2, '0')}:'
        '${localTime.minute.toString().padLeft(2, '0')}';
  }

  // BUILD HALAMAN

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF8F9FC),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // HEADER

            Padding(
              padding: const EdgeInsets.fromLTRB(
                24,
                22,
                20,
                18,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Notifikasi',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF303038),
                    ),
                  ),
                  IconButton(
                    onPressed: isLoading
                        ? null
                        : () => _loadNotifications(),
                    tooltip: 'Refresh',
                    icon: const Icon(
                      Icons.refresh,
                      size: 26,
                    ),
                  ),
                ],
              ),
            ),

            // LIST NOTIFIKASI

            Expanded(
              child: _buildNotificationList(),
            ),
          ],
        ),
      ),
    );
  }

  // LIST NOTIFIKASI

  Widget _buildNotificationList() {
    if (isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 42,
                color: Colors.grey.shade500,
              ),
              const SizedBox(height: 12),
              Text(
                errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF777780),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _loadNotifications(),
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (notifications.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.notifications_none_rounded,
              size: 50,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            const Text(
              'Belum ada notifikasi',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF777780),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Notifikasi akan muncul saat terjadi kejadian.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: Color(0xFF999999),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      itemCount: notifications.length,
      separatorBuilder: (context, index) {
        return const SizedBox(height: 10);
      },
      itemBuilder: (context, index) {
        final notification = notifications[index];

        return NotificationCard(
          type: notification.type,
          title: notification.title,
          subtitle: notification.subtitle,
          time: notification.time,
        );
      },
    );
  }
}

// MODEL NOTIFIKASI

class NotificationItem {
  final String id;
  final NotificationType type;
  final String title;
  final String subtitle;
  final String time;
  final DateTime dateTime;

  NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.time,
    required this.dateTime,
  });
}

// TIPE NOTIFIKASI

enum NotificationType {
  normal,
  warning,
  alert,
}

// CARD NOTIFIKASI

class NotificationCard extends StatelessWidget {
  final NotificationType type;
  final String title;
  final String subtitle;
  final String time;

  const NotificationCard({
    super.key,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.time,
  });

  Color get accentColor {
    switch (type) {
      case NotificationType.normal:
        return const Color(0xFF4CAF78);
      case NotificationType.warning:
        return const Color(0xFFFFA726);
      case NotificationType.alert:
        return const Color(0xFFE53935);
    }
  }

  Color get iconBackground {
    switch (type) {
      case NotificationType.normal:
        return const Color(0xFFE7F6EC);
      case NotificationType.warning:
        return const Color(0xFFFFF1DD);
      case NotificationType.alert:
        return const Color(0xFFFDE8E8);
    }
  }

  IconData get icon {
    switch (type) {
      case NotificationType.normal:
        return Icons.check_circle_rounded;
      case NotificationType.warning:
        return Icons.info_rounded;
      case NotificationType.alert:
        return Icons.warning_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: accentColor,
            width: 4,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        child: Row(
          children: [
            // ICON

            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: accentColor,
                size: 19,
              ),
            ),

            const SizedBox(width: 10),

            // TEKS

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF303038),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF777780),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            // WAKTU

            Text(
              time,
              style: const TextStyle(
                fontSize: 9,
                color: Color(0xFF777780),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
