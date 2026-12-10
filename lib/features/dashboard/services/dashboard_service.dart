import '../models/dashboard_data_model.dart';
import '../../device_control/models/device_control_state.dart';
import '../../device_control/models/device_mode.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/device_controller.dart';
import '../../sensor/services/telemetry_service.dart';

/// Service untuk menyediakan data Dashboard Firmware v2 yang ter-scope per slaveKey.
class DashboardService {
  DashboardService._();

  static DashboardDataModel get mockData => getDataForSlave('slave1');

  /// Mengambil data Dashboard spesifik per slaveKey dan mengintegrasikannya dengan
  /// DeviceControlState & ChamberTelemetry (Firmware v2).
  static DashboardDataModel getDataForSlave(
    String slaveKey, [
    DeviceControlState? controlState,
  ]) {
    final state = controlState ??
        DeviceControlController.instance.getStateForSlave(slaveKey);
    final telemetry = TelemetryService.getTelemetryForSlave(slaveKey);

    final effectiveKey = (slaveKey == 'chamber-a')
        ? 'slave1'
        : (slaveKey == 'chamber-b')
            ? 'slave2'
            : (slaveKey == 'chamber-c')
                ? 'slave3'
                : slaveKey;

    final isMock = TelemetryService.isMockDataSource;
    final slave = DeviceController.instance.getSlave(effectiveKey);
    final isOnline = isMock ? !telemetry.isOffline : (slave?.isOnline ?? false);
    final connStatus = isMock
        ? (telemetry.isOffline ? 'offline' : 'online')
        : (slave?.connectionStatus.toLowerCase() ?? 'unknown');
    final hasData = isMock ? !telemetry.isOffline : (slave?.hasSensorData ?? false);

    final hasKnownModes = isMock ||
        isOnline ||
        slave?.controller != null ||
        state.hasSyncedModes ||
        state.reportedMistMakerMode != null ||
        state.reportedLedHeaterMode != null ||
        state.reportedFanMode != null;

    final resolvedModes = _resolveIndependentActuatorModes(
      state,
      slaveController: slave?.controller,
      hasKnownModes: hasKnownModes,
    );
    final modeSet = {
      resolvedModes.ledHeater,
      resolvedModes.mistMaker,
      resolvedModes.fanGroup,
    };
    final String derivedSummaryMode;
    if (modeSet.contains('AUTO') && modeSet.contains('MANUAL')) {
      derivedSummaryMode = 'MIXED';
    } else if (modeSet.length == 1 && modeSet.first != 'UNKNOWN') {
      derivedSummaryMode = modeSet.first;
    } else {
      derivedSummaryMode = telemetry.controllerMode ??
          (state.operatingMode == DeviceMode.auto ? 'AUTO' : 'MANUAL');
    }

    final reportedMode = derivedSummaryMode;
    final reportedState = telemetry.controllerState ??
        state.controllerState ??
        (isOnline ? 'NORMAL' : 'OFFLINE');
    final safetyOverride = telemetry.safetyOverride || state.safetyOverride;
    final physicalOutputsEnabled =
        slave?.controller?.physicalOutputsEnabled ??
        state.physicalOutputsEnabled ??
        true;
    final allowMockCommandFallback = isMock &&
        DeviceControlController.instance.apiService == null &&
        state.lastFeedbackReported == null &&
        state.physicalOutputsEnabled == null;

    final reqLed =
        slave?.requestedActuator?.ledHeater ?? state.requestedLedHeater;
    final reqMist =
        slave?.requestedActuator?.mistMaker ?? state.requestedMistMaker;
    final reqFan =
        slave?.requestedActuator?.fanSpeed ?? state.requestedFanSpeed;
    final requestedSummary =
        (reqLed != null || reqMist != null || reqFan != null)
            ? 'Requested: LED ${reqLed == null ? "N/A" : (reqLed ? "ON" : "OFF")} • Mist ${reqMist == null ? "N/A" : (reqMist ? "ON" : "OFF")} • Fan ${reqFan != null ? "$reqFan%" : "N/A"}'
            : null;
    final mistCooldownSec =
        slave?.controller?.mistCooldownRemainingSec ??
        state.mistCooldownRemainingSec;

    String systemState;
    if (!isOnline) {
      if (connStatus == 'unknown') {
        systemState = 'UNKNOWN';
      } else if (connStatus == 'inactive') {
        systemState = 'INACTIVE';
      } else {
        systemState = 'OFFLINE';
      }
    } else if (safetyOverride) {
      systemState = 'SAFETY OVERRIDE';
    } else {
      systemState = reportedState.toUpperCase();
    }

    final systemMode = isOnline ? reportedMode.toUpperCase() : 'DISCONNECTED';

    String subheaderText;
    if (isOnline && safetyOverride) {
      subheaderText =
          'Safety override lokal ESP32 aktif untuk melindungi chamber dan aktuator.';
    } else if (isOnline) {
      subheaderText =
          'Sistem memantau sensor AHT20, BH1750, dan Soil Moisture V1.2 secara realtime.';
    } else if (connStatus == 'unknown') {
      subheaderText =
          'Perangkat belum terhubung atau belum mengirim telemetri.';
    } else if (connStatus == 'inactive') {
      subheaderText = 'Chamber dinonaktifkan di sistem.';
    } else {
      subheaderText =
          'Perangkat tidak terhubung. Menunggu telemetri terbaru dari ESP32.';
    }

    // Format timestamp dari lastSeenAt jika tersedia pada mode live
    String timeText = isMock ? '14:32' : '--:--';
    String dateText = isMock ? '26 Apr 2025' : 'Belum ada data';
    if (!isMock && slave?.lastSeenAt != null) {
      final dt = slave!.lastSeenAt!.toLocal();
      timeText =
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
      ];
      dateText = '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    }

    final tempOk = hasData && telemetry.hasTemperature && (telemetry.aht20Valid ?? true);
    final humOk = hasData && telemetry.hasHumidity && (telemetry.aht20Valid ?? true);
    final lightOk = hasData && telemetry.hasLight && (telemetry.bh1750Valid ?? true);
    final soilOk = hasData && telemetry.hasSoilMoisture && (telemetry.soilValid ?? true);

    final tempStatus = !isOnline
        ? (connStatus == 'unknown' ? 'Unknown' : 'Offline')
        : (!hasData
            ? 'No data'
            : (tempOk ? 'AHT20 OK' : 'Sensor Invalid'));

    final humStatus = !isOnline
        ? (connStatus == 'unknown' ? 'Unknown' : 'Offline')
        : (!hasData
            ? 'No data'
            : (humOk ? 'AHT20 OK' : 'Sensor Invalid'));

    final lightStatus = !isOnline
        ? (connStatus == 'unknown' ? 'Unknown' : 'Offline')
        : (!hasData
            ? 'No data'
            : (lightOk ? 'BH1750 • Monitoring' : 'Sensor Invalid'));

    final soilStatus = !isOnline
        ? (connStatus == 'unknown' ? 'Unknown' : 'Offline')
        : (!hasData
            ? 'No data'
            : (!soilOk
                ? 'Sensor Invalid'
                : (telemetry.soilMoisturePercent == null
                    ? 'Uncalibrated'
                    : '${telemetry.soilMoisturePercent!.toStringAsFixed(1)} %')));

    return DashboardDataModel(
      timeText: timeText,
      dateText: dateText,
      systemState: systemState,
      systemMode: systemMode,
      subheaderText: subheaderText,
      sensor1: SensorMetric(
        title: 'Temperature',
        tag: 'AHT20',
        temperature: tempOk ? telemetry.temperature : 0.0,
        humidity: humOk ? telemetry.humidity : 0,
        statusLabel: tempStatus,
      ),
      sensor2: SensorMetric(
        title: 'Kelembapan',
        tag: 'AHT20',
        temperature: tempOk ? telemetry.temperature : 0.0,
        humidity: humOk ? telemetry.humidity : 0,
        statusLabel: humStatus,
      ),
      roomAverage: SensorMetric(
        title: 'Rata-rata Ruang',
        tag: 'AHT20',
        temperature: tempOk ? telemetry.temperature : 0.0,
        humidity: humOk ? telemetry.humidity : 0,
        statusLabel: tempStatus,
      ),
      lightLux: lightOk ? telemetry.ambientLightLux : 0,
      lightStatus: lightStatus,
      actuators: buildActuatorsFromControlState(
        state,
        slaveController: slave?.controller,
        hasKnownModes: hasKnownModes,
        physicalOutputsEnabled: physicalOutputsEnabled,
        allowCommandFallback: allowMockCommandFallback,
      ),
      waterLevelPercent: 0,
      waterLevelStatus: 'Not Installed',
      waterLevelSubtitle: 'Hardware v2 tidak memiliki sensor water level',
      lightConditionSubtitle: lightOk ? 'BH1750 monitoring-only' : lightStatus,
      temperatureDisplay: tempOk ? telemetry.temperatureDisplay : '--',
      temperatureStatus: tempStatus,
      humidityDisplay: humOk ? telemetry.humidityDisplay : '--',
      humidityStatus: humStatus,
      lightLuxDisplay: lightOk ? telemetry.lightDisplay : '--',
      soilMoistureRawDisplay: soilOk ? telemetry.soilMoistureRawDisplay : '--',
      soilMoisturePercentDisplay:
          soilOk ? telemetry.soilMoisturePercentDisplay : '--',
      soilMoistureStatus: soilStatus,
      aht20Valid: telemetry.aht20Valid,
      bh1750Valid: telemetry.bh1750Valid,
      soilValid: telemetry.soilValid,
      controllerState: reportedState.toUpperCase(),
      safetyOverride: safetyOverride,
      physicalOutputsEnabled: physicalOutputsEnabled,
      requestedActuatorSummary: requestedSummary,
      mistCooldownRemainingSec: mistCooldownSec,
    );
  }

