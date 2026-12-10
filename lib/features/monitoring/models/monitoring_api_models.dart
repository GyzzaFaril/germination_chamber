import 'monitoring_data.dart';

/// DTO untuk telemetri sensor terbaru per chamber dari GET /api/chambers/:slaveKey/telemetry/latest
/// Mempertahankan `null` dari SQL apa adanya tanpa mengonversi `NULL` menjadi `0`.
class LatestTelemetryDto {
  final String slaveKey;
  final double? suhu1;
  final double? suhu2;
  final double? suhuAvg;
  final double? kelembaban1;
  final double? kelembaban2;
  final double? kelembabanAvg;
  final int? cahayaRawClear;
  final int? waterLevel;
  // Schema v2 hardware fields
  final double? lightLux;
  final int? soilMoistureRaw;
  final double? soilMoisturePercent;
  final bool? aht20Valid;
  final bool? bh1750Valid;
  final bool? soilValid;
  final int? schemaVersion;
  final DateTime recordedAt;

  const LatestTelemetryDto({
    required this.slaveKey,
    this.suhu1,
    this.suhu2,
    this.suhuAvg,
    this.kelembaban1,
    this.kelembaban2,
    this.kelembabanAvg,
    this.cahayaRawClear,
    this.waterLevel,
    this.lightLux,
    this.soilMoistureRaw,
    this.soilMoisturePercent,
    this.aht20Valid,
    this.bh1750Valid,
    this.soilValid,
    this.schemaVersion,
    required this.recordedAt,
  });

  factory LatestTelemetryDto.fromJson(Map<String, dynamic> json) {
    return LatestTelemetryDto(
      slaveKey: json['slaveKey'] as String? ?? '',
      suhu1: (json['suhu1'] as num?)?.toDouble(),
      suhu2: (json['suhu2'] as num?)?.toDouble(),
      suhuAvg: (json['suhuAvg'] as num?)?.toDouble(),
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble(),
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble(),
      kelembabanAvg: (json['kelembabanAvg'] as num?)?.toDouble(),
      cahayaRawClear: (json['cahayaRawClear'] as num?)?.toInt(),
      waterLevel: (json['waterLevel'] as num?)?.toInt(),
      lightLux: (json['lightLux'] as num?)?.toDouble(),
      soilMoistureRaw: (json['soilMoistureRaw'] as num?)?.toInt(),
      soilMoisturePercent: (json['soilMoisturePercent'] as num?)?.toDouble(),
      aht20Valid: json['aht20Valid'] as bool?,
      bh1750Valid: json['bh1750Valid'] as bool?,
      soilValid: json['soilValid'] as bool?,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt(),
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'slaveKey': slaveKey,
        'suhu1': suhu1,
        'suhu2': suhu2,
        'suhuAvg': suhuAvg,
        'kelembaban1': kelembaban1,
        'kelembaban2': kelembaban2,
        'kelembabanAvg': kelembabanAvg,
        'cahayaRawClear': cahayaRawClear,
        'lightLux': lightLux,
        'soilMoistureRaw': soilMoistureRaw,
        'soilMoisturePercent': soilMoisturePercent,
        'waterLevel': waterLevel,
        'recordedAt': recordedAt.toIso8601String(),
      };
}

/// DTO untuk satu titik histori telemetri (downsampled bucket)
/// Mempertahankan `null` untuk sensor yang tidak memiliki pembacaan valid pada bucket waktu tersebut.
class TelemetryPointDto {
  final DateTime timestamp;
  final double? suhu1;
  final double? suhu2;
  final double? suhuAvg;
  final double? kelembaban1;
  final double? kelembaban2;
  final double? kelembabanAvg;
  final int? cahayaRawClear;
  final double? lightLux;
  final int? soilMoistureRaw;
  final int? waterLevel;
  final int sampleCount;

  const TelemetryPointDto({
    required this.timestamp,
    this.suhu1,
    this.suhu2,
    this.suhuAvg,
    this.kelembaban1,
    this.kelembaban2,
    this.kelembabanAvg,
    this.cahayaRawClear,
    this.lightLux,
    this.soilMoistureRaw,
    this.waterLevel,
    required this.sampleCount,
  });

