import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/network/rest_screen_poller.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../models/monitoring_data.dart';
import '../services/monitoring_api_service.dart';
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
import '../../sensor/services/telemetry_service.dart';

/// Screen utama modul Monitoring (Firmware v2 Hardware Alignment):
/// - Sensors: Temperature (AHT20), Humidity (AHT20), Light (BH1750), Soil Moisture (V1.2)
/// - Charts: Temperature & Humidity + Light Intensity (monitoring-only, dynamic Y bounds)
/// - Status: Chamber & Controller Status (AUTO/MANUAL, State, Safety Override, LED Heater, Mist Maker, Fan Group)
/// - Table: Latest Sensor Readings (v2 columns without legacy Water Level)
class MonitoringScreen extends StatefulWidget {
  final MonitoringApiService? apiService;

  const MonitoringScreen({super.key, this.apiService});

  @override
  State<MonitoringScreen> createState() => _MonitoringScreenState();
}

class _MonitoringScreenState extends State<MonitoringScreen> {
  late final MonitoringApiService _apiService;
  RestScreenPoller? _poller;
  int _pollCycleCount = 0;
  String _tempHumidityPeriod = '6H';
  String _lightPeriod = '6H';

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

    _poller = RestScreenPoller(
      interval: const Duration(seconds: 5),
      isEnabled: () =>
          mounted &&
          (widget.apiService != null ||
              !TelemetryService.isMockDataSource ||
              DeviceControlController.instance.apiService != null),
      onPoll: _pollPeriodic,
    )..start();
  }

  @override
  void dispose() {
    _poller?.dispose();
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
    unawaited(_fetchLatestTelemetry(slaveKey));
    if (DeviceControlController.instance.apiService != null) {
      unawaited(
        DeviceControlController.instance.fetchActuators(slaveKey, silent: true),
      );
    }
    unawaited(_fetchHistoryForPeriod(slaveKey, _tempHumidityPeriod));
    if (_lightPeriod != _tempHumidityPeriod) {
      unawaited(_fetchHistoryForPeriod(slaveKey, _lightPeriod));
    }
    unawaited(_fetchReadings(slaveKey));
  }

  Future<void> _pollPeriodic() async {
    if (!mounted) return;
    final slaveKey = DeviceController.instance.selectedSlaveKey;
    _pollCycleCount++;

    await _fetchLatestTelemetry(slaveKey);
    if (!mounted) return;

    if (DeviceControlController.instance.apiService != null) {
      await DeviceControlController.instance
          .fetchActuators(slaveKey, silent: true);
      if (!mounted) return;
    }

    await _fetchReadings(slaveKey);
    if (!mounted) return;

    // Refresh downsampled history setiap 3 siklus (15 detik) agar query GROUP BY MySQL tetap ringan
    if (_pollCycleCount % 3 == 0) {
      await _fetchHistoryForPeriod(slaveKey, _tempHumidityPeriod);
      if (!mounted) return;
      if (_lightPeriod != _tempHumidityPeriod) {
        await _fetchHistoryForPeriod(slaveKey, _lightPeriod);
      }
    }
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
            suhu1: telemetry.suhu1 ?? telemetry.suhuAvg,
            suhu2: telemetry.suhu2,
            kelembaban1: telemetry.kelembaban1 ?? telemetry.kelembabanAvg,
            kelembaban2: telemetry.kelembaban2,
            waterLevel: telemetry.waterLevel,
            cahaya: telemetry.cahayaRawClear,
            lightLux: telemetry.lightLux,
            soilMoistureRaw: telemetry.soilMoistureRaw,
            soilMoisturePercent: telemetry.soilMoisturePercent,
            aht20Valid: telemetry.aht20Valid,
            bh1750Valid: telemetry.bh1750Valid,
            soilValid: telemetry.soilValid,
            schemaVersion: telemetry.schemaVersion,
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
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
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
          soilMoisture: baseMonitoringData.soilMoisture,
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
                _buildHeader(context, slave),
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.lightBorder,
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 28.0 : 16.0,
                    vertical: isDesktop ? 22.0 : 16.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // HIERARKI 1: 4 Sensor Aktual Firmware v2
                      _buildCurrentSensorCards(isDesktop, monitoringData),

                      const SizedBox(height: 18),

                      // HIERARKI 2: Temperature & Kelembapan + Cahaya Charts
                      if (isDesktop)
                        _buildChartsRowDesktop(monitoringData)
                      else
                        _buildChartsColumnMobile(monitoringData),

                      const SizedBox(height: 18),

                      // HIERARKI 3: Chamber & Controller Status (Firmware v2)
                      _buildChamberStatusSection(
                        monitoringData,
                        slave,
                        controlState,
                      ),

                      const SizedBox(height: 18),

                      // HIERARKI 4: Latest Sensor Readings (Tabel v2 Full Width)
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

  String _resolveTimeText(ChamberSlaveData slave) {
    if (!TelemetryService.isMockDataSource && slave.lastSeenAt != null) {
      final dt = slave.lastSeenAt!.toLocal();
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    return _dbTimeText ??
        (TelemetryService.isMockDataSource ? '14:32' : '--:--');
  }

  String _resolveDateText(ChamberSlaveData slave) {
    if (!TelemetryService.isMockDataSource && slave.lastSeenAt != null) {
      final dt = slave.lastSeenAt!.toLocal();
      return '${dt.day} ${_monthName(dt.month)} ${dt.year}';
    }
    return _dbDateText ??
        (TelemetryService.isMockDataSource ? '26 Apr 2025' : 'Belum ada data');
  }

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
                        _resolveTimeText(slave),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _resolveDateText(slave),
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

  /// 4 Current Sensor Cards (Firmware v2: Temp, Humidity, Light, Soil Moisture)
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

    final cardSoil = CurrentSensorCard(
      label: data.soilMoisture.label,
      value: data.soilMoisture.value,
      unit: data.soilMoisture.unit,
      status: data.soilMoisture.status,
      icon: Icons.grass_outlined,
      iconColor: const Color(0xFF15803D),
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
          Expanded(child: cardSoil),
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
              Expanded(child: cardSoil),
            ],
          ),
        ],
      );
    }
  }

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

  Widget _buildChartsColumnMobile(MonitoringDeviceModel data) {
    return Column(
      children: [
        _buildTempHumidityChartCard(data),
        const SizedBox(height: 14),
        _buildLightChartCard(data),
      ],
    );
  }

  Widget _buildChamberStatusSection(
    MonitoringDeviceModel data,
    ChamberSlaveData slave,
    DeviceControlState controlState,
  ) {
    final reportedMode = slave.controller?.mode ??
        (controlState.operatingMode == DeviceMode.auto ? 'AUTO' : 'MANUAL');
    final reportedState = slave.controller?.state ??
        controlState.controllerState ??
        (data.isOnline ? 'NORMAL' : 'OFFLINE');
    final safetyOverride =
        (slave.controller?.safetyOverride ?? false) || controlState.safetyOverride;
    final physicalEnabled = slave.controller?.physicalOutputsEnabled ??
        controlState.physicalOutputsEnabled ??
        true;
    final allowMockFallback = TelemetryService.isMockDataSource &&
        DeviceControlController.instance.apiService == null &&
        controlState.lastFeedbackReported == null &&
        controlState.physicalOutputsEnabled == null;
    final bool? actualLed = !physicalEnabled
        ? false
        : (controlState.ledHeaterFeedback ??
            (allowMockFallback ? controlState.ledHeaterOn : null));
    final bool? actualMist = !physicalEnabled
        ? false
        : (controlState.mistMakerFeedback ??
            (allowMockFallback ? controlState.mistMakerOn : null));
    final int? actualFan = !physicalEnabled
        ? 0
        : (controlState.fanSpeedFeedback ??
            (allowMockFallback ? controlState.fanSpeed : null));

    return ChamberStatusCard(
      mode: reportedMode.toUpperCase(),
      ledHeater: actualLed == null ? 'N/A' : (actualLed ? 'ON' : 'OFF'),
      mistMaker: actualMist == null ? 'N/A' : (actualMist ? 'ON' : 'OFF'),
      fanSpeed: actualFan == null ? 'N/A' : '$actualFan %',
      controllerState: reportedState.toUpperCase(),
      safetyOverride: safetyOverride,
      physicalOutputsEnabled: physicalEnabled,
      mistCooldownRemainingSec: slave.controller?.mistCooldownRemainingSec ??
          controlState.mistCooldownRemainingSec,
      system: TelemetryService.isMockDataSource
          ? (data.isOnline ? 'Online' : 'Offline')
          : slave.statusLabel,
      lastTelemetry: '${_resolveTimeText(slave)} • ${_resolveDateText(slave)}',
    );
  }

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

  /// Menghitung batas sumbu Y yang adaptif dari titik non-null agar data aktual (termasuk `0.0`)
  /// terplot akurat tanpa terpengaruh oleh bucket `null` (sensor invalid/unavailable).
  (double, double) _computeBounds(
    List<double?> values, {
    required double defaultMin,
    required double defaultMax,
    required double padding,
    double? hardMin,
    double? hardMax,
  }) {
    final valid = values.whereType<double>().toList();
    if (valid.isEmpty) return (defaultMin, defaultMax);
    double minVal = valid.reduce(math.min);
    double maxVal = valid.reduce(math.max);
    double lo = minVal - padding;
    double hi = maxVal + padding;
    if (hardMin != null && lo < hardMin) lo = hardMin;
    if (hardMax != null && hi > hardMax) hi = hardMax;
    if ((hi - lo).abs() < 0.5) {
      hi = lo + math.max(padding * 2, 1.0);
    }
    return (lo, hi);
  }

  Widget _buildTempHumidityChartCard(MonitoringDeviceModel data) {
    final points = data.getTelemetryPoints(_tempHumidityPeriod);
    final timeLabels = points.map((p) => p.timeLabel).toList();
    final tempValues = points.map((p) => p.temperature).toList();
    final humidityValues = points.map((p) => p.humidity).toList();
    final hasAnyTempOrHum =
        tempValues.any((v) => v != null) || humidityValues.any((v) => v != null);

    final (minTemp, maxTemp) = _computeBounds(
      tempValues,
      defaultMin: 20.0,
      defaultMax: 35.0,
      padding: 2.0,
      hardMin: 0.0,
      hardMax: 50.0,
    );
    final (minHum, maxHum) = _computeBounds(
      humidityValues,
      defaultMin: 60.0,
      defaultMax: 100.0,
      padding: 5.0,
      hardMin: 0.0,
      hardMax: 100.0,
    );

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
      chart: (points.isEmpty || !hasAnyTempOrHum)
          ? _buildEmptyChartPlaceholder(isOnline: data.isOnline)
          : TelemetryLineChart(
              key: const Key('chart_temp_humidity'),
              timeLabels: timeLabels,
              values1: tempValues,
              color1: AppColors.primary,
              min1: minTemp,
              max1: maxTemp,
              values2: humidityValues,
              color2: const Color(0xFF0284C7),
              min2: minHum,
              max2: maxHum,
              height: 150,
            ),
    );
  }

  /// Card 2: Grafik Cahaya (BH1750 monitoring-only, tanpa legacy Setpoint 7000 lux)
  Widget _buildLightChartCard(MonitoringDeviceModel data) {
    final points = data.getTelemetryPoints(_lightPeriod);
    final timeLabels = points.map((p) => p.timeLabel).toList();
    final lightValues = points.map((p) => p.light).toList();
    final hasAnyLight = lightValues.any((v) => v != null);

    final (minLux, maxLux) = _computeBounds(
      lightValues,
      defaultMin: 0.0,
      defaultMax: 100.0,
      padding: 10.0,
      hardMin: 0.0,
    );

    return MonitoringChartCard(
      title: 'Cahaya (BH1750)',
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
      ],
      chart: (points.isEmpty || !hasAnyLight)
          ? _buildEmptyChartPlaceholder(isOnline: data.isOnline)
          : TelemetryLineChart(
              key: const Key('chart_light'),
              timeLabels: timeLabels,
              values1: lightValues,
              color1: const Color(0xFFD97706),
              min1: minLux,
              max1: maxLux,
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
