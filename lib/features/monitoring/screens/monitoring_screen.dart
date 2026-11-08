import 'package:flutter/material.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../models/monitoring_data.dart';
import '../services/monitoring_service.dart';
import '../widgets/chamber_status_card.dart';
import '../widgets/current_sensor_card.dart';
import '../widgets/latest_readings_table_card.dart';
import '../widgets/monitoring_chart_card.dart';
import '../widgets/telemetry_line_chart.dart';
import '../../device_control/models/device_control_state.dart';
import '../../device_control/models/device_mode.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/device_controller.dart';
import '../../devices/widgets/device_selector.dart';
import '../../notifications/widgets/notification_bell_button.dart';

import '../services/monitoring_api_service.dart';
import '../../sensor/services/telemetry_service.dart';

/// Screen utama untuk modul Monitoring yang sepenuhnya Device-Scoped
class MonitoringScreen extends StatefulWidget {
  final MonitoringApiService? apiService;

  const MonitoringScreen({super.key, this.apiService});

  @override
  State<MonitoringScreen> createState() => _MonitoringScreenState();
}

class _MonitoringScreenState extends State<MonitoringScreen> {
  late final MonitoringApiService _apiService;
  String _tempHumidityPeriod = '6H';
  String _lightPeriod = '6H';
  String _waterLevelPeriod = '6H';

  String? _lastLoadedSlaveKey;
  final Map<String, List<TelemetryPoint>> _cachedPointsByPeriod = {};
  List<SensorReadingRow>? _serverReadings;
  String? _dbTimeText;
  String? _dbDateText;

  @override
  void initState() {
    super.initState();
    _apiService = widget.apiService ?? MonitoringApiService();
    final currentKey = DeviceController.instance.selectedSlaveKey;
    _lastLoadedSlaveKey = currentKey;
    DeviceController.instance.addListener(_handleDeviceChanged);
    _loadAllData(currentKey);
  }

  @override
  void dispose() {
    DeviceController.instance.removeListener(_handleDeviceChanged);
    super.dispose();
  }

  void _handleDeviceChanged() {
    final currentKey = DeviceController.instance.selectedSlaveKey;
    if (_lastLoadedSlaveKey != currentKey) {
      _lastLoadedSlaveKey = currentKey;
      _cachedPointsByPeriod.clear();
      _serverReadings = null;
      _loadAllData(currentKey);
    }
  }

  Future<void> _loadAllData(String slaveKey) async {
    _fetchLatestTelemetry(slaveKey);
    _fetchHistoryForPeriod(slaveKey, _tempHumidityPeriod);
    if (_lightPeriod != _tempHumidityPeriod) {
      _fetchHistoryForPeriod(slaveKey, _lightPeriod);
    }
    if (_waterLevelPeriod != _tempHumidityPeriod &&
        _waterLevelPeriod != _lightPeriod) {
      _fetchHistoryForPeriod(slaveKey, _waterLevelPeriod);
    }
    _fetchReadings(slaveKey);
  }

  Future<void> _fetchLatestTelemetry(String slaveKey) async {
    final result = await _apiService.fetchLatestTelemetry(slaveKey);
    if (!mounted) return;

    result.when(
      success: (telemetry) {
        if (telemetry != null) {
          final dt = telemetry.recordedAt;
          final timeStr =
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
          final dateStr = '${dt.day} ${_monthName(dt.month)} ${dt.year}';

          DeviceController.instance.updateSlaveSensorFromLatestTelemetry(
            slaveKey: telemetry.slaveKey,
            suhu1: telemetry.suhu1,
            suhu2: telemetry.suhu2,
            kelembaban1: telemetry.kelembaban1,
            kelembaban2: telemetry.kelembaban2,
            waterLevel: telemetry.waterLevel,
            cahaya: telemetry.cahayaRawClear,
          );
          TelemetryService.useMqttDataSource();

          setState(() {
            _dbTimeText = timeStr;
            _dbDateText = dateStr;
          });
        } else {
          setState(() {
            _dbTimeText = null;
            _dbDateText = null;
          });
        }
      },
      failure: (message, statusCode) {
        setState(() {
          _dbTimeText = null;
          _dbDateText = null;
        });
      },
    );
  }