  static DashboardDataModel getDataForDevice(
    String deviceId, [
    DeviceControlState? controlState,
  ]) {
    return getDataForSlave(deviceId, controlState);
  }

  static String? _deviceModeLabel(DeviceMode? mode) {
    if (mode == null) return null;
    return mode == DeviceMode.auto ? 'AUTO' : 'MANUAL';
  }

  static String? _normalizeModeLabel(String? raw) {
    final upper = raw?.trim().toUpperCase();
    if (upper == 'AUTO' || upper == 'MANUAL') return upper;
    return null;
  }

  static ({String ledHeater, String mistMaker, String fanGroup})
      _resolveIndependentActuatorModes(
    DeviceControlState state, {
    SlaveControllerStatus? slaveController,
    bool hasKnownModes = true,
  }) {
    if (!hasKnownModes) {
      return (
        ledHeater: 'UNKNOWN',
        mistMaker: 'UNKNOWN',
        fanGroup: 'UNKNOWN',
      );
    }

    final ledMode = _normalizeModeLabel(slaveController?.ledHeaterMode) ??
        _deviceModeLabel(state.reportedLedHeaterMode) ??
        _deviceModeLabel(state.ledHeaterMode) ??
        'UNKNOWN';
    final mistMode = _normalizeModeLabel(slaveController?.mistMakerMode) ??
        _deviceModeLabel(state.reportedMistMakerMode) ??
        _deviceModeLabel(state.mistMakerMode) ??
        'UNKNOWN';
    final fanMode = _normalizeModeLabel(slaveController?.fanMode) ??
        _deviceModeLabel(state.reportedFanMode) ??
        _deviceModeLabel(state.fanMode) ??
        'UNKNOWN';

    return (
      ledHeater: ledMode,
      mistMaker: mistMode,
      fanGroup: fanMode,
    );
  }

