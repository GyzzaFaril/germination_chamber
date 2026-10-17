import '../datasources/telemetry_data_source.dart';
import '../models/chamber_telemetry.dart';
import '../models/water_level_telemetry.dart';
import 'telemetry_repository.dart';

/// Implementasi konkret dari [TelemetryRepository].
/// Menerima [TelemetryDataSource] melalui constructor injection.
class TelemetryRepositoryImpl implements TelemetryRepository {
  final TelemetryDataSource dataSource;

  const TelemetryRepositoryImpl({required this.dataSource});

  @override
  ChamberTelemetry getTelemetryForSlave(String slaveKey) {
    return dataSource.getTelemetryForSlave(slaveKey);
  }

  @override
  WaterLevelTelemetry getWaterLevelForSlave(String slaveKey) {
    return dataSource.getWaterLevelForSlave(slaveKey);
  }

  @override
  ChamberTelemetry getTelemetryForDevice(String deviceId) {
    return dataSource.getTelemetryForSlave(deviceId);
  }

  @override
  WaterLevelTelemetry getWaterLevelForDevice(String deviceId) {
    return dataSource.getWaterLevelForSlave(deviceId);
  }
}
