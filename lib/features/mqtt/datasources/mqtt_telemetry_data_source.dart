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
    final hasData = slave.hasSensorData;

    final defaultStatus = !isOnline
        ? (slave.connectionStatus.toLowerCase() == 'unknown'
            ? 'Unknown'
            : 'Offline')
        : (hasData ? 'Within range' : 'Belum ada data sensor');

    return ChamberTelemetry(
      slaveKey: slaveKey,
      isOffline: !isOnline,
      temperature: hasData ? s.suhuAverage : 0.0,
      sensor1Temperature: hasData ? s.suhu1 : 0.0,
      sensor2Temperature: hasData ? s.suhu2 : 0.0,
      temperatureStatus: defaultStatus,
      humidity: hasData ? s.kelembabanAverage.round() : 0,
      sensor1Humidity: hasData ? s.kelembaban1.round() : 0,
      sensor2Humidity: hasData ? s.kelembaban2.round() : 0,
      humidityStatus: defaultStatus,
      lightLux: hasData ? s.cahaya : 0,
      ambientLightLux: hasData ? s.cahaya : 0,
      lightStatus: defaultStatus,
      waterLevel: WaterLevelTelemetry(
        slaveKey: slaveKey,
        percentage: hasData ? s.waterLevel : 0,
        status: isOnline && hasData ? 'Normal' : defaultStatus,
        description:
            hasData ? 'Bak air / Mist Maker' : 'Belum ada data sensor',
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