  /// Membangun daftar 3 aktuator aktual Firmware v2 dengan mode independen per aktuator:
  /// 1. LED Heater (GPIO 27)
  /// 2. Mist Maker (GPIO 26)
  /// 3. Fan Group (Shared Intake & Exhaust PWM, GPIO 18)
  static List<ActuatorDevice> buildActuatorsFromControlState(
    DeviceControlState state, {
    SlaveControllerStatus? slaveController,
    bool hasKnownModes = true,
    bool physicalOutputsEnabled = true,
    bool allowCommandFallback = true,
  }) {
    final modes = _resolveIndependentActuatorModes(
      state,
      slaveController: slaveController,
      hasKnownModes: hasKnownModes,
    );

    final bool? actualLed = !physicalOutputsEnabled
        ? false
        : (state.ledHeaterFeedback ??
            (allowCommandFallback ? state.ledHeaterOn : null));
    final bool? actualMist = !physicalOutputsEnabled
        ? false
        : (state.mistMakerFeedback ??
            (allowCommandFallback ? state.mistMakerOn : null));
    final int? actualFan = !physicalOutputsEnabled
        ? 0
        : (state.fanSpeedFeedback ??
            (allowCommandFallback ? state.fanSpeed : null));

    return [
      ActuatorDevice(
        name: 'LED Heater',
        description: 'Supplemental heating • GPIO 27',
        stateText: actualLed == null ? 'N/A' : (actualLed ? 'ON' : 'OFF'),
        modeText: modes.ledHeater,
        isActive: actualLed == true,
        hasIcon: true,
      ),
      ActuatorDevice(
        name: 'Mist Maker',
        description: 'Humidifier • GPIO 26',
        stateText: actualMist == null ? 'N/A' : (actualMist ? 'ON' : 'OFF'),
        modeText: modes.mistMaker,
        isActive: actualMist == true,
        hasIcon: true,
      ),
      ActuatorDevice(
        name: 'Fan Group',
        description: 'Shared Intake & Exhaust • GPIO 18',
        stateText: actualFan == null ? 'N/A' : '$actualFan %',
        modeText: modes.fanGroup,
        isActive: (actualFan ?? 0) > 0,
        hasIcon: false,
      ),
    ];
  }

  Future<DashboardDataModel> getDashboardData({String? slaveKey}) async {
    final key = slaveKey ?? DeviceController.instance.selectedSlaveKey;
    return getDataForSlave(key);
  }
}
