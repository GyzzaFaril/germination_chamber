import '../models/chamber_telemetry.dart';
import '../models/water_level_telemetry.dart';
import 'telemetry_data_source.dart';

/// Implementasi mock untuk TelemetryDataSource.
/// Menyediakan mock data telemetri lengkap per slave:
/// - slave1: Temp 28.1°C (S1: 27.8, S2: 28.3), Humidity 83% (S1: 85, S2: 82), Light 7420 / 420 Lux, Water 80%
/// - slave2: Temp 27.8°C (S1: 27.5, S2: 28.0), Humidity 81% (S1: 82, S2: 80), Light 6850 / 380 Lux, Water 75%
/// - slave3: Mock Offline (-- / 0)
/// - slave dinamis baru: nilai default aktif (Temp 26.5°C, Humidity 80%, Light 7000, Water 80%)
class MockTelemetryDataSource implements TelemetryDataSource {
  const MockTelemetryDataSource();

  static String _normalizeKey(String key) {
    if (key == 'chamber-a') return 'slave1';
    if (key == 'chamber-b') return 'slave2';
    if (key == 'chamber-c') return 'slave3';
    return key;
  }

  @override
  ChamberTelemetry getTelemetryForSlave(String slaveKey) {
    final effectiveKey = _normalizeKey(slaveKey);
    switch (effectiveKey) {
      case 'slave2':
        return ChamberTelemetry(
          slaveKey: slaveKey,
          isOffline: false,
          temperature: 27.8,
          sensor1Temperature: 27.5,
          sensor2Temperature: 28.0,
          temperatureStatus: 'Within range',
          humidity: 81,
          sensor1Humidity: 82,
          sensor2Humidity: 80,
          humidityStatus: 'Within range',
          lightLux: 6850,
          ambientLightLux: 380,
          lightStatus: 'Within range',
          waterLevel: WaterLevelTelemetry(
            slaveKey: slaveKey,
            percentage: 75,
            status: 'Normal',
            description: 'Bak air / Mist Maker',
            isOffline: false,
          ),
        );

      case 'slave3':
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

      case 'slave1':
        return ChamberTelemetry(
          slaveKey: slaveKey,
          isOffline: false,
          temperature: 28.1,
          sensor1Temperature: 27.8,
          sensor2Temperature: 28.3,
          temperatureStatus: 'Within range',
          humidity: 83,
          sensor1Humidity: 85,
          sensor2Humidity: 82,
          humidityStatus: 'Within range',
          lightLux: 7420,
          ambientLightLux: 420,
          lightStatus: 'Within range',
          waterLevel: WaterLevelTelemetry(
            slaveKey: slaveKey,
            percentage: 80,
            status: 'Normal',
            description: 'Bak air / Mist Maker',
            isOffline: false,
          ),
        );

      default:
        // Dynamic fallback untuk slave tambahan baru yang dibuat user
        return ChamberTelemetry(
          slaveKey: slaveKey,
          isOffline: false,
          temperature: 26.5,
          sensor1Temperature: 26.2,
          sensor2Temperature: 26.8,
          temperatureStatus: 'Within range',
          humidity: 80,
          sensor1Humidity: 80,
          sensor2Humidity: 80,
          humidityStatus: 'Within range',
          lightLux: 7000,
          ambientLightLux: 400,
          lightStatus: 'Within range',
          waterLevel: WaterLevelTelemetry(
            slaveKey: slaveKey,
            percentage: 80,
            status: 'Normal',
            description: 'Bak air / Mist Maker',
            isOffline: false,
          ),
        );
    }
  }

  @override
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey) {
    return getTelemetryForSlave(slaveKey).waterLevel;
  }

  @override
  ChamberTelemetry getTelemetryForDevice(String deviceId) {
    return getTelemetryForSlave(deviceId);
  }

  @override
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) {
    return getWaterLevelForSlave(deviceId);
  }
}
