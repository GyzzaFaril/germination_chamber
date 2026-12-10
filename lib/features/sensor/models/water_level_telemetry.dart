/// Model telemetri data Water Level yang ter-scope per slave
class WaterLevelTelemetry {
  final String slaveKey;
  final int percentage;
  final String status;
  final String description;
  final bool isOffline;
  final bool isAvailable;

  const WaterLevelTelemetry({
    required this.slaveKey,
    required this.percentage,
    required this.status,
    required this.description,
    this.isOffline = false,
    this.isAvailable = true,
  });

  /// Kompatibilitas alias jika ada pemanggil lama
  String get deviceId => slaveKey;

  /// Apakah kondisi air berada di bawah ambang batas aman (misal <= 20%).
  /// Hanya aktif jika sensor terpasang dan online.
  bool get isLowWater => isAvailable && !isOffline && percentage <= 20;

  /// Representasi persentase untuk UI (contoh: "80 %" atau "-- %")
  String get percentageDisplay => (!isAvailable || isOffline) ? '-- %' : '$percentage %';

  /// Representasi angka murni untuk kartu sensor dan tabel (contoh: "80" atau "--")
  String get valueString => (!isAvailable || isOffline) ? '--' : '$percentage';
}
