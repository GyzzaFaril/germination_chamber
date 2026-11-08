import '../models/dashboard_data_model.dart';
import '../../device_control/models/device_control_state.dart';
import '../../device_control/models/device_mode.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../devices/services/device_controller.dart';
import '../../sensor/services/telemetry_service.dart';

/// Service untuk menyediakan data Dashboard yang ter-scope per slaveKey
class DashboardService {
  DashboardService._();

  /// Mock data default untuk backward-compatibility
  static DashboardDataModel get mockData => getDataForSlave('slave1');

  /// Mengambil data Dashboard spesifik per slaveKey dan mengintegrasikannya dengan DeviceControlState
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
    if (!isMock) {
      final slave = DeviceController.instance.getSlave(effectiveKey);
      final isOnline = slave?.isOnline ?? false;
      final connStatus = slave?.connectionStatus.toLowerCase() ?? 'unknown';
      final hasData = slave?.hasSensorData ?? false;

      String systemState;
      if (connStatus == 'online') {
        systemState = 'NORMAL';
      } else if (connStatus == 'unknown') {
        systemState = 'UNKNOWN';
      } else if (connStatus == 'inactive') {
        systemState = 'INACTIVE';
      } else {
        systemState = 'OFFLINE';
      }

      final systemMode = isOnline
          ? (state.operatingMode == DeviceMode.auto ? 'AUTO' : 'MANUAL')
          : 'DISCONNECTED';

      String subheaderText;
      if (connStatus == 'online') {
        subheaderText =
            'Sistem memantau kondisi ruang dan menjaga parameter secara otomatis.';
      } else if (connStatus == 'unknown') {
        subheaderText =
            'Perangkat belum terhubung atau belum mengirim telemetri.';
      } else if (connStatus == 'inactive') {
        subheaderText = 'Chamber dinonaktifkan di sistem.';
      } else {
        subheaderText =
            'Perangkat offline (tidak ada telemetri dalam 15 detik terakhir).';
      }

      final sensorStatus = isOnline && hasData
          ? 'Sensor aktif'
          : (!hasData ? 'Belum ada data sensor' : 'Offline');

      return DashboardDataModel(
        timeText: '--:--',
        dateText: 'Belum ada data',
        systemState: systemState,
        systemMode: systemMode,
        subheaderText: subheaderText,
        sensor1: SensorMetric(
          title: 'Sensor 1',
          tag: 'Atas',
          temperature: hasData ? telemetry.sensor1Temperature : 0.0,
          humidity: hasData ? telemetry.sensor1Humidity : 0,
          statusLabel: sensorStatus,
        ),
        sensor2: SensorMetric(
          title: 'Sensor 2',
          tag: 'Bawah',
          temperature: hasData ? telemetry.sensor2Temperature : 0.0,
          humidity: hasData ? telemetry.sensor2Humidity : 0,
          statusLabel: hasData ? null : 'Belum ada data sensor',
        ),
        roomAverage: SensorMetric(
          title: 'Rata-rata Ruang',
          tag: 'Gabungan Sensor',
          temperature: hasData ? telemetry.temperature : 0.0,
          humidity: hasData ? telemetry.humidity : 0,
          statusLabel: hasData ? 'Kondisi ruang' : 'Belum ada data sensor',
        ),
        lightLux: hasData ? telemetry.ambientLightLux : 0,
        lightStatus: isOnline && hasData
            ? 'Normal'
            : (hasData ? 'Offline' : 'Belum ada data sensor'),
        actuators: buildActuatorsFromControlState(state),
        waterLevelPercent: hasData ? telemetry.waterLevel.percentage : 0,
        waterLevelStatus: isOnline && hasData
            ? telemetry.waterLevel.status
            : (hasData ? 'Offline' : 'Belum ada data sensor'),
        waterLevelSubtitle: hasData
            ? telemetry.waterLevel.description
            : 'Belum ada data sensor',
        lightConditionSubtitle: hasData
            ? (isOnline ? 'Sensor cahaya aktif' : 'Sensor offline')
            : 'Belum ada data sensor',
      );
    }

