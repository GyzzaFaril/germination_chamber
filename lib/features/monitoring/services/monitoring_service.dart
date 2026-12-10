import '../models/monitoring_data.dart';
import '../../devices/services/device_controller.dart';
import '../../sensor/services/telemetry_service.dart';

/// Service untuk menyediakan data telemetri historis dan sensor terkini per deviceId
class MonitoringService {
  MonitoringService._();

  /// Mock data default untuk backward-compatibility
  /// Mock data default untuk backward-compatibility
  static MonitoringDeviceModel get mockData => getDataForSlave('slave1');

  /// Mengambil data monitoring lengkap berdasarkan slaveKey
  static MonitoringDeviceModel getDataForSlave(String slaveKey) {
    final telemetry = TelemetryService.getTelemetryForSlave(slaveKey);
    final isMock = TelemetryService.isMockDataSource;

    final soilStatus = telemetry.isOffline
        ? 'Offline'
        : (!telemetry.hasSoilMoisture
            ? 'No data'
            : (telemetry.soilValid == false
                ? 'Sensor Invalid'
                : telemetry.soilMoisturePercentDisplay));

    final soilMetric = CurrentSensorMetric(
      label: 'Soil Moisture',
      value: telemetry.soilMoistureRawDisplay,
      unit: 'ADC',
      status: soilStatus,
    );

    if (!isMock) {
      return MonitoringDeviceModel(
        slaveKey: slaveKey,
        isOnline: !telemetry.isOffline,
        temperature: CurrentSensorMetric(
          label: 'Temperature',
          value: telemetry.temperatureDisplay,
          unit: '°C',
          status: telemetry.temperatureStatus,
        ),
        humidity: CurrentSensorMetric(
          label: 'Kelembapan',
          value: telemetry.humidityDisplay,
          unit: '%RH',
          status: telemetry.humidityStatus,
        ),
        light: CurrentSensorMetric(
          label: 'Cahaya',
          value: telemetry.lightDisplay,
          unit: 'lux',
          status: telemetry.lightStatus,
        ),
        soilMoisture: soilMetric,
        waterLevel: CurrentSensorMetric(
          label: 'Water Level',
          value: '--',
          unit: '%',
          status: 'Not Installed',
        ),
        latestReadings: const [],
        getTelemetryPoints: (_) => const [],
      );
    }

    switch (slaveKey) {
      case 'slave2':
        return MonitoringDeviceModel(
          slaveKey: 'slave2',
          isOnline: !telemetry.isOffline,
          temperature: CurrentSensorMetric(
            label: 'Temperature',
            value: telemetry.temperatureDisplay,
            unit: '°C',
            status: telemetry.temperatureStatus,
          ),
          humidity: CurrentSensorMetric(
            label: 'Kelembapan',
            value: telemetry.humidityDisplay,
            unit: '%RH',
            status: telemetry.humidityStatus,
          ),
          light: CurrentSensorMetric(
            label: 'Cahaya',
            value: telemetry.lightDisplay,
            unit: 'lux',
            status: telemetry.lightStatus,
          ),
          soilMoisture: soilMetric,
          waterLevel: CurrentSensorMetric(
            label: 'Water Level',
            value: telemetry.waterLevel.valueString,
            unit: '%',
            status: telemetry.waterLevel.status,
          ),
          latestReadings: _latestReadingsChamberB,
          getTelemetryPoints: (period) => _getTelemetryPointsChamberB(period),
        );

      case 'slave3':
        return MonitoringDeviceModel(
          slaveKey: 'slave3',
          isOnline: !telemetry.isOffline,
          temperature: CurrentSensorMetric(
            label: 'Temperature',
            value: telemetry.temperatureDisplay,
            unit: '°C',
            status: telemetry.temperatureStatus,
          ),
          humidity: CurrentSensorMetric(
            label: 'Kelembapan',
            value: telemetry.humidityDisplay,
            unit: '%RH',
            status: telemetry.humidityStatus,
          ),
          light: CurrentSensorMetric(
            label: 'Cahaya',
            value: telemetry.lightDisplay,
            unit: 'lux',
            status: telemetry.lightStatus,
          ),
          soilMoisture: soilMetric,
          waterLevel: CurrentSensorMetric(
            label: 'Water Level',
            value: telemetry.waterLevel.valueString,
            unit: '%',
            status: telemetry.waterLevel.status,
          ),
          latestReadings: const [],
          getTelemetryPoints: (period) => const [],
        );

      case 'slave1':
      default:
        return MonitoringDeviceModel(
          slaveKey: 'slave1',
          isOnline: !telemetry.isOffline,
          temperature: CurrentSensorMetric(
            label: 'Temperature',
            value: telemetry.temperatureDisplay,
            unit: '°C',
            status: telemetry.temperatureStatus,
          ),
          humidity: CurrentSensorMetric(
            label: 'Kelembapan',
            value: telemetry.humidityDisplay,
            unit: '%RH',
            status: telemetry.humidityStatus,
          ),
          light: CurrentSensorMetric(
            label: 'Cahaya',
            value: telemetry.lightDisplay,
            unit: 'lux',
            status: telemetry.lightStatus,
          ),
          soilMoisture: soilMetric,
          waterLevel: CurrentSensorMetric(
            label: 'Water Level',
            value: telemetry.waterLevel.valueString,
            unit: '%',
            status: telemetry.waterLevel.status,
          ),
          latestReadings: MonitoringData.latestReadings,
          getTelemetryPoints: (period) => MonitoringData.getTelemetryPoints(period),
        );
    }
  }

