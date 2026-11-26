import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final SupabaseClient _supabase = Supabase.instance.client;

  String selectedSensor = 'CO';

  List<Map<String, dynamic>> sensorReadings = [];
  List<Map<String, dynamic>> alertLogs = [];

  bool isLoading = true;
  bool isAlertLoading = true;

  String? errorMessage;
  String? alertErrorMessage;

  DateTime? dataDate;

  // INIT

  @override
  void initState() {
    super.initState();
    _loadSensorReadings();
    _loadAlertLogs();
  }

  // AMBIL DATA SENSOR

  Future<void> _loadSensorReadings() async {
    if (!mounted) return;

    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final response = await _supabase
          .from('sensor_readings')
          .select('co_ppm, co2_ppm, status, measured_at')
          .eq('device_id', 'AEROS_01')
          .order('measured_at', ascending: false)
          .limit(500);

      final List<Map<String, dynamic>> data =
      List<Map<String, dynamic>>.from(response);

      if (data.isEmpty) {
        if (!mounted) return;

        setState(() {
          sensorReadings = [];
          dataDate = null;
          isLoading = false;
        });

        return;
      }

      // TENTUKAN TANGGAL DATA TERBARU

      DateTime? latestDate;

      for (final item in data) {
        final measuredAt = DateTime.tryParse(
          item['measured_at']?.toString() ?? '',
        );

        if (measuredAt == null) continue;

        final localDate = measuredAt.toLocal();

        latestDate = DateTime(
          localDate.year,
          localDate.month,
          localDate.day,
        );

        break;
      }

      // FILTER DATA PADA TANGGAL TERBARU

      List<Map<String, dynamic>> filteredData = [];

      final selectedDate = latestDate;

      if (selectedDate != null) {
        filteredData = data.where((item) {
          final measuredAt = DateTime.tryParse(
            item['measured_at']?.toString() ?? '',
          );

          if (measuredAt == null) return false;

          final localDate = measuredAt.toLocal();

          return localDate.year == selectedDate.year &&
              localDate.month == selectedDate.month &&
              localDate.day == selectedDate.day;
        }).toList();

        // URUTKAN DARI TERLAMA KE TERBARU

        filteredData.sort((a, b) {
          final dateA = DateTime.tryParse(
            a['measured_at']?.toString() ?? '',
          );

          final dateB = DateTime.tryParse(
            b['measured_at']?.toString() ?? '',
          );

          if (dateA == null || dateB == null) return 0;

          return dateA.compareTo(dateB);
        });
      }

      if (!mounted) return;

      setState(() {
        sensorReadings = filteredData;
        dataDate = latestDate;
        isLoading = false;
      });
    } catch (e) {
      debugPrint('Gagal mengambil sensors_readings: $e');

      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage = 'Gagal mengambil data sensor.\n$e';
      });
    }
  }

  // AMBIL DATA LOG KEJADIAN

  Future<void> _loadAlertLogs() async {
    if (!mounted) return;

    setState(() {
      isAlertLoading = true;
      alertErrorMessage = null;
    });

    try {
      final response = await _supabase
          .from('v_alerts')
          .select(
        'id, device_id, created_at, resolved_at, tingkat, gas',
      )
          .eq('device_id', 'AEROS_01')
          .order('created_at', ascending: false)
          .limit(50);

      final List<Map<String, dynamic>> data =
      List<Map<String, dynamic>>.from(response);

      if (!mounted) return;

      setState(() {
        alertLogs = data;
        isAlertLoading = false;
      });
    } catch (e) {
      debugPrint('Gagal mengambil v_alerts: $e');

      if (!mounted) return;

      setState(() {
        isAlertLoading = false;
        alertErrorMessage = 'Gagal mengambil riwayat peringatan.\n$e';
      });
    }
  }

  // REFRESH SEMUA DATA

  Future<void> _refreshData() async {
    await Future.wait([
      _loadSensorReadings(),
      _loadAlertLogs(),
    ]);
  }

  // DATA GRAFIK

  List<FlSpot> get chartData {
    final List<FlSpot> spots = [];

    for (int i = 0; i < sensorReadings.length; i++) {
      final reading = sensorReadings[i];

      final dynamic rawValue = selectedSensor == 'CO'
          ? reading['co_ppm']
          : reading['co2_ppm'];

      if (rawValue == null) continue;

      final value = double.tryParse(rawValue.toString()) ?? 0;

      spots.add(FlSpot(i.toDouble(), value));
    }

    return spots;
  }

  // NILAI MAKSIMUM Y

  double get maxY {
    if (sensorReadings.isEmpty) {
      return selectedSensor == 'CO' ? 100 : 5000;
    }

    double highest = 0;

    for (final reading in sensorReadings) {
      final dynamic rawValue = selectedSensor == 'CO'
          ? reading['co_ppm']
          : reading['co2_ppm'];

      if (rawValue == null) continue;

      final value = double.tryParse(rawValue.toString()) ?? 0;

      if (value > highest) {
        highest = value;
      }
    }

    if (selectedSensor == 'CO') {
      if (highest < 100) return 100;

      return ((highest / 20).ceil() * 20).toDouble();
    }

    if (highest < 5000) return 5000;

    return ((highest / 1000).ceil() * 1000).toDouble();
  }

  // INTERVAL Y

  double get intervalY {
    if (selectedSensor == 'CO') {
      return (maxY / 5).ceilToDouble();
    }

    return 1000;
  }

  // FORMAT WAKTU

  String _formatTime(DateTime dateTime) {
    final localTime = dateTime.toLocal();

    return '${localTime.hour.toString().padLeft(2, '0')}.'
        '${localTime.minute.toString().padLeft(2, '0')}';
  }

  // FORMAT TANGGAL

  String _formatDate(DateTime? date) {
    if (date == null) return 'Harian';

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  // LABEL X

  String _getBottomLabel(double value) {
    if (sensorReadings.isEmpty) return '';

    final index = value.round();

    if (index < 0 || index >= sensorReadings.length) {
      return '';
    }

    final measuredAt = DateTime.tryParse(
      sensorReadings[index]['measured_at']?.toString() ?? '',
    );

    if (measuredAt == null) return '';

    return _formatTime(measuredAt);
  }

  // FORMAT GAS

  String _formatGas(dynamic gas) {
    if (gas == null) return 'Gas tidak diketahui';

    if (gas is List) {
      if (gas.isEmpty) return 'Gas tidak diketahui';

      return gas.map((item) => item.toString()).join(', ');
    }

    return gas.toString();
  }

  // BUILD

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FC),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // HEADER

            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 22, 20, 28),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF5B82D8),
                    Color(0xFF8BB2E8),
                  ],
                ),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(30),
                  bottomRight: Radius.circular(30),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // JUDUL + DROPDOWN

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Riwayat',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dataDate == null
                                ? 'Harian'
                                : 'Harian • ${_formatDate(dataDate)}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),

                      Row(
                        children: [
                          // REFRESH

                          IconButton(
                            onPressed: (isLoading || isAlertLoading)
                                ? null
                                : _refreshData,
                            icon: const Icon(
                              Icons.refresh,
                              color: Colors.white,
                            ),
                            tooltip: 'Refresh',
                          ),

                          // DROPDOWN

                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedSensor,
                                dropdownColor: Colors.white,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down,
                                  color: Colors.white,
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'CO',
                                    child: Text(
                                      'CO',
                                      style: TextStyle(
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'CO₂',
                                    child: Text(
                                      'CO₂',
                                      style: TextStyle(
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value == null) return;

                                  setState(() {
                                    selectedSensor = value;
                                  });
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // GRAFIK

                  Container(
                    height: 260,
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 18, 18, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _buildChart(),
                  ),
                ],
              ),
            ),

            // LOG KEJADIAN

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Log Kejadian',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF222222),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildAlertLogs(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // CHART

  Widget _buildChart() {
    if (isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.error_outline,
                size: 32,
                color: Colors.grey,
              ),
              const SizedBox(height: 8),
              Text(
                errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _loadSensorReadings,
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (chartData.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selectedSensor == 'CO' ? Icons.air : Icons.cloud,
              size: 36,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 8),
            const Text(
              'Belum ada data sensor.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      );
    }

    // INTERVAL X

    double xInterval = 1;

    if (chartData.length > 10) {
      xInterval = (chartData.length / 5).ceil().toDouble();
    }

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: chartData.length <= 1
            ? 1
            : (chartData.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,

        // GRID

        gridData: FlGridData(
          show: true,
          horizontalInterval: intervalY,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (value) {
            return FlLine(
              strokeWidth: 1,
              color: Colors.grey.withValues(alpha: 0.25),
            );
          },
        ),

        // BORDER

        borderData: FlBorderData(show: false),

        // TITLES

        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),

          // Y AXIS

          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 38,
              interval: intervalY,
              getTitlesWidget: (value, meta) {
                return Text(
                  value.toInt().toString(),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.black54,
                  ),
                );
              },
            ),
          ),

          // X AXIS

          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 25,
              interval: xInterval,
              getTitlesWidget: (value, meta) {
                return Text(
                  _getBottomLabel(value),
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.black54,
                  ),
                );
              },
            ),
          ),
        ),

        // TOUCH / TOOLTIP

        lineTouchData: LineTouchData(
          enabled: true,
          handleBuiltInTouches: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final index = spot.x.round();

                if (index < 0 || index >= sensorReadings.length) {
                  return null;
                }

                final reading = sensorReadings[index];

                final measuredAt = DateTime.tryParse(
                  reading['measured_at']?.toString() ?? '',
                );

                final time = measuredAt != null
                    ? _formatTime(measuredAt)
                    : '--.--';

                final value = spot.y.toStringAsFixed(2);

                return LineTooltipItem(
                  '$selectedSensor\n$value ppm\n$time',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                );
              }).whereType<LineTooltipItem>().toList();
            },
          ),
        ),

        // DATA LINE

        lineBarsData: [
          LineChartBarData(
            spots: chartData,
            isCurved: true,
            curveSmoothness: 0.25,
            barWidth: 2,
            color: const Color(0xFF8FCB8F),
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF8FCB8F).withValues(alpha: 0.45),
                  const Color(0xFF8FCB8F).withValues(alpha: 0.05),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // LOG KEJADIAN

  Widget _buildAlertLogs() {
    if (isAlertLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (alertErrorMessage != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.error_outline,
              color: Colors.red,
              size: 32,
            ),
            const SizedBox(height: 8),
            Text(
              alertErrorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black54,
              ),
            ),
            TextButton(
              onPressed: _loadAlertLogs,
              child: const Text('Coba lagi'),
            ),
          ],
        ),
      );
    }

    if (alertLogs.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Column(
          children: [
            Icon(
              Icons.notifications_none,
              size: 36,
              color: Colors.grey,
            ),
            SizedBox(height: 8),
            Text(
              'Belum ada kejadian.',
              style: TextStyle(
                fontSize: 13,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: alertLogs.map((log) {
        final String alertType =
        (log['tingkat'] ?? 'unknown').toString().toLowerCase();

        final String gasInfo = _formatGas(log['gas']);

        final DateTime? createdAt = DateTime.tryParse(
          log['created_at']?.toString() ?? '',
        );

        final DateTime? resolvedAt = DateTime.tryParse(
          log['resolved_at']?.toString() ?? '',
        );

        final bool isDanger = alertType == 'bahaya';

        final Color alertColor =
        isDanger ? Colors.red : Colors.orange;

        final String alertLabel = alertType == 'bahaya'
            ? 'BAHAYA'
            : alertType == 'waspada'
            ? 'WASPADA'
            : alertType.toUpperCase();

        final String handlingStatus =
        resolvedAt != null ? 'Selesai' : 'Belum ditangani';

        final Color handlingColor =
        resolvedAt != null ? Colors.green : Colors.orange;

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 5,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // IKON PERINGATAN

              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: alertColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: alertColor,
                  size: 23,
                ),
              ),

              const SizedBox(width: 12),

              // INFORMASI KEJADIAN

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Peringatan $alertLabel',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF222222),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: alertColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            alertLabel,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: alertColor,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 6),

                    Text(
                      createdAt != null
                          ? '${createdAt.toLocal().day.toString().padLeft(2, '0')}/'
                          '${createdAt.toLocal().month.toString().padLeft(2, '0')}/'
                          '${createdAt.toLocal().year} • '
                          '${_formatTime(createdAt)}'
                          : 'Waktu tidak diketahui',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      'Gas terdeteksi: $gasInfo',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black87,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Row(
                      children: [
                        Icon(
                          resolvedAt != null
                              ? Icons.check_circle_outline
                              : Icons.pending_outlined,
                          size: 14,
                          color: handlingColor,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          handlingStatus,
                          style: TextStyle(
                            fontSize: 11,
                            color: handlingColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