    switch (effectiveKey) {
      case 'slave2':
        return DashboardDataModel(
          timeText: '14:32',
          dateText: '26 Apr 2025',
          systemState: 'NORMAL',
          systemMode:
              state.operatingMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
          subheaderText:
              'Sistem memantau kondisi ruang dan menjaga parameter secara otomatis.',
          sensor1: SensorMetric(
            title: 'Sensor 1',
            tag: 'Atas',
            temperature: telemetry.sensor1Temperature,
            humidity: telemetry.sensor1Humidity,
            statusLabel: 'Sensor aktif',
          ),
          sensor2: SensorMetric(
            title: 'Sensor 2',
            tag: 'Bawah',
            temperature: telemetry.sensor2Temperature,
            humidity: telemetry.sensor2Humidity,
            statusLabel: null,
          ),
          roomAverage: SensorMetric(
            title: 'Rata-rata Ruang',
            tag: 'Gabungan Sensor',
            temperature: telemetry.temperature,
            humidity: telemetry.humidity,
            statusLabel: 'Kondisi ruang',
          ),
          lightLux: telemetry.ambientLightLux,
          lightStatus: telemetry.isOffline ? 'Offline' : 'Normal',
          actuators: buildActuatorsFromControlState(state),
          waterLevelPercent: telemetry.waterLevel.percentage,
          waterLevelStatus: telemetry.waterLevel.status,
          waterLevelSubtitle: telemetry.waterLevel.description,
          lightConditionSubtitle: 'Sensor cahaya aktif',
        );

      case 'slave3':
        return DashboardDataModel(
          timeText: '14:32',
          dateText: '26 Apr 2025',
          systemState: 'OFFLINE',
          systemMode: 'DISCONNECTED',
          subheaderText:
              'Perangkat tidak terhubung. Menampilkan telemetri terakhir.',
          sensor1: SensorMetric(
            title: 'Sensor 1',
            tag: 'Atas',
            temperature: 0.0,
            humidity: 0,
            statusLabel: 'Offline',
          ),
          sensor2: SensorMetric(
            title: 'Sensor 2',
            tag: 'Bawah',
            temperature: 0.0,
            humidity: 0,
            statusLabel: 'Offline',
          ),
          roomAverage: SensorMetric(
            title: 'Rata-rata Ruang',
            tag: 'Gabungan Sensor',
            temperature: 0.0,
            humidity: 0,
            statusLabel: 'Offline',
          ),
          lightLux: 0,
          lightStatus: 'Offline',
          actuators: buildActuatorsFromControlState(state),
          waterLevelPercent: 0,
          waterLevelStatus: 'Offline',
          waterLevelSubtitle: 'Sensor tidak terhubung',
          lightConditionSubtitle: 'Sensor offline',
        );

      case 'slave1':
      default:
        return DashboardDataModel(
          timeText: '14:32',
          dateText: '26 Apr 2025',
          systemState: 'NORMAL',
          systemMode:
              state.operatingMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
          subheaderText:
              'Sistem memantau kondisi ruang dan menjaga parameter secara otomatis.',
          sensor1: SensorMetric(
            title: 'Sensor 1',
            tag: 'Atas',
            temperature: telemetry.sensor1Temperature,
            humidity: telemetry.sensor1Humidity,
            statusLabel: 'Sensor aktif',
          ),
          sensor2: SensorMetric(
            title: 'Sensor 2',
            tag: 'Bawah',
            temperature: telemetry.sensor2Temperature,
            humidity: telemetry.sensor2Humidity,
            statusLabel: null,
          ),
          roomAverage: SensorMetric(
            title: 'Rata-rata Ruang',
            tag: 'Gabungan Sensor',
            temperature: telemetry.temperature,
            humidity: telemetry.humidity,
            statusLabel: 'Kondisi ruang',
          ),
          lightLux: telemetry.ambientLightLux,
          lightStatus: telemetry.isOffline ? 'Offline' : 'Normal',
          actuators: buildActuatorsFromControlState(state),
          waterLevelPercent: telemetry.waterLevel.percentage,
          waterLevelStatus: telemetry.waterLevel.status,
          waterLevelSubtitle: telemetry.waterLevel.description,
          lightConditionSubtitle: 'Sensor cahaya aktif',
        );
    }
  }

  /// Kompatibilitas alias untuk pemanggil lama
  static DashboardDataModel getDataForDevice(
    String deviceId, [
    DeviceControlState? controlState,
  ]) {
    return getDataForSlave(deviceId, controlState);
  }

  /// Membangun daftar ActuatorDevice dari status DeviceControlState
  static List<ActuatorDevice> buildActuatorsFromControlState(
      DeviceControlState state) {
    return [
      ActuatorDevice(
        name: 'Mist Maker',
        description: 'Pengabutan ultrasonik',
        stateText: state.mistMakerOn ? 'ON' : 'OFF',
        modeText: state.mistMakerMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
        isActive: state.mistMakerOn,
        hasIcon: true,
      ),
      ActuatorDevice(
        name: 'Blower',
        description: 'Sirkulasi udara',
        stateText: state.blowerOn ? 'ON' : 'OFF',
        modeText: state.blowerMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
        isActive: state.blowerOn,
        hasIcon: false,
      ),
      ActuatorDevice(
        name: 'Intake Fan',
        description: 'Udara masuk',
        stateText: '${state.intakeFanSpeed} %',
        modeText: state.intakeFanMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
        isActive: state.intakeFanSpeed > 0,
        hasIcon: false,
      ),
      ActuatorDevice(
        name: 'Exhaust Fan',
        description: 'Udara keluar',
        stateText: '${state.exhaustFanSpeed} %',
        modeText: state.exhaustFanMode == DeviceMode.auto ? 'AUTO' : 'MANUAL',
        isActive: state.exhaustFanSpeed > 0,
        hasIcon: false,
      ),
      ActuatorDevice(
        name: 'Lampu',
        description: 'Pencahayaan ruang',
        stateText: state.lampOn ? 'ON' : 'OFF',
        modeText: 'MANUAL',
        isActive: state.lampOn,
        hasIcon: true,
      ),
    ];
  }

  Future<DashboardDataModel> getDashboardData({String? slaveKey}) async {
    final key = slaveKey ?? DeviceController.instance.selectedSlaveKey;
    return getDataForSlave(key);
  }
}
