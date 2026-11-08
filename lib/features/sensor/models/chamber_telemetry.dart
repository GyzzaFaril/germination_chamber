import 'water_level_telemetry.dart';

/// Model agregat domain untuk seluruh telemetri real-time utama sebuah chamber/slave.
/// Merepresentasikan nilai pembacaan sensor Temperature, Humidity, Light, dan Water Level.
class ChamberTelemetry {
  final String slaveKey;
  final bool isOffline;

  // Temperature
  final double temperature;
  final double sensor1Temperature;
  final double sensor2Temperature;
  final String temperatureStatus;

  // Humidity
  final int humidity;
  final int sensor1Humidity;
  final int sensor2Humidity;
  final String humidityStatus;

  // Light
  final int lightLux; // Intensitas lux untuk pembacaan monitoring (misal 7420 / 6850 / 0)
  final int ambientLightLux; // Intensitas lux untuk kartu dashboard (misal 420 / 380 / 0)
  final String lightStatus;

  // Water Level
  final WaterLevelTelemetry waterLevel;

  const ChamberTelemetry({
    required this.slaveKey,
    required this.isOffline,
    required this.temperature,
    required this.sensor1Temperature,
    required this.sensor2Temperature,
    required this.temperatureStatus,
    required this.humidity,
    required this.sensor1Humidity,
    required this.sensor2Humidity,
    required this.humidityStatus,
    required this.lightLux,
    required this.ambientLightLux,
    required this.lightStatus,
    required this.waterLevel,
  });

  /// Kompatibilitas alias jika ada pemanggil lama
  String get deviceId => slaveKey;

  /// Representasi string suhu untuk UI (contoh: "28.1" atau "--")
  String get temperatureDisplay =>
      (temperature == 0.0 && humidity == 0) ? '--' : temperature.toStringAsFixed(1);

  /// Representasi string kelembapan untuk UI (contoh: "83" atau "--")
  String get humidityDisplay =>
      (temperature == 0.0 && humidity == 0) ? '--' : '$humidity';

  /// Representasi string cahaya untuk UI monitoring (contoh: "7420" atau "--")
  String get lightDisplay =>
      (lightLux == 0 && temperature == 0.0) ? '--' : '$lightLux';

  /// Representasi string cahaya untuk UI dashboard (contoh: "420" atau "--")
  String get ambientLightDisplay =>
      (ambientLightLux == 0 && temperature == 0.0) ? '--' : '$ambientLightLux';

  /// Representasi string persentase water level untuk UI (contoh: "80 %" atau "-- %")
  String get waterLevelDisplay =>
      waterLevel.percentage == 0 && temperature == 0.0 ? '-- %' : waterLevel.percentageDisplay;
}
