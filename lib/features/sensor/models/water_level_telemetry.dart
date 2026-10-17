/// Model telemetri data Water Level yang ter-scope per slave
class WaterLevelTelemetry {
  final String slaveKey;
  final int percentage;
  final String status;
  final String description;
  final bool isOffline;

  const WaterLevelTelemetry({
    required this.slaveKey,
    required this.percentage,
    required this.status,
    required this.description,
    this.isOffline = false,
  });

  /// Kompatibilitas alias jika ada pemanggil lama
  String get deviceId => slaveKey;

  /// Representasi persentase untuk UI (contoh: "80 %" atau "-- %")
  String get percentageDisplay => isOffline ? '-- %' : '$percentage %';

  /// Representasi angka murni untuk kartu sensor dan tabel (contoh: "80" atau "--")
  String get valueString => isOffline ? '--' : '$percentage';
}