  factory TelemetryPointDto.fromJson(Map<String, dynamic> json) {
    return TelemetryPointDto(
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      suhu1: (json['suhu1'] as num?)?.toDouble(),
      suhu2: (json['suhu2'] as num?)?.toDouble(),
      suhuAvg: (json['suhuAvg'] as num?)?.toDouble(),
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble(),
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble(),
      kelembabanAvg: (json['kelembabanAvg'] as num?)?.toDouble(),
      cahayaRawClear: (json['cahayaRawClear'] as num?)?.toInt(),
      lightLux: (json['lightLux'] as num?)?.toDouble(),
      soilMoistureRaw: (json['soilMoistureRaw'] as num?)?.toInt(),
      waterLevel: (json['waterLevel'] as num?)?.toInt(),
      sampleCount: (json['sampleCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Mengonversi ke TelemetryPoint yang digunakan oleh TelemetryLineChart
  TelemetryPoint toTelemetryPoint({String? period}) {
    final hour = timestamp.hour.toString().padLeft(2, '0');
    final minute = timestamp.minute.toString().padLeft(2, '0');

    String label;
    if (period == '7D' || period == '7d') {
      final day = timestamp.day.toString().padLeft(2, '0');
      label = '$day $hour:$minute';
    } else {
      label = '$hour:$minute';
    }

    return TelemetryPoint(
      timeLabel: label,
      temperature: suhuAvg ?? suhu1,
      humidity: kelembabanAvg ?? kelembaban1,
      light: lightLux ?? cahayaRawClear?.toDouble(),
      waterLevel: waterLevel?.toDouble(),
      soilMoistureRaw: soilMoistureRaw,
    );
  }
}

/// DTO respon histori telemetri dari GET /api/chambers/:slaveKey/telemetry/history
class TelemetryHistoryResponse {
  final String slaveKey;
  final String range;
  final int bucketSeconds;
  final int count;
  final List<TelemetryPointDto> data;

  const TelemetryHistoryResponse({
    required this.slaveKey,
    required this.range,
    required this.bucketSeconds,
    required this.count,
    required this.data,
  });

  factory TelemetryHistoryResponse.fromJson(Map<String, dynamic> json) {
    final list = json['data'] as List<dynamic>? ?? [];
    return TelemetryHistoryResponse(
      slaveKey: json['slaveKey'] as String? ?? '',
      range: json['range'] as String? ?? '24h',
      bucketSeconds: (json['bucketSeconds'] as num?)?.toInt() ?? 900,
      count: (json['count'] as num?)?.toInt() ?? list.length,
      data: list
          .whereType<Map<String, dynamic>>()
          .map(TelemetryPointDto.fromJson)
          .toList(),
    );
  }
}

/// DTO untuk satu baris pembacaan mentah dari GET /api/chambers/:slaveKey/telemetry/readings
class TelemetryReadingRowDto {
  final int id;
  final String slaveKey;
  final double suhu1;
  final double suhu2;
  final double suhuAvg;
  final double kelembaban1;
  final double kelembaban2;
  final double kelembabanAvg;
  final int cahayaRawClear;
  final int waterLevel;
  final double? lightLux;
  final int? soilMoistureRaw;
  final double? soilMoisturePercent;
  final bool? aht20Valid;
  final bool? bh1750Valid;
  final bool? soilValid;
  final int? schemaVersion;
  final bool hasTemp;
  final bool hasHum;
  final bool hasLight;
  final DateTime recordedAt;

  const TelemetryReadingRowDto({
    required this.id,
    required this.slaveKey,
    required this.suhu1,
    required this.suhu2,
    required this.suhuAvg,
    required this.kelembaban1,
    required this.kelembaban2,
    required this.kelembabanAvg,
    required this.cahayaRawClear,
    required this.waterLevel,
    this.lightLux,
    this.soilMoistureRaw,
    this.soilMoisturePercent,
    this.aht20Valid,
    this.bh1750Valid,
    this.soilValid,
    this.schemaVersion,
    this.hasTemp = true,
    this.hasHum = true,
    this.hasLight = true,
    required this.recordedAt,
  });

  factory TelemetryReadingRowDto.fromJson(Map<String, dynamic> json) {
    final suhuAvgNum = json['suhuAvg'] as num?;
    final humAvgNum = json['kelembabanAvg'] as num?;
    final lightLuxNum = json['lightLux'] as num?;
    final clearNum = json['cahayaRawClear'] as num?;
    final aht20Valid = json['aht20Valid'] as bool?;
    final bh1750Valid = json['bh1750Valid'] as bool?;

    return TelemetryReadingRowDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      slaveKey: json['slaveKey'] as String? ?? '',
      suhu1: (json['suhu1'] as num?)?.toDouble() ?? 0.0,
      suhu2: (json['suhu2'] as num?)?.toDouble() ?? 0.0,
      suhuAvg: suhuAvgNum?.toDouble() ?? 0.0,
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble() ?? 0.0,
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble() ?? 0.0,
      kelembabanAvg: humAvgNum?.toDouble() ?? 0.0,
      cahayaRawClear: clearNum?.toInt() ?? 0,
      waterLevel: (json['waterLevel'] as num?)?.toInt() ?? 0,
      lightLux: lightLuxNum?.toDouble(),
      soilMoistureRaw: (json['soilMoistureRaw'] as num?)?.toInt(),
      soilMoisturePercent: (json['soilMoisturePercent'] as num?)?.toDouble(),
      aht20Valid: aht20Valid,
      bh1750Valid: bh1750Valid,
      soilValid: json['soilValid'] as bool?,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt(),
      hasTemp: suhuAvgNum != null && (aht20Valid ?? true),
      hasHum: humAvgNum != null && (aht20Valid ?? true),
      hasLight: (lightLuxNum != null || clearNum != null) && (bh1750Valid ?? true),
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }

  /// Mengonversi ke SensorReadingRow untuk DataTable LatestReadingsTableCard (v2)
  SensorReadingRow toSensorReadingRow() {
    final hour = recordedAt.hour.toString().padLeft(2, '0');
    final minute = recordedAt.minute.toString().padLeft(2, '0');
    final second = recordedAt.second.toString().padLeft(2, '0');

    final tempText = hasTemp ? suhuAvg.toStringAsFixed(1) : '--';
    final humText = hasHum
        ? (schemaVersion == 2
            ? kelembabanAvg.toStringAsFixed(1)
            : kelembabanAvg.round().toString())
        : '--';
    final lightText = !hasLight
        ? '--'
        : (lightLux != null
            ? (lightLux! < 100
                ? lightLux!.toStringAsFixed(2)
                : lightLux!.toStringAsFixed(1))
            : cahayaRawClear.toString());

    String soilText = '--';
    if (soilMoistureRaw != null && (soilValid ?? true)) {
      soilText = soilMoisturePercent != null
          ? '$soilMoistureRaw (${soilMoisturePercent!.toStringAsFixed(1)}%)'
          : '$soilMoistureRaw (Uncalibrated)';
    }

    return SensorReadingRow(
      time: '$hour:$minute:$second',
      temperature: tempText,
      humidity: humText,
      light: lightText,
      waterLevel: waterLevel.toString(),
      soilMoisture: soilText,
    );
  }
}

/// DTO untuk data spektral terbaru dari GET /api/chambers/:slaveKey/spectral/latest
class LatestSpectralDto {
  final String slaveKey;
  final int f1_415nm;
  final int f2_445nm;
  final int f3_480nm;
  final int f4_515nm;
  final int f5_555nm;
  final int f6_590nm;
  final int f7_630nm;
  final int f8_680nm;
  final int clearChannel;
  final int nirChannel;
  final DateTime recordedAt;

  const LatestSpectralDto({
    required this.slaveKey,
    required this.f1_415nm,
    required this.f2_445nm,
    required this.f3_480nm,
    required this.f4_515nm,
    required this.f5_555nm,
    required this.f6_590nm,
    required this.f7_630nm,
    required this.f8_680nm,
    required this.clearChannel,
    required this.nirChannel,
    required this.recordedAt,
  });

  factory LatestSpectralDto.fromJson(Map<String, dynamic> json) {
    return LatestSpectralDto(
      slaveKey: json['slaveKey'] as String? ?? '',
      f1_415nm: (json['f1_415nm'] as num?)?.toInt() ?? 0,
      f2_445nm: (json['f2_445nm'] as num?)?.toInt() ?? 0,
      f3_480nm: (json['f3_480nm'] as num?)?.toInt() ?? 0,
      f4_515nm: (json['f4_515nm'] as num?)?.toInt() ?? 0,
      f5_555nm: (json['f5_555nm'] as num?)?.toInt() ?? 0,
      f6_590nm: (json['f6_590nm'] as num?)?.toInt() ?? 0,
      f7_630nm: (json['f7_630nm'] as num?)?.toInt() ?? 0,
      f8_680nm: (json['f8_680nm'] as num?)?.toInt() ?? 0,
      clearChannel: (json['clearChannel'] as num?)?.toInt() ?? 0,
      nirChannel: (json['nirChannel'] as num?)?.toInt() ?? 0,
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

/// DTO untuk satu titik bucket histori spektral
class SpectralPointDto {
  final DateTime timestamp;
  final int f1_415nm;
  final int f2_445nm;
  final int f3_480nm;
  final int f4_515nm;
  final int f5_555nm;
  final int f6_590nm;
  final int f7_630nm;
  final int f8_680nm;
  final int clearChannel;
  final int nirChannel;
  final int sampleCount;

  const SpectralPointDto({
    required this.timestamp,
    required this.f1_415nm,
    required this.f2_445nm,
    required this.f3_480nm,
    required this.f4_515nm,
    required this.f5_555nm,
    required this.f6_590nm,
    required this.f7_630nm,
    required this.f8_680nm,
    required this.clearChannel,
    required this.nirChannel,
    required this.sampleCount,
  });

  factory SpectralPointDto.fromJson(Map<String, dynamic> json) {
    return SpectralPointDto(
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      f1_415nm: (json['f1_415nm'] as num?)?.toInt() ?? 0,
      f2_445nm: (json['f2_445nm'] as num?)?.toInt() ?? 0,
      f3_480nm: (json['f3_480nm'] as num?)?.toInt() ?? 0,
      f4_515nm: (json['f4_515nm'] as num?)?.toInt() ?? 0,
      f5_555nm: (json['f5_555nm'] as num?)?.toInt() ?? 0,
      f6_590nm: (json['f6_590nm'] as num?)?.toInt() ?? 0,
      f7_630nm: (json['f7_630nm'] as num?)?.toInt() ?? 0,
      f8_680nm: (json['f8_680nm'] as num?)?.toInt() ?? 0,
      clearChannel: (json['clearChannel'] as num?)?.toInt() ?? 0,
      nirChannel: (json['nirChannel'] as num?)?.toInt() ?? 0,
      sampleCount: (json['sampleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// DTO respon histori spektral dari GET /api/chambers/:slaveKey/spectral/history
class SpectralHistoryResponse {
  final String slaveKey;
  final String range;
  final int bucketSeconds;
  final int count;
  final List<SpectralPointDto> data;

  const SpectralHistoryResponse({
    required this.slaveKey,
    required this.range,
    required this.bucketSeconds,
    required this.count,
    required this.data,
  });

  factory SpectralHistoryResponse.fromJson(Map<String, dynamic> json) {
    final list = json['data'] as List<dynamic>? ?? [];
    return SpectralHistoryResponse(
      slaveKey: json['slaveKey'] as String? ?? '',
      range: json['range'] as String? ?? '24h',
      bucketSeconds: (json['bucketSeconds'] as num?)?.toInt() ?? 900,
      count: (json['count'] as num?)?.toInt() ?? list.length,
      data: list
          .whereType<Map<String, dynamic>>()
          .map(SpectralPointDto.fromJson)
          .toList(),
    );
  }
}
