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

  // Schema v2 hardware fields (AHT20/BH1750/Soil V1.2 + Controller/Safety)
  final double? humidityExact;
  final double? lightLuxExact;
  final int? soilMoistureRaw;
  final double? soilMoisturePercent;
  final bool hasTemperature;
  final bool hasHumidity;
  final bool hasLight;
  final bool hasSoilMoisture;
  final bool? aht20Valid;
  final bool? bh1750Valid;
  final bool? soilValid;
  final String? controllerMode;
  final String? controllerState;
  final bool safetyOverride;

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
    this.humidityExact,
    this.lightLuxExact,
    this.soilMoistureRaw,
    this.soilMoisturePercent,
    this.hasTemperature = true,
    this.hasHumidity = true,
    this.hasLight = true,
    this.hasSoilMoisture = false,
    this.aht20Valid,
    this.bh1750Valid,
    this.soilValid,
    this.controllerMode,
    this.controllerState,
    this.safetyOverride = false,
  });

  /// Kompatibilitas alias jika ada pemanggil lama
  String get deviceId => slaveKey;

  /// Representasi string suhu untuk UI (contoh: "25.3", "0.0", atau "--" bila tidak valid/tersedia)
  String get temperatureDisplay =>
      !hasTemperature ? '--' : temperature.toStringAsFixed(1);

  /// Representasi string kelembapan untuk UI (contoh: "97.8", "0.0", "83", atau "--")
  String get humidityDisplay {
    if (!hasHumidity) {
      return '--';
    }
    if (humidityExact != null) return humidityExact!.toStringAsFixed(1);
    return '$humidity';
  }

  /// Representasi string cahaya untuk UI monitoring (contoh: "3.33", "0.00", "350.0", atau "--")
  String get lightDisplay {
    if (!hasLight) return '--';
    if (lightLuxExact != null) {
      return lightLuxExact! < 100
          ? lightLuxExact!.toStringAsFixed(2)
          : lightLuxExact!.toStringAsFixed(1);
    }
    return '$lightLux';
  }

  /// Representasi string cahaya untuk UI dashboard
  String get ambientLightDisplay {
    if (!hasLight) return '--';
    if (lightLuxExact != null) {
      return lightLuxExact! < 100
          ? lightLuxExact!.toStringAsFixed(2)
          : lightLuxExact!.toStringAsFixed(1);
    }
    return '$ambientLightLux';
  }

  /// Representasi string soil moisture raw ADC
  String get soilMoistureRawDisplay =>
      (hasSoilMoisture && soilMoistureRaw != null) ? '$soilMoistureRaw' : '--';

  /// Representasi string soil moisture percentage (atau 'Uncalibrated' / '--')
  String get soilMoisturePercentDisplay {
    if (!hasSoilMoisture) return '--';
    if (soilMoisturePercent == null) return 'Uncalibrated';
    return '${soilMoisturePercent!.toStringAsFixed(1)} %';
  }

  /// Representasi string persentase water level untuk UI (contoh: "80 %" atau "-- %")
  String get waterLevelDisplay =>
      !waterLevel.isAvailable ? '-- %' : waterLevel.percentageDisplay;
}
