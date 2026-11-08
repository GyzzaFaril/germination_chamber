import '../datasources/mock_telemetry_data_source.dart';
import '../../mqtt/datasources/mqtt_telemetry_data_source.dart';
import '../models/chamber_telemetry.dart';
import '../models/water_level_telemetry.dart';
import '../repositories/telemetry_repository.dart';
import '../repositories/telemetry_repository_impl.dart';

/// Facade untuk data telemetri sensor ter-scope per slaveKey.
/// Bertindak sebagai jembatan antara consumer (UI & Service) dengan [TelemetryRepository].
class TelemetryService {
  TelemetryService._();

  static TelemetryRepository _repository = const TelemetryRepositoryImpl(
    dataSource: MockTelemetryDataSource(),
  );

  /// Getter instance [TelemetryRepository] aktif
  static TelemetryRepository get repository => _repository;

  /// Mengizinkan override repository untuk pengujian atau konfigurasi
  static void setRepository(TelemetryRepository repository) {
    _repository = repository;
  }

  /// Mengarahkan TelemetryService untuk membaca data dari MqttTelemetryDataSource
  static void useMqttDataSource([MqttTelemetryDataSource? dataSource]) {
    _repository = TelemetryRepositoryImpl(
      dataSource: dataSource ?? MqttTelemetryDataSource(),
    );
  }

  /// Mengembalikan konfigurasi ke default [MockTelemetryDataSource]
  static void resetToDefault() {
    _repository = const TelemetryRepositoryImpl(
      dataSource: MockTelemetryDataSource(),
    );
  }

  /// Memeriksa apakah data source saat ini adalah MockTelemetryDataSource
  static bool get isMockDataSource {
    final repo = _repository;
    return repo is TelemetryRepositoryImpl &&
        repo.dataSource is MockTelemetryDataSource;
  }

  /// Mengambil data telemetri lengkap (Temperature, Humidity, Light, Water Level) per slaveKey
  static ChamberTelemetry getTelemetryForSlave(String slaveKey) {
    return _repository.getTelemetryForSlave(slaveKey);
  }

  /// Mengambil data Water Level spesifik per slaveKey
  static WaterLevelTelemetry getWaterLevelForSlave(String slaveKey) {
    return _repository.getWaterLevelForSlave(slaveKey);
  }

  /// Kompatibilitas alias untuk pemanggil lama
  static ChamberTelemetry getTelemetryForDevice(String deviceId) {
    return getTelemetryForSlave(deviceId);
  }

  /// Kompatibilitas alias untuk pemanggil lama
  static WaterLevelTelemetry getWaterLevelForDevice(String deviceId) {
    return getWaterLevelForSlave(deviceId);
  }
}
