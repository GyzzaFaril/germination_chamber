import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/network/rest_screen_poller.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_typography.dart';
import '../models/dashboard_data_model.dart';
import '../services/dashboard_service.dart';
import '../widgets/device_status_card.dart';
import '../widgets/system_banner_card.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/device_controller.dart';
import '../../devices/widgets/device_selector.dart';
import '../../monitoring/services/monitoring_api_service.dart';
import '../../monitoring/widgets/current_sensor_card.dart';
import '../../notifications/widgets/notification_bell_button.dart';
import '../../sensor/services/telemetry_service.dart';

/// Screen utama Dashboard Germination Chamber (Firmware v2 Hardware Alignment).
/// Menampilkan 4 sensor aktual (AHT20 Temp/RH, BH1750 Lux, Soil Moisture V1.2),
/// 3 aktuator aktual (LED Heater, Mist Maker, Shared Fan Group), dan status controller.
class DashboardScreen extends StatefulWidget {
  final DashboardDataModel? customData;
  final MonitoringApiService? apiService;

  const DashboardScreen({
    super.key,
    this.customData,
    this.apiService,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final MonitoringApiService _apiService;
  RestScreenPoller? _poller;
  String? _lastLoadedSlaveKey;
  String? _dbTimeText;
  String? _dbDateText;

  @override
  void initState() {
    super.initState();
    _apiService = widget.apiService ?? MonitoringApiService();
    final currentKey = DeviceController.instance.selectedSlaveKey;
    _lastLoadedSlaveKey = currentKey;
    DeviceController.instance.addListener(_handleDeviceChanged);
    unawaited(_pollDashboardState(currentKey));

    _poller = RestScreenPoller(
      interval: const Duration(seconds: 5),
      isEnabled: () =>
          mounted &&
          (widget.apiService != null ||
              !TelemetryService.isMockDataSource ||
              DeviceControlController.instance.apiService != null),
      onPoll: () =>
          _pollDashboardState(DeviceController.instance.selectedSlaveKey),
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
      unawaited(_pollDashboardState(currentKey));
    }
  }

  Future<void> _pollDashboardState(String slaveKey) async {
    await _fetchLatestTelemetry(slaveKey);
    if (!mounted) return;
    if (DeviceControlController.instance.apiService != null) {
      await DeviceControlController.instance
          .fetchActuators(slaveKey, silent: true);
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
        final baseData = widget.customData ??
            DashboardService.getDataForSlave(slave.slaveKey, controlState);

        final effectiveTime = (slave.lastSeenAt != null && !TelemetryService.isMockDataSource)
            ? baseData.timeText
            : (_dbTimeText ?? baseData.timeText);
        final effectiveDate = (slave.lastSeenAt != null && !TelemetryService.isMockDataSource)
            ? baseData.dateText
            : (_dbDateText ?? baseData.dateText);

        final data = widget.customData ??
            DashboardDataModel(
              timeText: effectiveTime,
              dateText: effectiveDate,
              systemState: baseData.systemState,
              systemMode: baseData.systemMode,
              subheaderText: baseData.subheaderText,
              sensor1: baseData.sensor1,
              sensor2: baseData.sensor2,
              roomAverage: baseData.roomAverage,
              lightLux: baseData.lightLux,
              lightStatus: baseData.lightStatus,
              actuators: baseData.actuators,
              waterLevelPercent: baseData.waterLevelPercent,
              waterLevelStatus: baseData.waterLevelStatus,
              waterLevelSubtitle: baseData.waterLevelSubtitle,
              lightConditionSubtitle: baseData.lightConditionSubtitle,
              temperatureDisplay: baseData.temperatureDisplay,
              temperatureStatus: baseData.temperatureStatus,
              humidityDisplay: baseData.humidityDisplay,
              humidityStatus: baseData.humidityStatus,
              lightLuxDisplay: baseData.lightLuxDisplay,
              soilMoistureRawDisplay: baseData.soilMoistureRawDisplay,
              soilMoisturePercentDisplay: baseData.soilMoisturePercentDisplay,
              soilMoistureStatus: baseData.soilMoistureStatus,
              aht20Valid: baseData.aht20Valid,
              bh1750Valid: baseData.bh1750Valid,
              soilValid: baseData.soilValid,
              controllerState: baseData.controllerState,
              safetyOverride: baseData.safetyOverride,
              physicalOutputsEnabled: baseData.physicalOutputsEnabled,
              requestedActuatorSummary: baseData.requestedActuatorSummary,
              mistCooldownRemainingSec: baseData.mistCooldownRemainingSec,
            );

        final isDesktop = context.isDesktop;

        return Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, slave, data),
                const Divider(height: 1, thickness: 1, color: AppColors.lightBorder),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 28.0 : 16.0,
                    vertical: isDesktop ? 22.0 : 16.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSubHeader(context, data, slave),
                      const SizedBox(height: 22),

                      // Baris 4 Sensor Aktual Firmware v2
                      _buildSensorCardsRow(context, data),
                      const SizedBox(height: 20),

                      // Bagian Tengah: 3 Aktuator Aktual + Controller Status
                      _buildMiddleSection(context, data, slave),
                      const SizedBox(height: 20),

                      // Banner Status Sistem / Safety Override
                      _buildSystemBanner(data),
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

  Widget _buildHeader(
    BuildContext context,
    ChamberSlaveData slave,
    DashboardDataModel data,
  ) {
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
                          'Dashboard',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppColors.lightTextPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        Container(
                          key: const Key('active_device_badge_dashboard'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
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
                      'Overview kondisi chamber dan perangkat secara realtime',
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
                        data.timeText,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        data.dateText,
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

  Widget _buildSubHeader(
    BuildContext context,
    DashboardDataModel data,
    ChamberSlaveData slave,
  ) {
    final isDesktop = context.isDesktop;
    final connStatus = slave.connectionStatus.toLowerCase();
    final isOnline = slave.isOnline;

    Color badgeBg;
    Color badgeLabelColor;
    String badgeStateText;

    final isMockMode =
        TelemetryService.isMockDataSource || widget.customData != null;
    if (isMockMode) {
      if (data.safetyOverride) {
        badgeBg = const Color(0xFFDC2626);
        badgeLabelColor = const Color(0xFFFECACA);
      } else if (data.systemState == 'OFFLINE') {
        badgeBg = const Color(0xFF64748B);
        badgeLabelColor = const Color(0xFFCBD5E1);
      } else {
        badgeBg = AppColors.systemStatusGreen;
        badgeLabelColor = const Color(0xFF86EFAC);
      }
      badgeStateText = '${data.systemState} • ${data.systemMode}';
    } else if (connStatus == 'online') {
      if (data.safetyOverride) {
        badgeBg = const Color(0xFFDC2626);
        badgeLabelColor = const Color(0xFFFECACA);
      } else {
        badgeBg = AppColors.systemStatusGreen;
        badgeLabelColor = const Color(0xFF86EFAC);
      }
      badgeStateText = '${data.systemState} • ${data.systemMode}';
    } else if (connStatus == 'unknown') {
      badgeBg = const Color(0xFFD97706);
      badgeLabelColor = const Color(0xFFFDE68A);
      badgeStateText = 'UNKNOWN • DISCONNECTED';
    } else if (connStatus == 'inactive') {
      badgeBg = const Color(0xFF475569);
      badgeLabelColor = const Color(0xFFCBD5E1);
      badgeStateText = 'INACTIVE • DISABLED';
    } else {
      badgeBg = const Color(0xFF64748B);
      badgeLabelColor = const Color(0xFFCBD5E1);
      badgeStateText = 'OFFLINE • DISCONNECTED';
    }

    final subheader = (!isMockMode && !slave.hasSensorData && !isOnline)
        ? 'Belum ada data sensor. Perangkat sedang offline atau belum pernah terhubung.'
        : data.subheaderText;

    final textWidget = Text(
      subheader,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: AppColors.lightTextPrimary,
        height: 1.4,
      ),
    );

    final badgeWidget = Container(
      key: const Key('dashboard_system_status_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: AppRadius.borderSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'SYSTEM STATUS',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: badgeLabelColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            badgeStateText,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );

    if (!isDesktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          badgeWidget,
          const SizedBox(height: 12),
          textWidget,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: textWidget),
        const SizedBox(width: 20),
        badgeWidget,
      ],
    );
  }

  /// 4 Card Sensor Aktual Firmware v2:
  /// Temperature (AHT20), Humidity (AHT20), Light (BH1750), Soil Moisture (V1.2)
  Widget _buildSensorCardsRow(BuildContext context, DashboardDataModel data) {
    final screenWidth = MediaQuery.of(context).size.width;

    final cardTemp = CurrentSensorCard(
      label: 'Temperature',
      value: data.temperatureDisplay,
      unit: '°C',
      status: data.temperatureStatus,
      icon: Icons.thermostat_outlined,
      iconColor: AppColors.primary,
    );

    final cardHumidity = CurrentSensorCard(
      label: 'Kelembapan',
      value: data.humidityDisplay,
      unit: '%RH',
      status: data.humidityStatus,
      icon: Icons.water_drop,
      iconColor: const Color(0xFF0284C7),
    );

    final cardLight = CurrentSensorCard(
      label: 'Cahaya',
      value: data.lightLuxDisplay,
      unit: 'lux',
      status: data.lightStatus,
      icon: Icons.light_mode_outlined,
      iconColor: const Color(0xFFD97706),
    );

    final cardSoil = CurrentSensorCard(
      label: 'Soil Moisture',
      value: data.soilMoistureRawDisplay,
      unit: 'ADC',
      status: data.soilMoistureStatus,
      icon: Icons.grass_outlined,
      iconColor: const Color(0xFF15803D),
    );

    if (screenWidth >= 1150) {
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
    }

    if (screenWidth >= 700) {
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

    return Column(
      children: [
        cardTemp,
        const SizedBox(height: 10),
        cardHumidity,
        const SizedBox(height: 10),
        cardLight,
        const SizedBox(height: 10),
        cardSoil,
      ],
    );
  }

  /// Bagian Tengah: Status Perangkat (3 Aktuator v2) & Controller Status Card
  Widget _buildMiddleSection(
    BuildContext context,
    DashboardDataModel data,
    ChamberSlaveData slave,
  ) {
    final isDesktop = MediaQuery.of(context).size.width >= 1050;
    final controllerCard = _buildControllerStatusCard(data, slave);

    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: DeviceStatusCard(actuators: data.actuators),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 2,
            child: controllerCard,
          ),
        ],
      );
    }

    return Column(
      children: [
        DeviceStatusCard(actuators: data.actuators),
        const SizedBox(height: 14),
        controllerCard,
      ],
    );
  }

  Widget _buildControllerStatusCard(
    DashboardDataModel data,
    ChamberSlaveData slave,
  ) {
    final isMock = TelemetryService.isMockDataSource || widget.customData != null;
    final connLabel = isMock
        ? (data.systemState == 'OFFLINE' ? 'Offline' : 'Online')
        : slave.statusLabel;

    return Container(
      key: const Key('dashboard_controller_status_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.borderMd,
        border: Border.all(
          color: data.safetyOverride
              ? const Color(0xFFFCA5A5)
              : AppColors.lightBorder,
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.memory_outlined,
                size: 20,
                color: AppColors.lightTextPrimary,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Controller Status',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.lightTextPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildControllerRow(
            label: 'Mode',
            value: data.systemMode,
            valueKey: const Key('dashboard_controller_mode'),
            isHighlight: data.systemMode == 'AUTO',
          ),
          const SizedBox(height: 10),
          _buildControllerRow(
            label: 'State',
            value: data.controllerState,
            valueKey: const Key('dashboard_controller_state'),
            isWarning: data.controllerState == 'COOLING' ||
                data.controllerState == 'DEHUMIDIFYING' ||
                data.controllerState == 'HEATING' ||
                data.controllerState == 'COOLDOWN',
            isError: data.safetyOverride || data.controllerState == 'FAILSAFE',
          ),
          if (!data.physicalOutputsEnabled) ...[
            const SizedBox(height: 10),
            _buildControllerRow(
              label: 'Outputs',
              value: 'DRY-RUN (Disabled)',
              valueKey: const Key('dashboard_dry_run_indicator'),
              isWarning: true,
            ),
          ],
          if ((data.mistCooldownRemainingSec ?? 0) > 0) ...[
            const SizedBox(height: 10),
            _buildControllerRow(
              label: 'Mist Cooldown',
              value: '${data.mistCooldownRemainingSec}s',
              valueKey: const Key('dashboard_mist_cooldown_remaining'),
              isWarning: true,
            ),
          ],
          const SizedBox(height: 10),
          _buildControllerRow(
            label: 'Safety Override',
            value: data.safetyOverride ? 'ACTIVE' : 'Normal',
            valueKey: const Key('dashboard_safety_override'),
            isError: data.safetyOverride,
          ),
          const SizedBox(height: 10),
          _buildControllerRow(
            label: 'Connection',
            value: connLabel,
            valueKey: const Key('dashboard_connection_status'),
            isHighlight: connLabel.toLowerCase() == 'online',
          ),
          const SizedBox(height: 10),
          _buildControllerRow(
            label: 'Last Telemetry',
            value: '${data.timeText} • ${data.dateText}',
            valueKey: const Key('dashboard_last_telemetry'),
          ),
        ],
      ),
    );
  }

  Widget _buildControllerRow({
    required String label,
    required String value,
    Key? valueKey,
    bool isHighlight = false,
    bool isWarning = false,
    bool isError = false,
  }) {
    final Color valColor = isError
        ? const Color(0xFFDC2626)
        : (isWarning
            ? const Color(0xFFD97706)
            : (isHighlight ? AppColors.primary : AppColors.lightTextPrimary));

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppColors.lightTextSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            key: valueKey,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSystemBanner(DashboardDataModel data) {
    if (data.systemState == 'OFFLINE') {
      return const SystemBannerCard(
        title: 'Chamber Tidak Terhubung',
        mode: 'Status: OFFLINE',
        description: 'Perangkat berada di luar jaringan. Periksa sambungan controller.',
      );
    }
    if (!data.physicalOutputsEnabled) {
      final reqDetail = data.requestedActuatorSummary != null
          ? ' (${data.requestedActuatorSummary})'
          : '';
      return SystemBannerCard(
        key: const Key('dashboard_dry_run_banner'),
        title: 'DRY-RUN — PHYSICAL OUTPUTS DISABLED',
        mode: 'State: ${data.controllerState}',
        description:
            'Output fisik ESP32 dinonaktifkan (Relay OFF, Fan 0%). Target memori controller tetap dievaluasi$reqDetail.',
      );
    }
    if (data.safetyOverride) {
      return SystemBannerCard(
        title: 'Safety Override Aktif',
        mode: 'State: ${data.controllerState}',
        description:
            'Proteksi lokal ESP32 sedang mengambil alih kontrol aktuator untuk menjaga keamanan chamber.',
      );
    }
    return SystemBannerCard(
      title: 'Sistem Berjalan Normal',
      mode: 'Mode: ${data.systemMode}',
      description: 'Semua parameter utama berada dalam rentang yang dikonfigurasi.',
    );
  }
}
