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
        hasTemperature: false,
        hasHumidity: false,
        hasLight: false,
        waterLevel: WaterLevelTelemetry(
          slaveKey: slaveKey,
          percentage: 0,
          status: 'Offline',
          description: 'Sensor tidak terhubung',
          isOffline: true,
          isAvailable: false,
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

    final bool isWaterAvailable = hasData && s.hasWaterLevel;
    final String waterStatus;
    final String waterDescription;

    if (!isOnline) {
      waterStatus = defaultStatus;
      waterDescription = 'Sensor tidak terhubung';
    } else if (!hasData) {
      waterStatus = defaultStatus;
      waterDescription = 'Belum ada data sensor';
    } else if (!s.hasWaterLevel) {
      waterStatus = 'Tidak Terpasang';
      waterDescription = 'Sensor tidak terpasang';
    } else {
      waterStatus = 'Normal';
      waterDescription = 'Bak air / Mist Maker';
    }

    final waterLevelTelemetry = WaterLevelTelemetry(
      slaveKey: slaveKey,
      percentage: isWaterAvailable ? s.waterLevel : 0,
      status: waterStatus,
      description: waterDescription,
      isOffline: !isOnline,
      isAvailable: isWaterAvailable,
    );

    final bool tempValid = hasData && (s.hasSuhu1 || s.hasSuhu2);
    final bool humValid = hasData && (s.hasKelembaban1 || s.hasKelembaban2);
    final bool lightValid = hasData && s.hasLight;
    final bool soilValid = hasData && s.hasSoilMoisture;

    return ChamberTelemetry(
      slaveKey: slaveKey,
      isOffline: !isOnline,
      temperature: tempValid ? s.suhuAverage : 0.0,
      sensor1Temperature: tempValid ? s.suhu1 : 0.0,
      sensor2Temperature: (hasData && s.hasSuhu2) ? s.suhu2 : 0.0,
      temperatureStatus: tempValid ? defaultStatus : (hasData ? 'Sensor Error' : defaultStatus),
      humidity: humValid ? s.kelembabanAverage.round() : 0,
      humidityExact: humValid && slave.schemaVersion >= 2 ? s.kelembabanAverage : null,
      sensor1Humidity: humValid ? s.kelembaban1.round() : 0,
      sensor2Humidity: (hasData && s.hasKelembaban2) ? s.kelembaban2.round() : 0,
      humidityStatus: humValid ? defaultStatus : (hasData ? 'Sensor Error' : defaultStatus),
      lightLux: lightValid ? s.cahaya : 0,
      ambientLightLux: lightValid ? s.cahaya : 0,
      lightStatus: lightValid ? defaultStatus : (hasData ? 'Sensor Error' : defaultStatus),
      waterLevel: waterLevelTelemetry,
      lightLuxExact: lightValid ? s.lightLux : null,
      soilMoistureRaw: soilValid ? s.soilMoistureRaw : null,
      soilMoisturePercent: soilValid ? s.soilMoisturePercent : null,
      hasTemperature: tempValid,
      hasHumidity: humValid,
      hasLight: lightValid,
      hasSoilMoisture: soilValid,
      aht20Valid: s.validity?.aht20,
      bh1750Valid: s.validity?.bh1750,
      soilValid: s.validity?.soilMoisture,
      controllerMode: slave.controller?.mode,
      controllerState: slave.controller?.state,
      safetyOverride: slave.controller?.safetyOverride ?? false,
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
