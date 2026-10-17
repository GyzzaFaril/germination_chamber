import '../models/chamber_telemetry.dart';
import '../models/water_level_telemetry.dart';

/// Contract / Interface untuk data source telemetri.
/// Bertanggung jawab menyediakan data mentah telemetri dari sumber data (mock, API, DB, dll).
abstract class TelemetryDataSource {
  /// Mengambil seluruh data telemetri real-time (Temperature, Humidity, Light, Water Level) untuk [slaveKey].
  ChamberTelemetry getTelemetryForSlave(String slaveKey);

  /// Mengambil data Water Level berdasarkan [slaveKey] (metode spesifik).
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey);

  /// Kompatibilitas alias untuk pemanggil lama
  ChamberTelemetry getTelemetryForDevice(String deviceId) =>
      getTelemetryForSlave(deviceId);
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) =>
      getWaterLevelForSlave(deviceId);
}
