import 'monitoring_data.dart';

/// DTO untuk telemetri sensor terbaru per chamber dari GET /api/chambers/:slaveKey/telemetry/latest
class LatestTelemetryDto {
  final String slaveKey;
  final double suhu1;
  final double suhu2;
  final double suhuAvg;
  final double kelembaban1;
  final double kelembaban2;
  final double kelembabanAvg;
  final int cahayaRawClear;
  final int waterLevel;
  final DateTime recordedAt;

  const LatestTelemetryDto({
    required this.slaveKey,
    required this.suhu1,
    required this.suhu2,
    required this.suhuAvg,
    required this.kelembaban1,
    required this.kelembaban2,
    required this.kelembabanAvg,
    required this.cahayaRawClear,
    required this.waterLevel,
    required this.recordedAt,
  });

  factory LatestTelemetryDto.fromJson(Map<String, dynamic> json) {
    return LatestTelemetryDto(
      slaveKey: json['slaveKey'] as String? ?? '',
      suhu1: (json['suhu1'] as num?)?.toDouble() ?? 0.0,
      suhu2: (json['suhu2'] as num?)?.toDouble() ?? 0.0,
      suhuAvg: (json['suhuAvg'] as num?)?.toDouble() ?? 0.0,
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble() ?? 0.0,
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble() ?? 0.0,
      kelembabanAvg: (json['kelembabanAvg'] as num?)?.toDouble() ?? 0.0,
      cahayaRawClear: (json['cahayaRawClear'] as num?)?.toInt() ?? 0,
      waterLevel: (json['waterLevel'] as num?)?.toInt() ?? 0,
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
        'waterLevel': waterLevel,
        'recordedAt': recordedAt.toIso8601String(),
      };
}

/// DTO untuk satu titik histori telemetri (downsampled bucket)
class TelemetryPointDto {
  final DateTime timestamp;
  final double suhu1;
  final double suhu2;
  final double suhuAvg;
  final double kelembaban1;
  final double kelembaban2;
  final double kelembabanAvg;
  final int cahayaRawClear;
  final int waterLevel;
  final int sampleCount;

  const TelemetryPointDto({
    required this.timestamp,
    required this.suhu1,
    required this.suhu2,
    required this.suhuAvg,
    required this.kelembaban1,
    required this.kelembaban2,
    required this.kelembabanAvg,
    required this.cahayaRawClear,
    required this.waterLevel,
    required this.sampleCount,
  });

  factory TelemetryPointDto.fromJson(Map<String, dynamic> json) {
    return TelemetryPointDto(
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      suhu1: (json['suhu1'] as num?)?.toDouble() ?? 0.0,
      suhu2: (json['suhu2'] as num?)?.toDouble() ?? 0.0,
      suhuAvg: (json['suhuAvg'] as num?)?.toDouble() ?? 0.0,
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble() ?? 0.0,
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble() ?? 0.0,
      kelembabanAvg: (json['kelembabanAvg'] as num?)?.toDouble() ?? 0.0,
      cahayaRawClear: (json['cahayaRawClear'] as num?)?.toInt() ?? 0,
      waterLevel: (json['waterLevel'] as num?)?.toInt() ?? 0,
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
      temperature: suhuAvg,
      humidity: kelembabanAvg,
      light: cahayaRawClear.toDouble(),
      waterLevel: waterLevel.toDouble(),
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
    required this.recordedAt,
  });

  factory TelemetryReadingRowDto.fromJson(Map<String, dynamic> json) {
    return TelemetryReadingRowDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      slaveKey: json['slaveKey'] as String? ?? '',
      suhu1: (json['suhu1'] as num?)?.toDouble() ?? 0.0,
      suhu2: (json['suhu2'] as num?)?.toDouble() ?? 0.0,
      suhuAvg: (json['suhuAvg'] as num?)?.toDouble() ?? 0.0,
      kelembaban1: (json['kelembaban1'] as num?)?.toDouble() ?? 0.0,
      kelembaban2: (json['kelembaban2'] as num?)?.toDouble() ?? 0.0,
      kelembabanAvg: (json['kelembabanAvg'] as num?)?.toDouble() ?? 0.0,
      cahayaRawClear: (json['cahayaRawClear'] as num?)?.toInt() ?? 0,
      waterLevel: (json['waterLevel'] as num?)?.toInt() ?? 0,
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }

  /// Mengonversi ke SensorReadingRow untuk DataTable LatestReadingsTableCard
  SensorReadingRow toSensorReadingRow() {
    final hour = recordedAt.hour.toString().padLeft(2, '0');
    final minute = recordedAt.minute.toString().padLeft(2, '0');
    final second = recordedAt.second.toString().padLeft(2, '0');

    return SensorReadingRow(
      time: '$hour:$minute:$second',
      temperature: suhuAvg.toStringAsFixed(1),
      humidity: kelembabanAvg.round().toString(),
      light: cahayaRawClear.toString(),
      waterLevel: waterLevel.toString(),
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