  static const List<SensorReadingRow> _latestReadingsChamberB = [
    SensorReadingRow(
      time: '14:30',
      temperature: '27.8',
      humidity: '81',
      light: '6850',
      waterLevel: '75',
    ),
    SensorReadingRow(
      time: '14:20',
      temperature: '27.7',
      humidity: '81',
      light: '6820',
      waterLevel: '75',
    ),
    SensorReadingRow(
      time: '14:10',
      temperature: '27.6',
      humidity: '82',
      light: '6800',
      waterLevel: '76',
    ),
    SensorReadingRow(
      time: '14:00',
      temperature: '27.5',
      humidity: '82',
      light: '6780',
      waterLevel: '75',
    ),
    SensorReadingRow(
      time: '13:50',
      temperature: '27.5',
      humidity: '82',
      light: '6750',
      waterLevel: '74',
    ),
  ];

  static List<TelemetryPoint> _getTelemetryPointsChamberB(String period) {
    switch (period) {
      case '1H':
        return const [
          TelemetryPoint(
            timeLabel: '13:40',
            temperature: 27.4,
            humidity: 82.0,
            light: 6720,
            waterLevel: 74.0,
          ),
          TelemetryPoint(
            timeLabel: '13:50',
            temperature: 27.5,
            humidity: 81.8,
            light: 6750,
            waterLevel: 74.5,
          ),
          TelemetryPoint(
            timeLabel: '14:00',
            temperature: 27.5,
            humidity: 81.5,
            light: 6790,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '14:10',
            temperature: 27.6,
            humidity: 81.5,
            light: 6810,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '14:20',
            temperature: 27.7,
            humidity: 81.2,
            light: 6830,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '14:30',
            temperature: 27.8,
            humidity: 81.0,
            light: 6850,
            waterLevel: 75.0,
          ),
        ];

      case '24H':
        return const [
          TelemetryPoint(
            timeLabel: '18:00',
            temperature: 26.7,
            humidity: 84.0,
            light: 6100,
            waterLevel: 77.0,
          ),
          TelemetryPoint(
            timeLabel: '22:00',
            temperature: 26.2,
            humidity: 85.0,
            light: 5800,
            waterLevel: 76.5,
          ),
          TelemetryPoint(
            timeLabel: '02:00',
            temperature: 25.9,
            humidity: 86.0,
            light: 5800,
            waterLevel: 76.0,
          ),
          TelemetryPoint(
            timeLabel: '06:00',
            temperature: 26.4,
            humidity: 85.0,
            light: 6400,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '10:00',
            temperature: 27.2,
            humidity: 82.5,
            light: 6700,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '14:00',
            temperature: 27.8,
            humidity: 81.0,
            light: 6850,
            waterLevel: 75.0,
          ),
        ];

      case '7D':
        return const [
          TelemetryPoint(
            timeLabel: '20 Apr',
            temperature: 27.3,
            humidity: 82.0,
            light: 6600,
            waterLevel: 77.0,
          ),
          TelemetryPoint(
            timeLabel: '21 Apr',
            temperature: 27.5,
            humidity: 81.5,
            light: 6700,
            waterLevel: 76.5,
          ),
          TelemetryPoint(
            timeLabel: '22 Apr',
            temperature: 27.6,
            humidity: 82.0,
            light: 6750,
            waterLevel: 76.0,
          ),
          TelemetryPoint(
            timeLabel: '23 Apr',
            temperature: 27.7,
            humidity: 81.8,
            light: 6800,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '24 Apr',
            temperature: 27.5,
            humidity: 82.2,
            light: 6720,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '25 Apr',
            temperature: 27.7,
            humidity: 81.5,
            light: 6800,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '26 Apr',
            temperature: 27.8,
            humidity: 81.0,
            light: 6850,
            waterLevel: 75.0,
          ),
        ];

      case '6H':
      default:
        return const [
          TelemetryPoint(
            timeLabel: '09:00',
            temperature: 26.8,
            humidity: 83.5,
            light: 6300,
            waterLevel: 76.0,
          ),
          TelemetryPoint(
            timeLabel: '10:00',
            temperature: 27.1,
            humidity: 83.0,
            light: 6500,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '11:00',
            temperature: 27.4,
            humidity: 82.2,
            light: 6700,
            waterLevel: 75.5,
          ),
          TelemetryPoint(
            timeLabel: '12:00',
            temperature: 27.7,
            humidity: 81.8,
            light: 6900,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '13:00',
            temperature: 27.5,
            humidity: 82.0,
            light: 6800,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '14:00',
            temperature: 27.6,
            humidity: 81.5,
            light: 6820,
            waterLevel: 75.0,
          ),
          TelemetryPoint(
            timeLabel: '14:30',
            temperature: 27.8,
            humidity: 81.0,
            light: 6850,
            waterLevel: 75.0,
          ),
        ];
    }
  }

  /// Kompatibilitas alias untuk pemanggil lama
  static MonitoringDeviceModel getDataForDevice(String deviceId) =>
      getDataForSlave(deviceId);

  Future<MonitoringDeviceModel> getMonitoringData({String? slaveKey}) async {
    final key = slaveKey ?? DeviceController.instance.selectedSlaveKey;
    return getDataForSlave(key);
  }
}
