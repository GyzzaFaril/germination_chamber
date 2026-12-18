import 'package:flutter/material.dart';
import '../../../core/network/rest_screen_poller.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../devices/services/device_controller.dart';
import '../../devices/widgets/device_selector.dart';
import '../../sensor/services/telemetry_service.dart';
import '../models/device_mode.dart';
import '../services/device_control_controller.dart';
import '../widgets/device_control_card.dart';
import '../widgets/device_notice_card.dart';
import '../widgets/operating_mode_selector.dart';

/// Screen Kontrol Perangkat terintegrasi dengan backend NestJS dan DeviceControlController.
/// Mengelola aktuator blower, mist maker, intake fan, exhaust fan, lampu, dan monitoring water level
/// dengan cakupan chamber (slaveKey) independen.
class DeviceControlScreen extends StatefulWidget {
  const DeviceControlScreen({super.key});

  @override
  State<DeviceControlScreen> createState() => _DeviceControlScreenState();
}

class _DeviceControlScreenState extends State<DeviceControlScreen> {
  RestScreenPoller? _poller;

  @override
  void initState() {
    super.initState();
    DeviceController.instance.addListener(_handleDeviceChanged);
    DeviceControlController.instance.addListener(_handleStateChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadActuators();
    });

    _poller = RestScreenPoller(
      interval: const Duration(seconds: 5),
      isEnabled: () =>
          mounted && DeviceControlController.instance.apiService != null,
      onPoll: () async {
        final slaveKey = DeviceController.instance.selectedSlaveKey;
        await DeviceControlController.instance
            .fetchActuators(slaveKey, silent: true);
      },
    )..start();
  }

  @override
  void dispose() {
    _poller?.dispose();
    DeviceController.instance.removeListener(_handleDeviceChanged);
    DeviceControlController.instance.removeListener(_handleStateChanged);
    super.dispose();
  }

  void _handleDeviceChanged() {
    if (!mounted) return;
    _loadActuators();
    setState(() {});
  }

  void _handleStateChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _loadActuators() {
    final slaveKey = DeviceController.instance.selectedSlaveKey;
    DeviceControlController.instance.fetchActuators(slaveKey);
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    final slaveKey = DeviceController.instance.selectedSlaveKey;
    final slave = DeviceController.instance.selectedSlave;
    final controlState =
        DeviceControlController.instance.getStateForSlave(slaveKey);
    final effectivePhysicalOutputsEnabled =
        controlState.physicalOutputsEnabled ??
            slave.controller?.physicalOutputsEnabled;
    final allowMockCommandFallback = TelemetryService.isMockDataSource &&
        DeviceControlController.instance.apiService == null &&
        controlState.lastFeedbackReported == null &&
        effectivePhysicalOutputsEnabled == null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header Bagian Atas
            _buildHeader(context, slave.displayName, controlState.isAllAuto,
                controlState.isAllManual),

            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.lightBorder,
            ),

            // 2. Konten Utama Kontrol Perangkat
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 28.0 : 16.0,
                vertical: isDesktop ? 22.0 : 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Loading Bar tipis
                  if (controlState.isLoading)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: Color(0xFFE2E8F0),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),

                  if (effectivePhysicalOutputsEnabled == false)
                    Container(
                      key: const Key('control_dry_run_banner'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            color: Color(0xFFD97706),
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'DRY-RUN — PHYSICAL OUTPUTS DISABLED: Perintah manual hanya memperbarui target memori ESP32; relay & fan fisik tetap OFF/0%.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFFB45309),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Error Banner
                  if (controlState.errorMessage != null)
                    Container(
                      key: const Key('actuator_error_banner'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Color(0xFFDC2626), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              controlState.errorMessage!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFFB91C1C),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Delivery Success Banner
                  if (controlState.isDelivered == true &&
                      controlState.deliveryStatus != null)
                    Container(
                      key: const Key('actuator_delivery_banner'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline_rounded,
                              color: Color(0xFF16A34A), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${controlState.deliveryStatus!} • Telemetry firmware: ${controlState.lastFeedbackReported != null ? "Tercatat (${controlState.lastFeedbackReported!.toLocal().toIso8601String().substring(11, 19)})" : "Menunggu laporan"} • GPIO fisik: ${effectivePhysicalOutputsEnabled == true ? "AKTIF" : (effectivePhysicalOutputsEnabled == false ? "NONAKTIF (Dry-Run)" : "Menunggu status ESP32")}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF15803D),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Warning Banner (Broker MQTT Timeout / Unreachable)
                  if (controlState.isDelivered == false &&
                      controlState.deliveryStatus != null)
                    Container(
                      key: const Key('actuator_warning_banner'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              color: Color(0xFFD97706), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              controlState.deliveryStatus!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF92400E),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Panel Status Integrasi Jalur Kontrol Aktuator (4 Poin Transparan)
                  Container(
                    key: const Key('actuator_integration_status_panel'),
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                size: 15, color: Color(0xFF64748B)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Status Jalur Kontrol Aktuator (${slave.displayName})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF334155),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _buildStatusChip(
                              label: 'Perintah Target',
                              value: controlState.isLoading
                                  ? 'Menyimpan...'
                                  : 'Tersimpan (MySQL)',
                              isSuccess: !controlState.isLoading,
                            ),
                            _buildStatusChip(
                              label: 'Broker MQTT',
                              value: controlState.isDelivered == false
                                  ? 'Belum Terkirim'
                                  : (controlState.isDelivered == true
                                      ? 'Terpublikasi'
                                      : 'Siap Kirim'),
                              isSuccess: controlState.isDelivered != false,
                            ),
                            _buildStatusChip(
                              label: 'Telemetry ESP32',
                              value: controlState.lastFeedbackReported != null
                                  ? 'Diterima'
                                  : 'Menunggu',
                              isSuccess:
                                  controlState.lastFeedbackReported != null,
                            ),
                            _buildStatusChip(
                              label: 'Mode ESP32',
                              value: controlState.modeSyncStatus == 'IN_SYNC'
                                  ? 'Terkonfirmasi (IN_SYNC)'
                                  : (controlState.modeSyncStatus == 'PENDING'
                                      ? 'Menunggu ACK...'
                                      : (controlState.modeSyncStatus == 'REJECTED'
                                          ? 'Ditolak'
                                          : (controlState.modeSyncStatus == 'TIMEOUT'
                                              ? 'Timeout'
                                              : (controlState.modeSyncStatus == 'FAILED'
                                                  ? 'Gagal Kirim'
                                                  : 'Default')))),
                              isSuccess: controlState.modeSyncStatus == 'IN_SYNC',
                              isError: controlState.modeSyncStatus == 'REJECTED' ||
                                  controlState.modeSyncStatus == 'TIMEOUT' ||
                                  controlState.modeSyncStatus == 'FAILED',
                              isNeutral: controlState.modeSyncStatus == 'DEFAULT_UNCONFIRMED',
                            ),
                            _buildStatusChip(
                              label: 'Command ACK',
                              value: _commandStatusLabel(
                                  controlState.lastCommandStatus),
                              isSuccess:
                                  controlState.lastCommandStatus == 'APPLIED',
                              isError: controlState.lastCommandStatus ==
                                      'REJECTED' ||
                                  controlState.lastCommandStatus == 'FAILED' ||
                                  controlState.lastCommandStatus == 'TIMEOUT',
                              isNeutral:
                                  controlState.lastCommandStatus == null,
                            ),
                            _buildStatusChip(
                              label: 'Controller',
                              value: controlState.safetyOverride
                                  ? 'SAFETY OVERRIDE'
                                  : (controlState.controllerState ?? 'NORMAL'),
                              isSuccess: !controlState.safetyOverride &&
                                  controlState.controllerState != null,
                              isError: controlState.safetyOverride,
                              isNeutral: !controlState.safetyOverride &&
                                  controlState.controllerState == null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  OperatingModeSelector(
                    isAllAuto: controlState.isAllAuto,
                    isAllManual: controlState.isAllManual,
                    modeSyncStatus: controlState.modeSyncStatus,
                    modeSyncError: controlState.modeSyncError,
                    onSetAllAuto: () => DeviceControlController.instance
                        .setOperatingMode(slaveKey, DeviceMode.auto),
                    onSetAllManual: () => DeviceControlController.instance
                        .setOperatingMode(slaveKey, DeviceMode.manual),
                  ),

                  const SizedBox(height: 16),

                  // 1. LED Heater (Relay CH2 — GPIO 27, Independent AUTO/MANUAL)
                  DeviceControlCard(
                    key: const Key('device_screen_card_led_heater'),
                    title: 'LED Heater',
                    description:
                        'Temp control (GPIO 27) • Actual: ${controlState.ledHeaterFeedback == null ? (effectivePhysicalOutputsEnabled == false ? "OFF (Dry-Run)" : "Unreported") : (controlState.ledHeaterFeedback! ? "ON" : "OFF")}${controlState.requestedLedHeater != null ? " • Requested: ${controlState.requestedLedHeater! ? "ON" : "OFF"}" : ""} • Target: ${controlState.ledHeaterOn ? "ON" : "OFF"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                    isLamp: true,
                    isAutoMode: controlState.ledHeaterMode == DeviceMode.auto,
                    statusText: controlState.actualLedHeaterStatusText(
                      allowMockCommandFallback: allowMockCommandFallback,
                    ),
                    controlType: DeviceControlType.toggle,
                    isOn: controlState.ledHeaterOn,
                    onModeToggle: (isAuto) {
                      DeviceControlController.instance.setLedHeaterMode(
                        slaveKey,
                        isAuto ? DeviceMode.auto : DeviceMode.manual,
                      );
                    },
                    onToggleChanged: (val) {
                      DeviceControlController.instance
                          .setLedHeater(slaveKey, val);
                    },
                  ),

                  const SizedBox(height: 12),

                  // 2. Mist Maker (Relay CH1 — GPIO 26, Independent AUTO/MANUAL)
                  DeviceControlCard(
                    key: const Key('device_screen_card_mist_maker'),
                    title: 'Mist Maker',
                    description:
                        'Humidity control (GPIO 26) • Actual: ${controlState.mistMakerFeedback == null ? (effectivePhysicalOutputsEnabled == false ? "OFF (Dry-Run)" : "Unreported") : (controlState.mistMakerFeedback! ? "ON" : "OFF")}${controlState.requestedMistMaker != null ? " • Requested: ${controlState.requestedMistMaker! ? "ON" : "OFF"}" : ""} • Target: ${controlState.mistMakerOn ? "ON" : "OFF"} • Cooldown: ${(controlState.mistCooldownRemainingSec ?? 0) > 0 ? "${controlState.mistCooldownRemainingSec}s rem" : "Ready"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                    isMistMaker: true,
                    isAutoMode: controlState.mistMakerMode == DeviceMode.auto,
                    statusText: controlState.actualMistMakerStatusText(
                      allowMockCommandFallback: allowMockCommandFallback,
                    ),
                    controlType: DeviceControlType.toggle,
                    isOn: controlState.mistMakerOn,
                    onModeToggle: (isAuto) {
                      DeviceControlController.instance.setMistMakerMode(
                        slaveKey,
                        isAuto ? DeviceMode.auto : DeviceMode.manual,
                      );
                    },
                    onToggleChanged: (val) {
                      DeviceControlController.instance
                          .setMistMaker(slaveKey, val);
                    },
                  ),

                  const SizedBox(height: 12),

                  // 3. Fan Group (Single PWM — GPIO 18, Independent AUTO/MANUAL, AUTO->MANUAL = 0%)
                  DeviceControlCard(
                    key: const Key('device_screen_card_fan_group'),
                    title: 'Fan',
                    description:
                        'Fan Group • Single PWM 0–100% (GPIO 18) • Actual: ${controlState.fanSpeedFeedback == null ? (effectivePhysicalOutputsEnabled == false ? "0 % (Dry-Run)" : "Unreported") : "${controlState.fanSpeedFeedback} %"}${controlState.requestedFanSpeed != null ? " • Requested: ${controlState.requestedFanSpeed} %" : ""} • Target: ${controlState.fanSpeed} % • State: ${controlState.controllerState ?? "NORMAL"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                    isMistMaker: false,
                    isAutoMode: controlState.fanMode == DeviceMode.auto,
                    statusText: controlState.actualFanSpeedStatusText(
                      allowMockCommandFallback: allowMockCommandFallback,
                    ),
                    controlType: DeviceControlType.slider,
                    fanSpeed: controlState.fanSpeed,
                    onModeToggle: (isAuto) {
                      DeviceControlController.instance.setFanMode(
                        slaveKey,
                        isAuto ? DeviceMode.auto : DeviceMode.manual,
                      );
                    },
                    onFanSpeedChanged: (val) {
                      DeviceControlController.instance
                          .setFanSpeed(slaveKey, val);
                    },
                  ),

                  const SizedBox(height: 14),

                  // 4. Catatan Keamanan Perangkat Keras
                  const DeviceNoticeCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _commandStatusLabel(String? status) {
    switch (status) {
      case 'PENDING':
        return 'Menunggu ACK...';
      case 'APPLIED':
        return 'Diterapkan (APPLIED)';
      case 'REJECTED':
        return 'Ditolak (REJECTED)';
      case 'FAILED':
        return 'Gagal Kirim (FAILED)';
      case 'TIMEOUT':
        return 'Timeout ACK';
      default:
        return 'Siap';
    }
  }

  Widget _buildStatusChip({
    required String label,
    required String value,
    bool isSuccess = false,
    bool isNeutral = false,
    bool isError = false,
  }) {
    final Color bg = isError
        ? const Color(0xFFFEF2F2)
        : (isNeutral
            ? const Color(0xFFF1F5F9)
            : (isSuccess ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB)));
    final Color border = isError
        ? const Color(0xFFFCA5A5)
        : (isNeutral
            ? const Color(0xFFCBD5E1)
            : (isSuccess ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A)));
    final Color text = isError
        ? const Color(0xFF991B1B)
        : (isNeutral
            ? const Color(0xFF475569)
            : (isSuccess ? const Color(0xFF166534) : const Color(0xFF92400E)));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 11),
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: text.withValues(alpha: 0.8),
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    String chamberName,
    bool isAllAuto,
    bool isAllManual,
  ) {
    final isDesktop = context.isDesktop;

    String subtitle;
    if (isAllAuto) {
      subtitle =
          'Automatic actuator control based on sensor values and setpoints';
    } else if (isAllManual) {
      subtitle = 'Manual control for direct actuator adjustment';
    } else {
      subtitle =
          'Actuator control with customized auto and manual configurations';
    }

    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 28.0 : 16.0,
        vertical: 18.0,
      ),
      child: Row(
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
                  children: [
                    const Text(
                      'Kontrol Perangkat',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.lightTextPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Container(
                      key: const Key('active_device_badge_device_control'),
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
                        chamberName,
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
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    subtitle,
                    key: ValueKey<String>(subtitle),
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.lightTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          if (isDesktop) ...[
            const DeviceSelector(compact: true),
            const SizedBox(width: 16),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                '14:32',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '26 Apr 2025',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.lightTextSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
