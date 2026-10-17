import '../models/chamber_telemetry.dart';
import '../models/water_level_telemetry.dart';

/// Contract / Interface untuk repository telemetri.
/// Berperan sebagai abstraksi domain untuk mengakses data telemetri,
/// memisahkan business logic / UI dari detail sumber data (DataSource).
abstract class TelemetryRepository {
  /// Mengambil seluruh data telemetri real-time untuk [slaveKey].
  ChamberTelemetry getTelemetryForSlave(String slaveKey);

  /// Mengambil data Water Level spesifik untuk [slaveKey].
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey);

  /// Kompatibilitas alias untuk pemanggil lama
  ChamberTelemetry getTelemetryForDevice(String deviceId) =>
      getTelemetryForSlave(deviceId);
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) =>
      getWaterLevelForSlave(deviceId);
}