  Future<void> _fetchHistoryForPeriod(String slaveKey, String period) async {
    final range = period.toLowerCase();
    final result =
        await _apiService.fetchTelemetryHistory(slaveKey, range: range);
    if (!mounted) return;

    result.when(
      success: (history) {
        final points = history.data
            .map((dto) => dto.toTelemetryPoint(period: period))
            .toList();
        setState(() {
          _cachedPointsByPeriod[period] = points;
        });
      },
      failure: (message, statusCode) {
        setState(() {
          if (!TelemetryService.isMockDataSource) {
            _cachedPointsByPeriod[period] = const [];
          }
        });
      },
    );
  }

  Future<void> _fetchReadings(String slaveKey) async {
    final result = await _apiService.fetchLatestReadings(slaveKey, limit: 20);
    if (!mounted) return;

    result.when(
      success: (readings) {
        final rows = readings.map((r) => r.toSensorReadingRow()).toList();
        setState(() {
          _serverReadings = rows;
        });
      },
      failure: (message, statusCode) {
        setState(() {
          if (!TelemetryService.isMockDataSource) {
            _serverReadings = const [];
          }
        });
      },
    );
  }

  static String _monthName(int month) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des'
    ];
    if (month >= 1 && month <= 12) {
      return months[month - 1];
    }
    return '';
  }

  String _formatSubtitle(String period) {
    switch (period) {
      case '1H':
        return 'Last 1 hour';
      case '24H':
        return 'Last 24 hours';
      case '7D':
        return 'Last 7 days';
      case '6H':
      default:
        return 'Last 6 hours';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        DeviceController.instance,
        DeviceControlController.instance,
      ]),
      builder: (context, _) {
        final slave = DeviceController.instance.selectedSlave;
        final controlState =
            DeviceControlController.instance.getStateForSlave(slave.slaveKey);
        final baseMonitoringData =
            MonitoringService.getDataForSlave(slave.slaveKey);

        final isMockMode = TelemetryService.isMockDataSource;
        final isOnline =
            isMockMode ? baseMonitoringData.isOnline : slave.isOnline;
        final monitoringData = MonitoringDeviceModel(
          slaveKey: baseMonitoringData.slaveKey,
          isOnline: isOnline,
          temperature: baseMonitoringData.temperature,
          humidity: baseMonitoringData.humidity,
          light: baseMonitoringData.light,
          waterLevel: baseMonitoringData.waterLevel,
          latestReadings: _serverReadings ??
              (isMockMode ? baseMonitoringData.latestReadings : const []),
          getTelemetryPoints: (period) {
            final cached = _cachedPointsByPeriod[period];
            if (cached != null) {
              return cached;
            }
            if (isMockMode) {
              return baseMonitoringData.getTelemetryPoints(period);
            }
            return const [];
          },
        );
        final isDesktop = context.isDesktop;

        return Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Header
                _buildHeader(context, slave),

                const Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.lightBorder,
                ),

                // 2. Konten Utama Monitoring
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 28.0 : 16.0,
                    vertical: isDesktop ? 22.0 : 16.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // HIERARKI 1: Current Sensor Values (4 Cards)
                      _buildCurrentSensorCards(isDesktop, monitoringData),

                      const SizedBox(height: 18),

                      // HIERARKI 2: Temperature & Kelembapan + Cahaya Charts
                      if (isDesktop)
                        _buildChartsRowDesktop(monitoringData)
                      else
                        _buildChartsColumnMobile(monitoringData),

                      const SizedBox(height: 18),

                      // HIERARKI 3: Water Level Chart + Chamber Status
                      if (isDesktop)
                        _buildWaterAndStatusRowDesktop(
                            monitoringData, slave, controlState)
                      else
                        _buildWaterAndStatusColumnMobile(
                            monitoringData, slave, controlState),

                      const SizedBox(height: 18),

                      // HIERARKI 4: Latest Sensor Readings (Tabel Full Width)
                      LatestReadingsTableCard(
                        readings: monitoringData.latestReadings,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Header Monitoring yang konsisten dengan halaman Setpoint, Dashboard, dan Kontrol Perangkat
  Widget _buildHeader(BuildContext context, ChamberSlaveData slave) {
    final isDesktop = context.isDesktop;

    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 28.0 : 16.0,
        vertical: 18.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Judul & Subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        const Text(
                          'Monitoring',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppColors.lightTextPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        Container(
                          key: const Key('active_device_badge_monitoring'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Text(
                            slave.displayName,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Realtime environmental telemetry',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.lightTextSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Aksi Kanan: Selector Chamber (Desktop) + Bell Notifikasi + Waktu & Tanggal
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (isDesktop) ...[
                    const DeviceSelector(compact: true),
                    const SizedBox(width: 14),
                    const NotificationBellButton(),
                    const SizedBox(width: 16),
                  ],
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _dbTimeText ??
                            (TelemetryService.isMockDataSource
                                ? '14:32'
                                : (slave.isOnline ? '14:32' : '--:--')),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _dbDateText ??
                            (TelemetryService.isMockDataSource
                                ? '26 Apr 2025'
                                : (slave.isOnline
                                    ? '26 Apr 2025'
                                    : 'Belum ada data')),
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.lightTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (!isDesktop) ...[
            const SizedBox(height: 12),
            const DeviceSelector(compact: true, width: double.infinity),
          ],
        ],
      ),
    );
  }

  /// 4 Current Sensor Cards (Horizontal Row di Desktop, 2x2 di Tablet/Mobile)
  Widget _buildCurrentSensorCards(
      bool isDesktop, MonitoringDeviceModel data) {
    final cardTemp = CurrentSensorCard(
      label: data.temperature.label,
      value: data.temperature.value,
      unit: data.temperature.unit,
      status: data.temperature.status,
      icon: Icons.thermostat_outlined,
      iconColor: AppColors.primary,
    );

    final cardHumidity = CurrentSensorCard(
      label: data.humidity.label,
      value: data.humidity.value,
      unit: data.humidity.unit,
      status: data.humidity.status,
      icon: Icons.water_drop,
      iconColor: const Color(0xFF0284C7),
    );

    final cardLight = CurrentSensorCard(
      label: data.light.label,
      value: data.light.value,
      unit: data.light.unit,
      status: data.light.status,
      icon: Icons.light_mode_outlined,
      iconColor: const Color(0xFFD97706),
    );

    final cardWater = CurrentSensorCard(
      label: data.waterLevel.label,
      value: data.waterLevel.value,
      unit: data.waterLevel.unit,
      status: data.waterLevel.status,
      icon: Icons.water,
      iconColor: const Color(0xFF0284C7),
    );

    if (isDesktop) {
      return Row(
        children: [
          Expanded(child: cardTemp),
          const SizedBox(width: 14),
          Expanded(child: cardHumidity),
          const SizedBox(width: 14),
          Expanded(child: cardLight),
          const SizedBox(width: 14),
          Expanded(child: cardWater),
        ],
      );
    } else {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: cardTemp),
              const SizedBox(width: 12),
              Expanded(child: cardHumidity),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: cardLight),
              const SizedBox(width: 12),
              Expanded(child: cardWater),
            ],
          ),
        ],
      );
    }
  }

  /// Grafik Baris 1 Desktop: Temperature & Kelembapan + Cahaya
  Widget _buildChartsRowDesktop(MonitoringDeviceModel data) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildTempHumidityChartCard(data)),
        const SizedBox(width: 18),
        Expanded(child: _buildLightChartCard(data)),
      ],
    );
  }

  /// Grafik Baris 1 Mobile: Kolom bertumpuk
  Widget _buildChartsColumnMobile(MonitoringDeviceModel data) {
    return Column(
      children: [
        _buildTempHumidityChartCard(data),
        const SizedBox(height: 14),
        _buildLightChartCard(data),
      ],
    );
  }

  /// Grafik Baris 2 Desktop: Water Level + Chamber Status
  Widget _buildWaterAndStatusRowDesktop(
    MonitoringDeviceModel data,
    ChamberSlaveData slave,
    DeviceControlState controlState,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildWaterLevelChartCard(data)),
        const SizedBox(width: 18),
        Expanded(
          child: ChamberStatusCard(
            mode: controlState.operatingMode == DeviceMode.auto
                ? 'AUTO'
                : 'MANUAL',
            mistMaker: controlState.mistMakerOn ? 'ON' : 'OFF',
            blower: controlState.blowerOn ? 'ON' : 'OFF',
            intakeFan: '${controlState.intakeFanSpeed} %',
            exhaustFan: '${controlState.exhaustFanSpeed} %',
            system: TelemetryService.isMockDataSource
                ? (data.isOnline ? 'Online' : 'Offline')
                : slave.statusLabel,
          ),
        ),
      ],
    );
  }

  /// Grafik Baris 2 Mobile: Kolom bertumpuk
  Widget _buildWaterAndStatusColumnMobile(
    MonitoringDeviceModel data,
    ChamberSlaveData slave,
    DeviceControlState controlState,
  ) {
    return Column(
      children: [
        _buildWaterLevelChartCard(data),
        const SizedBox(height: 14),
        ChamberStatusCard(
          mode: controlState.operatingMode == DeviceMode.auto
              ? 'AUTO'
              : 'MANUAL',
          mistMaker: controlState.mistMakerOn ? 'ON' : 'OFF',
          blower: controlState.blowerOn ? 'ON' : 'OFF',
          intakeFan: '${controlState.intakeFanSpeed} %',
          exhaustFan: '${controlState.exhaustFanSpeed} %',
          system: TelemetryService.isMockDataSource
              ? (data.isOnline ? 'Online' : 'Offline')
              : slave.statusLabel,
        ),
      ],
    );
  }

  /// Placeholder saat grafik dalam keadaan offline atau belum ada data
  Widget _buildEmptyChartPlaceholder({bool isOnline = true}) {
    return Container(
      key: Key(isOnline
          ? 'monitoring_chart_empty_placeholder'
          : 'monitoring_chart_offline_placeholder'),
      height: 150,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isOnline ? Icons.bar_chart_outlined : Icons.cloud_off_rounded,
            size: 28,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 6),
          Text(
            isOnline
                ? 'Belum ada data sensor untuk periode ini'
                : 'Perangkat Offline — Grafik Tidak Tersedia',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  /// Card 1: Grafik Temperature & Kelembapan
  Widget _buildTempHumidityChartCard(MonitoringDeviceModel data) {
    final points = data.getTelemetryPoints(_tempHumidityPeriod);
    final timeLabels = points.map((p) => p.timeLabel).toList();
    final tempValues = points.map((p) => p.temperature).toList();
    final humidityValues = points.map((p) => p.humidity).toList();

    return MonitoringChartCard(
      title: 'Temperature & Kelembapan',
      subtitle: data.isOnline
          ? _formatSubtitle(_tempHumidityPeriod)
          : 'Perangkat Offline',
      selectedPeriod: _tempHumidityPeriod,
      onPeriodChanged: (period) {
        setState(() {
          _tempHumidityPeriod = period;
        });
        final slave = DeviceController.instance.selectedSlave;
        _fetchHistoryForPeriod(slave.slaveKey, period);
      },
      legends: [
        _buildLegendItem(
          color: AppColors.primary,
          label: 'Temperature (°C)',
        ),
        const SizedBox(width: 16),
        _buildLegendItem(
          color: const Color(0xFF0284C7),
          label: 'Kelembapan (%RH)',
        ),
      ],
      chart: points.isEmpty
          ? _buildEmptyChartPlaceholder(isOnline: data.isOnline)
          : TelemetryLineChart(
              key: const Key('chart_temp_humidity'),
              timeLabels: timeLabels,
              values1: tempValues,
              color1: AppColors.primary,
              min1: 25.0,
              max1: 30.0,
              values2: humidityValues,
              color2: const Color(0xFF0284C7),
              min2: 75.0,
              max2: 95.0,
              height: 150,
            ),
    );
  }

  /// Card 2: Grafik Cahaya
  Widget _buildLightChartCard(MonitoringDeviceModel data) {
    final points = data.getTelemetryPoints(_lightPeriod);
    final timeLabels = points.map((p) => p.timeLabel).toList();
    final lightValues = points.map((p) => p.light).toList();

    return MonitoringChartCard(
      title: 'Cahaya',
      subtitle: data.isOnline
          ? _formatSubtitle(_lightPeriod)
          : (points.isEmpty
              ? 'Perangkat Offline'
              : '${_formatSubtitle(_lightPeriod)} (Terakhir)'),
      selectedPeriod: _lightPeriod,
      onPeriodChanged: (period) {
        setState(() {
          _lightPeriod = period;
        });
        final slave = DeviceController.instance.selectedSlave;
        _fetchHistoryForPeriod(slave.slaveKey, period);
      },
      legends: [
        _buildLegendItem(
          color: const Color(0xFFD97706),
          label: 'Light (lux)',
        ),
        const SizedBox(width: 16),
        _buildLegendItem(
          color: const Color(0xFF94A3B8),
          label: 'Setpoint (7000 lux)',
          isDashed: true,
        ),
      ],
      chart: points.isEmpty
          ? _buildEmptyChartPlaceholder(isOnline: data.isOnline)
          : TelemetryLineChart(
              key: const Key('chart_light'),
              timeLabels: timeLabels,
              values1: lightValues,
              color1: const Color(0xFFD97706),
              min1: 5000.0,
              max1: 9000.0,
              dashedYValue: 7000.0,
              dashedColor: const Color(0xFF94A3B8),
              height: 150,
            ),
    );
  }

  /// Card 3: Grafik Water Level
  Widget _buildWaterLevelChartCard(MonitoringDeviceModel data) {
    final points = data.getTelemetryPoints(_waterLevelPeriod);
    final timeLabels = points.map((p) => p.timeLabel).toList();
    final waterValues = points.map((p) => p.waterLevel).toList();

    return MonitoringChartCard(
      title: 'Water Level',
      subtitle: data.isOnline
          ? _formatSubtitle(_waterLevelPeriod)
          : (points.isEmpty
              ? 'Perangkat Offline'
              : '${_formatSubtitle(_waterLevelPeriod)} (Terakhir)'),
      selectedPeriod: _waterLevelPeriod,
      onPeriodChanged: (period) {
        setState(() {
          _waterLevelPeriod = period;
        });
        final slave = DeviceController.instance.selectedSlave;
        _fetchHistoryForPeriod(slave.slaveKey, period);
      },
      legends: [
        _buildLegendItem(
          color: const Color(0xFF0284C7),
          label: 'Water Level (%)',
        ),
        const SizedBox(width: 16),
        _buildLegendItem(
          color: const Color(0xFF94A3B8),
          label: 'Target (80 %)',
          isDashed: true,
        ),
      ],
      chart: points.isEmpty
          ? _buildEmptyChartPlaceholder(isOnline: data.isOnline)
          : TelemetryLineChart(
              key: const Key('chart_water_level'),
              timeLabels: timeLabels,
              values1: waterValues,
              color1: const Color(0xFF0284C7),
              min1: 60.0,
              max1: 100.0,
              dashedYValue: 80.0,
              dashedColor: const Color(0xFF94A3B8),
              height: 150,
            ),
    );
  }

  Widget _buildLegendItem({
    required Color color,
    required String label,
    bool isDashed = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isDashed) ...[
          Container(
            width: 14,
            height: 2,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ] else ...[
          Icon(
            Icons.circle,
            size: 7,
            color: color,
          ),
        ],
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.lightTextSecondary,
          ),
        ),
      ],
    );
  }
}
