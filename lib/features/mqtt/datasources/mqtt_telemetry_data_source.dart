import '../../devices/services/device_controller.dart';
import '../../sensor/datasources/telemetry_data_source.dart';
import '../../sensor/models/chamber_telemetry.dart';
import '../../sensor/models/water_level_telemetry.dart';

/// Implementasi [TelemetryDataSource] berbasis MQTT & Realtime State.
/// Menyediakan pembacaan sensor langsung dari data slave yang telah diparse oleh MQTT.
class MqttTelemetryDataSource implements TelemetryDataSource {
  final DeviceController _deviceController;

  MqttTelemetryDataSource({DeviceController? deviceController})
      : _deviceController = deviceController ?? DeviceController.instance;

  static String _normalizeKey(String key) {
    if (key == 'chamber-a') return 'slave1';
    if (key == 'chamber-b') return 'slave2';
    if (key == 'chamber-c') return 'slave3';
    return key;
  }

  @override
  ChamberTelemetry getTelemetryForSlave(String slaveKey) {
    final effectiveKey = _normalizeKey(slaveKey);
    final slave = _deviceController.getSlave(effectiveKey);

    if (slave == null) {
      return ChamberTelemetry(
        slaveKey: slaveKey,
        isOffline: true,
        temperature: 0.0,
        sensor1Temperature: 0.0,
        sensor2Temperature: 0.0,
        temperatureStatus: 'Offline',
        humidity: 0,
        sensor1Humidity: 0,
        sensor2Humidity: 0,
        humidityStatus: 'Offline',
        lightLux: 0,
        ambientLightLux: 0,
        lightStatus: 'Offline',
        waterLevel: WaterLevelTelemetry(
          slaveKey: slaveKey,
          percentage: 0,
          status: 'Offline',
          description: 'Sensor tidak terhubung',
          isOffline: true,
        ),
      );
    }

    final s = slave.sensor;
    final isOnline = slave.isOnline;

    return ChamberTelemetry(
      slaveKey: slaveKey,
      isOffline: !isOnline,
      temperature: isOnline ? s.suhuAverage : 0.0,
      sensor1Temperature: isOnline ? s.suhu1 : 0.0,
      sensor2Temperature: isOnline ? s.suhu2 : 0.0,
      temperatureStatus: isOnline ? 'Within range' : 'Offline',
      humidity: isOnline ? s.kelembabanAverage.round() : 0,
      sensor1Humidity: isOnline ? s.kelembaban1.round() : 0,
      sensor2Humidity: isOnline ? s.kelembaban2.round() : 0,
      humidityStatus: isOnline ? 'Within range' : 'Offline',
      lightLux: isOnline ? s.cahaya : 0,
      ambientLightLux: isOnline ? s.cahaya : 0,
      lightStatus: isOnline ? 'Within range' : 'Offline',
      waterLevel: WaterLevelTelemetry(
        slaveKey: slaveKey,
        percentage: isOnline ? s.waterLevel : 0,
        status: isOnline ? 'Normal' : 'Offline',
        description: isOnline ? 'Bak air / Mist Maker' : 'Sensor tidak terhubung',
        isOffline: !isOnline,
      ),
    );
  }

  @override
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey) {
    return getTelemetryForSlave(slaveKey).waterLevel;
  }

  @override
  ChamberTelemetry getTelemetryForDevice(String deviceId) =>
      getTelemetryForSlave(deviceId);

  @override
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) =>
      getWaterLevelForSlave(deviceId);
}
