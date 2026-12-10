import 'chamber_item.dart';

/// Fungsi bantu validasi numerik ketat (menolak String sembarang)
double? _parseStrictDouble(dynamic val) {
  if (val == null) return null;
  if (val is num) {
    final d = val.toDouble();
    if (d.isFinite) return d;
  }
  return null;
}

int? _parseStrictInt(dynamic val) {
  if (val == null) return null;
  if (val is int) return val;
  if (val is num) return val.toInt();
  return null;
}

bool? _parseStrictBool(dynamic val) {
  if (val == null) return null;
  if (val is bool) return val;
  if (val == 1) return true;
  if (val == 0) return false;
  return null;
}

/// Data spektral cahaya untuk satu slave chamber
class SlaveLightData {
  final int clear;
  final int nir;
  final int f1_415nm;
  final int f2_445nm;
  final int f3_480nm;
  final int f4_515nm;
  final int f5_555nm;
  final int f6_590nm;
  final int f7_630nm;
  final int f8_680nm;

  const SlaveLightData({
    this.clear = 0,
    this.nir = 0,
    this.f1_415nm = 0,
    this.f2_445nm = 0,
    this.f3_480nm = 0,
    this.f4_515nm = 0,
    this.f5_555nm = 0,
    this.f6_590nm = 0,
    this.f7_630nm = 0,
    this.f8_680nm = 0,
  });

  factory SlaveLightData.fromValue(dynamic value) {
    if (value is Map<String, dynamic>) {
      return SlaveLightData(
        clear: _parseStrictInt(value['clear']) ?? 0,
        nir: _parseStrictInt(value['nir']) ?? 0,
        f1_415nm: _parseStrictInt(value['F1_415nm'] ?? value['f1_415nm']) ?? 0,
        f2_445nm: _parseStrictInt(value['F2_445nm'] ?? value['f2_445nm']) ?? 0,
        f3_480nm: _parseStrictInt(value['F3_480nm'] ?? value['f3_480nm']) ?? 0,
        f4_515nm: _parseStrictInt(value['F4_515nm'] ?? value['f4_515nm']) ?? 0,
        f5_555nm: _parseStrictInt(value['F5_555nm'] ?? value['f5_555nm']) ?? 0,
        f6_590nm: _parseStrictInt(value['F6_590nm'] ?? value['f6_590nm']) ?? 0,
        f7_630nm: _parseStrictInt(value['F7_630nm'] ?? value['f7_630nm']) ?? 0,
        f8_680nm: _parseStrictInt(value['F8_680nm'] ?? value['f8_680nm']) ?? 0,
      );
    } else if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      return SlaveLightData.fromValue(map);
    } else if (value is num) {
      return SlaveLightData(clear: value.toInt());
    }
    return const SlaveLightData();
  }

  /// Factory untuk membuat [SlaveLightData] dari Flat JSON (firmware R6.16)
  factory SlaveLightData.fromFlatJson(
    Map<String, dynamic> json, {
    SlaveLightData? existing,
  }) {
    final prev = existing ?? const SlaveLightData();

    final clearVal = _parseStrictInt(json['clear'] ?? json['cahaya']);
    final nirVal = _parseStrictInt(json['nir']);
    final f1Val = _parseStrictInt(json['F1_415nm'] ?? json['f1_415nm']);
    final f2Val = _parseStrictInt(json['F2_445nm'] ?? json['f2_445nm']);
    final f3Val = _parseStrictInt(json['F3_480nm'] ?? json['f3_480nm']);
    final f4Val = _parseStrictInt(json['F4_515nm'] ?? json['f4_515nm']);
    final f5Val = _parseStrictInt(json['F5_555nm'] ?? json['f5_555nm']);
    final f6Val = _parseStrictInt(json['F6_590nm'] ?? json['f6_590nm']);
    final f7Val = _parseStrictInt(json['F7_630nm'] ?? json['f7_630nm']);
    final f8Val = _parseStrictInt(json['F8_680nm'] ?? json['f8_680nm']);

    final hasAnySpectral = clearVal != null ||
        nirVal != null ||
        f1Val != null ||
        f2Val != null ||
        f3Val != null ||
        f4Val != null ||
        f5Val != null ||
        f6Val != null ||
        f7Val != null ||
        f8Val != null;

    if (!hasAnySpectral) {
      return prev;
    }

    return SlaveLightData(
      clear: clearVal ?? prev.clear,
      nir: nirVal ?? prev.nir,
      f1_415nm: f1Val ?? prev.f1_415nm,
      f2_445nm: f2Val ?? prev.f2_445nm,
      f3_480nm: f3Val ?? prev.f3_480nm,
      f4_515nm: f4Val ?? prev.f4_515nm,
      f5_555nm: f5Val ?? prev.f5_555nm,
      f6_590nm: f6Val ?? prev.f6_590nm,
      f7_630nm: f7Val ?? prev.f7_630nm,
      f8_680nm: f8Val ?? prev.f8_680nm,
    );
  }

  Map<String, dynamic> toJson() => {
    'clear': clear,
    'nir': nir,
    'F1_415nm': f1_415nm,
    'F2_445nm': f2_445nm,
    'F3_480nm': f3_480nm,
    'F4_515nm': f4_515nm,
    'F5_555nm': f5_555nm,
    'F6_590nm': f6_590nm,
    'F7_630nm': f7_630nm,
    'F8_680nm': f8_680nm,
  };
}

/// Status validitas sensor individual untuk Telemetry Schema v2
class SlaveSensorValidity {
  final bool aht20;
  final bool bh1750;
  final bool soilMoisture;

  const SlaveSensorValidity({
    this.aht20 = false,
    this.bh1750 = false,
    this.soilMoisture = false,
  });

  factory SlaveSensorValidity.fromJson(Map<String, dynamic> json) =>
      SlaveSensorValidity(
        aht20: _parseStrictBool(json['aht20']) ?? false,
        bh1750: _parseStrictBool(json['bh1750']) ?? false,
        soilMoisture: _parseStrictBool(json['soil_moisture']) ?? false,
      );
}

/// Status controller & safety lokal ESP32 untuk Telemetry Schema v2
class SlaveControllerStatus {
  final String mode; // 'AUTO' | 'MANUAL' | 'MIXED'
  final String state;
  final bool safetyOverride;
  final bool physicalOutputsEnabled;
  final int? mistCooldownRemainingSec;
  final int? mistOnElapsedSec;
  final String? mistMakerMode; // 'AUTO' | 'MANUAL'
  final String? ledHeaterMode; // 'AUTO' | 'MANUAL'
  final String? fanMode;       // 'AUTO' | 'MANUAL'

  const SlaveControllerStatus({
    this.mode = 'AUTO',
    this.state = 'NORMAL',
    this.safetyOverride = false,
    this.physicalOutputsEnabled = true,
    this.mistCooldownRemainingSec,
    this.mistOnElapsedSec,
    this.mistMakerMode,
    this.ledHeaterMode,
    this.fanMode,
  });

  factory SlaveControllerStatus.fromJson(Map<String, dynamic> json) {
    final modesMap = (json['actuator_modes'] as Map<String, dynamic>?);
    return SlaveControllerStatus(
      mode: (json['mode'] as String?)?.trim().toUpperCase() ?? 'AUTO',
      state: (json['state'] as String?)?.trim().toUpperCase() ?? 'NORMAL',
      safetyOverride: _parseStrictBool(json['safety_override']) ?? false,
      physicalOutputsEnabled:
          _parseStrictBool(json['physical_outputs_enabled']) ?? true,
      mistCooldownRemainingSec:
          _parseStrictInt(json['mist_cooldown_remaining_sec']),
      mistOnElapsedSec: _parseStrictInt(json['mist_on_elapsed_sec']),
      mistMakerMode: (modesMap?['mist_maker'] as String?)?.trim().toUpperCase(),
      ledHeaterMode: (modesMap?['led_heater'] as String?)?.trim().toUpperCase(),
      fanMode: (modesMap?['fan'] as String?)?.trim().toUpperCase(),
    );
  }
}

/// Data sensor untuk satu slave chamber sesuai struktur JSON (v1, Flat R6.16, dan Schema v2)
class SlaveSensorData {
  final double suhu1;
  final double suhu2;
  final double kelembaban1;
  final double kelembaban2;
  final int waterLevel;
  final SlaveLightData cahayaData;
  final double? _explicitSuhuAvg;
  final double? _explicitKelembabanAvg;
  final bool hasSuhu1;
  final bool hasSuhu2;
  final bool hasKelembaban1;
  final bool hasKelembaban2;
  final bool hasWaterLevel;
  // Schema v2 hardware fields
  final double? lightLux;
  final int? soilMoistureRaw;
  final double? soilMoisturePercent;
  final bool hasLight;
  final bool hasSoilMoisture;
  final SlaveSensorValidity? validity;

  const SlaveSensorData({
    required this.suhu1,
    required this.suhu2,
    required this.kelembaban1,
    required this.kelembaban2,
    required this.waterLevel,
    this.cahayaData = const SlaveLightData(),
    int? cahaya,
    double? explicitSuhuAvg,
    double? explicitKelembabanAvg,
    this.hasSuhu1 = true,
    this.hasSuhu2 = true,
    this.hasKelembaban1 = true,
    this.hasKelembaban2 = true,
    this.hasWaterLevel = true,
    this.lightLux,
    this.soilMoistureRaw,
    this.soilMoisturePercent,
    this.hasLight = true,
    this.hasSoilMoisture = false,
    this.validity,
  })  : _legacyCahaya = cahaya,
        _explicitSuhuAvg = explicitSuhuAvg,
        _explicitKelembabanAvg = explicitKelembabanAvg;

  final int? _legacyCahaya;

  /// Nilai cahaya utama UI berasal dari sensor.cahaya.clear
  int get cahaya => _legacyCahaya ?? cahayaData.clear;

  /// Getter turunan untuk konsumsi UI.
  /// Memprioritaskan nilai eksplisit suhu_avg jika tersedia, atau rata-rata dari sensor yang aktif.
  double get suhuAverage {
    if (_explicitSuhuAvg != null) return _explicitSuhuAvg;
    if (hasSuhu1 && hasSuhu2) return (suhu1 + suhu2) / 2.0;
    if (hasSuhu1) return suhu1;
    if (hasSuhu2) return suhu2;
    return (suhu1 + suhu2) / 2.0;
  }

  /// Getter turunan kelembaban.
  /// Memprioritaskan nilai eksplisit kelembaban_avg jika tersedia, atau rata-rata dari sensor yang aktif.
  double get kelembabanAverage {
    if (_explicitKelembabanAvg != null) return _explicitKelembabanAvg;
    if (hasKelembaban1 && hasKelembaban2) return (kelembaban1 + kelembaban2) / 2.0;
    if (hasKelembaban1) return kelembaban1;
    if (hasKelembaban2) return kelembaban2;
    return (kelembaban1 + kelembaban2) / 2.0;
  }

  SlaveSensorData copyWith({
    double? suhu1,
    double? suhu2,
    double? kelembaban1,
    double? kelembaban2,
    int? waterLevel,
    SlaveLightData? cahayaData,
    int? cahaya,
    double? explicitSuhuAvg,
    double? explicitKelembabanAvg,
    bool? hasSuhu1,
    bool? hasSuhu2,
    bool? hasKelembaban1,
    bool? hasKelembaban2,
    bool? hasWaterLevel,
    double? lightLux,
    int? soilMoistureRaw,
    double? soilMoisturePercent,
    bool? hasLight,
    bool? hasSoilMoisture,
    SlaveSensorValidity? validity,
  }) {
    return SlaveSensorData(
      suhu1: suhu1 ?? this.suhu1,
      suhu2: suhu2 ?? this.suhu2,
      kelembaban1: kelembaban1 ?? this.kelembaban1,
      kelembaban2: kelembaban2 ?? this.kelembaban2,
      waterLevel: waterLevel ?? this.waterLevel,
      cahayaData: cahayaData ?? this.cahayaData,
      cahaya: cahaya ?? _legacyCahaya,
      explicitSuhuAvg: explicitSuhuAvg ?? _explicitSuhuAvg,
      explicitKelembabanAvg: explicitKelembabanAvg ?? _explicitKelembabanAvg,
      hasSuhu1: hasSuhu1 ?? this.hasSuhu1,
      hasSuhu2: hasSuhu2 ?? this.hasSuhu2,
      hasKelembaban1: hasKelembaban1 ?? this.hasKelembaban1,
      hasKelembaban2: hasKelembaban2 ?? this.hasKelembaban2,
      hasWaterLevel: hasWaterLevel ?? this.hasWaterLevel,
      lightLux: lightLux ?? this.lightLux,
      soilMoistureRaw: soilMoistureRaw ?? this.soilMoistureRaw,
      soilMoisturePercent: soilMoisturePercent ?? this.soilMoisturePercent,
      hasLight: hasLight ?? this.hasLight,
      hasSoilMoisture: hasSoilMoisture ?? this.hasSoilMoisture,
      validity: validity ?? this.validity,
    );
  }

  Map<String, dynamic> toJson() => {
    'suhu1': suhu1,
    'suhu2': suhu2,
    'kelembaban1': kelembaban1,
    'kelembaban2': kelembaban2,
    'water_level': waterLevel,
    'cahaya': cahayaData.toJson(),
    if (_explicitSuhuAvg != null) 'suhu_avg': _explicitSuhuAvg,
    if (_explicitKelembabanAvg != null) 'kelembaban_avg': _explicitKelembabanAvg,
  };

  factory SlaveSensorData.fromJson(Map<String, dynamic> json) => SlaveSensorData(
    suhu1: _parseStrictDouble(json['suhu1']) ?? 0.0,
    suhu2: _parseStrictDouble(json['suhu2']) ?? 0.0,
    kelembaban1: _parseStrictDouble(json['kelembaban1']) ?? 0.0,
    kelembaban2: _parseStrictDouble(json['kelembaban2']) ?? 0.0,
    waterLevel: _parseStrictInt(json['water_level']) ?? 0,
    cahayaData: SlaveLightData.fromValue(json['cahaya']),
    explicitSuhuAvg: _parseStrictDouble(json['suhu_avg']),
    explicitKelembabanAvg: _parseStrictDouble(json['kelembaban_avg']),
    hasSuhu1: _parseStrictDouble(json['suhu1']) != null,
    hasSuhu2: _parseStrictDouble(json['suhu2']) != null,
    hasKelembaban1: _parseStrictDouble(json['kelembaban1']) != null,
    hasKelembaban2: _parseStrictDouble(json['kelembaban2']) != null,
    hasWaterLevel: _parseStrictInt(json['water_level']) != null,
  );

  /// Factory untuk membuat [SlaveSensorData] dari Flat JSON (firmware R6.16).
  /// Mempertahankan nilai sebelumnya jika field tidak disertakan dalam payload baru.
  factory SlaveSensorData.fromFlatJson(
    Map<String, dynamic> json, {
    SlaveSensorData? existing,
  }) {
    final prev = existing ??
        const SlaveSensorData(
          suhu1: 0.0,
          suhu2: 0.0,
          kelembaban1: 0.0,
          kelembaban2: 0.0,
          waterLevel: 0,
          hasSuhu1: false,
          hasSuhu2: false,
          hasKelembaban1: false,
          hasKelembaban2: false,
          hasWaterLevel: false,
        );

    final rawSuhu1 = _parseStrictDouble(json['suhu1']);
    final rawSuhu2 = _parseStrictDouble(json['suhu2']);
    final rawSuhuAvg = _parseStrictDouble(json['suhu_avg']);
    final rawKelembaban1 = _parseStrictDouble(json['kelembaban1']);
    final rawKelembaban2 = _parseStrictDouble(json['kelembaban2']);
    final rawKelembabanAvg = _parseStrictDouble(json['kelembaban_avg']);
    final rawWaterLevel = _parseStrictInt(json['water_level']);

    final effectiveHasSuhu1 = rawSuhu1 != null || (existing != null && prev.hasSuhu1);
    final effectiveHasSuhu2 = rawSuhu2 != null || (existing != null && prev.hasSuhu2);
    final effectiveHasKelembaban1 = rawKelembaban1 != null || (existing != null && prev.hasKelembaban1);
    final effectiveHasKelembaban2 = rawKelembaban2 != null || (existing != null && prev.hasKelembaban2);
    final effectiveHasWaterLevel = rawWaterLevel != null || (existing != null && prev.hasWaterLevel);

    final lightData = SlaveLightData.fromFlatJson(json, existing: prev.cahayaData);

    return SlaveSensorData(
      suhu1: rawSuhu1 ?? prev.suhu1,
      suhu2: rawSuhu2 ?? prev.suhu2,
      kelembaban1: rawKelembaban1 ?? prev.kelembaban1,
      kelembaban2: rawKelembaban2 ?? prev.kelembaban2,
      waterLevel: rawWaterLevel != null
          ? rawWaterLevel.clamp(0, 100)
          : prev.waterLevel,
      cahayaData: lightData,
      explicitSuhuAvg: rawSuhuAvg ?? (rawSuhu1 != null || rawSuhu2 != null ? null : prev._explicitSuhuAvg),
      explicitKelembabanAvg: rawKelembabanAvg ?? (rawKelembaban1 != null || rawKelembaban2 != null ? null : prev._explicitKelembabanAvg),
      hasSuhu1: effectiveHasSuhu1,
      hasSuhu2: effectiveHasSuhu2,
      hasKelembaban1: effectiveHasKelembaban1,
      hasKelembaban2: effectiveHasKelembaban2,
      hasWaterLevel: effectiveHasWaterLevel,
    );
  }
}

/// Data status aktuator yang diterima dari telemetri perangkat.
/// CATATAN PENTING: Nilai ini mencerminkan software state / echo perintah yang dilaporkan
/// oleh firmware ESP32, bukan feedback fisik closed-loop dari sensor hardware GPIO.
class SlaveActuatorData {
  final bool mistMaker;
  final bool blower;
  final int intakeFan;
  final int exhaustFan;
  final bool lampu1;
  final bool lampu2;
  final bool lampu3;
  final bool lampu4;
  final bool lampu5;
  final bool hasActuatorData;
  // Schema v2 hardware fields (3 actual channels)
  final bool ledHeater;
  final int fanSpeed;

  const SlaveActuatorData({
    required this.mistMaker,
    required this.blower,
    required this.intakeFan,
    required this.exhaustFan,
    this.lampu1 = false,
    this.lampu2 = false,
    this.lampu3 = false,
    this.lampu4 = false,
    this.lampu5 = false,
    bool? lampu,
    this.hasActuatorData = true,
    bool? ledHeater,
    int? fanSpeed,
  })  : _legacyLampu = lampu,
        ledHeater = ledHeater ?? (lampu ?? (lampu1 || lampu2 || lampu3 || lampu4 || lampu5)),
        fanSpeed = fanSpeed ?? intakeFan;

  final bool? _legacyLampu;

  /// Status lampu gabungan untuk kompatibilitas tampilan tunggal UI
  bool get lampu =>
      _legacyLampu ?? (lampu1 || lampu2 || lampu3 || lampu4 || lampu5);

  SlaveActuatorData copyWith({
    bool? mistMaker,
    bool? blower,
    int? intakeFan,
    int? exhaustFan,
    bool? lampu1,
    bool? lampu2,
    bool? lampu3,
    bool? lampu4,
    bool? lampu5,
    bool? lampu,
    bool? hasActuatorData,
  }) {
    return SlaveActuatorData(
      mistMaker: mistMaker ?? this.mistMaker,
      blower: blower ?? this.blower,
      intakeFan: intakeFan ?? this.intakeFan,
      exhaustFan: exhaustFan ?? this.exhaustFan,
      lampu1: lampu1 ?? this.lampu1,
      lampu2: lampu2 ?? this.lampu2,
      lampu3: lampu3 ?? this.lampu3,
      lampu4: lampu4 ?? this.lampu4,
      lampu5: lampu5 ?? this.lampu5,
      lampu: lampu ?? _legacyLampu,
      hasActuatorData: hasActuatorData ?? this.hasActuatorData,
    );
  }

  Map<String, dynamic> toJson() => {
    'mist_maker': mistMaker,
    'blower': blower,
    'intakefan': intakeFan,
    'exhaustfan': exhaustFan,
    'lampu1': lampu1,
    'lampu2': lampu2,
    'lampu3': lampu3,
    'lampu4': lampu4,
    'lampu5': lampu5,
    // Kompatibilitas alias
    'intake_fan': intakeFan,
    'exhaust_fan': exhaustFan,
    'lampu': lampu,
  };

  factory SlaveActuatorData.fromJson(Map<String, dynamic> json) {
    final legacyLampu = _parseStrictBool(json['lampu']) ?? false;
    return SlaveActuatorData(
      mistMaker: _parseStrictBool(json['mist_maker']) ?? false,
      blower: _parseStrictBool(json['blower']) ?? false,
      intakeFan:
          (_parseStrictInt(json['intakefan'] ?? json['intake_fan'])) ?? 0,
      exhaustFan:
          (_parseStrictInt(json['exhaustfan'] ?? json['exhaust_fan'])) ?? 0,
      lampu1: _parseStrictBool(json['lampu1']) ?? legacyLampu,
      lampu2: _parseStrictBool(json['lampu2']) ?? false,
      lampu3: _parseStrictBool(json['lampu3']) ?? false,
      lampu4: _parseStrictBool(json['lampu4']) ?? false,
      lampu5: _parseStrictBool(json['lampu5']) ?? false,
    );
  }

  /// Factory untuk membuat [SlaveActuatorData] dari Flat JSON (firmware R6.16).
  /// Mempertahankan nilai sebelumnya jika field aktuator tidak disertakan dalam payload.
  factory SlaveActuatorData.fromFlatJson(
    Map<String, dynamic> json, {
    SlaveActuatorData? existing,
  }) {
    final prev = existing ??
        const SlaveActuatorData(
          mistMaker: false,
          blower: false,
          intakeFan: 0,
          exhaustFan: 0,
          hasActuatorData: false,
        );

    final rawMist = _parseStrictBool(json['mist_maker']);
    final rawBlower = _parseStrictBool(json['blower']);
    final rawIntake = _parseStrictInt(json['intakefan'] ?? json['intake_fan']);
    final rawExhaust = _parseStrictInt(json['exhaustfan'] ?? json['exhaust_fan']);
    final rawLampu1 = _parseStrictBool(json['lampu1']);
    final rawLampu2 = _parseStrictBool(json['lampu2']);
    final rawLampu3 = _parseStrictBool(json['lampu3']);
    final rawLampu4 = _parseStrictBool(json['lampu4']);
    final rawLampu5 = _parseStrictBool(json['lampu5']);
    final rawLegacyLampu = _parseStrictBool(json['lampu']);

    // Cek apakah ada field aktuator sama sekali di JSON
    final hasAnyActuator = rawMist != null ||
        rawBlower != null ||
        rawIntake != null ||
        rawExhaust != null ||
        rawLampu1 != null ||
        rawLampu2 != null ||
        rawLampu3 != null ||
        rawLampu4 != null ||
        rawLampu5 != null ||
        rawLegacyLampu != null;

    if (!hasAnyActuator) {
      return prev;
    }

    final hasAnyIndividualLampu = rawLampu1 != null ||
        rawLampu2 != null ||
        rawLampu3 != null ||
        rawLampu4 != null ||
        rawLampu5 != null;

    final effectiveLegacyLampu = rawLegacyLampu ??
        (hasAnyIndividualLampu ? null : prev._legacyLampu);

    return SlaveActuatorData(
      mistMaker: rawMist ?? prev.mistMaker,
      blower: rawBlower ?? prev.blower,
      intakeFan: rawIntake != null ? rawIntake.clamp(0, 100) : prev.intakeFan,
      exhaustFan: rawExhaust != null ? rawExhaust.clamp(0, 100) : prev.exhaustFan,
      lampu1: rawLampu1 ?? rawLegacyLampu ?? prev.lampu1,
      lampu2: rawLampu2 ?? prev.lampu2,
      lampu3: rawLampu3 ?? prev.lampu3,
      lampu4: rawLampu4 ?? prev.lampu4,
      lampu5: rawLampu5 ?? prev.lampu5,
      lampu: effectiveLegacyLampu,
      hasActuatorData: true,
    );
  }
}

/// Representasi data satu slave chamber.
/// "slaveKey" adalah Map KEY dari GerminationChamber ("slave1", "slave2", dst).
/// "displayName" adalah nama ramah pengguna untuk UI ("Chamber 1", "Chamber 2", dst).
class ChamberSlaveData {
  final String slaveKey;
  final String displayName;
  final SlaveSensorData sensor;
  final SlaveActuatorData actuator;
  final bool isOnline;
  final String connectionStatus;
  final DateTime? lastSeenAt;

  final bool hasSensorData;
  final int schemaVersion;
  final SlaveControllerStatus? controller;
  final SlaveActuatorData? requestedActuator;

  const ChamberSlaveData({
    required this.slaveKey,
    required this.displayName,
    required this.sensor,
    required this.actuator,
    this.isOnline = true,
    String? connectionStatus,
    this.lastSeenAt,
    this.hasSensorData = false,
    this.schemaVersion = 1,
    this.controller,
    this.requestedActuator,
  }) : connectionStatus =
            connectionStatus ?? (isOnline ? 'online' : 'offline');

  // Getter bantuan untuk kompatibilitas tampilan UI
  String get id => slaveKey;
  String get controllerName {
    if (slaveKey == 'slave1') return 'Mini PC Controller A';
    if (slaveKey == 'slave2') return 'Mini PC Controller B';
    if (slaveKey == 'slave3') return 'Mini PC Controller C';
    return 'Mini PC Controller';
  }
  String get name => displayName;
  String get chamberName => displayName;
  double get temperature => sensor.suhuAverage;
  int get humidity => sensor.kelembabanAverage.round();
  String get statusLabel => connectionStatusLabel;

  String get connectionStatusLabel {
    switch (connectionStatus.toLowerCase()) {
      case 'online':
        return 'Online';
      case 'offline':
        return 'Offline';
      case 'inactive':
        return 'Inactive';
      case 'unknown':
      default:
        return 'Unknown';
    }
  }

  ChamberSlaveData copyWith({
    String? displayName,
    SlaveSensorData? sensor,
    SlaveActuatorData? actuator,
    bool? isOnline,
    String? connectionStatus,
    DateTime? lastSeenAt,
    bool? hasSensorData,
    int? schemaVersion,
    SlaveControllerStatus? controller,
    SlaveActuatorData? requestedActuator,
  }) {
    final effectiveStatus = connectionStatus ?? this.connectionStatus;
    return ChamberSlaveData(
      slaveKey: slaveKey,
      displayName: displayName ?? this.displayName,
      sensor: sensor ?? this.sensor,
      actuator: actuator ?? this.actuator,
      isOnline: isOnline ?? (effectiveStatus.toLowerCase() == 'online'),
      connectionStatus: effectiveStatus,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      hasSensorData: hasSensorData ?? this.hasSensorData,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      controller: controller ?? this.controller,
      requestedActuator: requestedActuator ?? this.requestedActuator,
    );
  }

  Map<String, dynamic> toJson() => {
    'sensor': sensor.toJson(),
    'aktuator': actuator.toJson(),
    'actuator': actuator.toJson(),
  };

  factory ChamberSlaveData.fromEntry(
    String key,
    Map<String, dynamic> json, {
    String? displayName,
    bool isOnline = true,
    String? connectionStatus,
    DateTime? lastSeenAt,
    bool hasSensorData = false,
  }) {
    final status = connectionStatus ?? (isOnline ? 'online' : 'offline');
    return ChamberSlaveData(
      slaveKey: key,
      displayName: displayName ?? defaultDisplayName(key),
      sensor: SlaveSensorData.fromJson(
        (json['sensor'] as Map<String, dynamic>?) ?? {},
      ),
      actuator: SlaveActuatorData.fromJson(
        ((json['aktuator'] ?? json['actuator']) as Map<String, dynamic>?) ?? {},
      ),
      isOnline: status.toLowerCase() == 'online',
      connectionStatus: status,
      lastSeenAt: lastSeenAt,
      hasSensorData: hasSensorData,
    );
  }

  /// Factory untuk membuat [ChamberSlaveData] dari Telemetry Schema v2 (Firmware Prototype Hardware v2).
  factory ChamberSlaveData.fromSchemaV2(
    String key,
    Map<String, dynamic> json, {
    String? displayName,
    bool isOnline = true,
    String? connectionStatus,
    DateTime? lastSeenAt,
  }) {
    final sensorMap = (json['sensor'] as Map<String, dynamic>?) ?? {};
    final validMap = (json['sensor_valid'] as Map<String, dynamic>?) ?? {};
    final actMap = (json['actuator'] as Map<String, dynamic>?) ?? {};
    final reqActMap = (json['actuator_requested'] as Map<String, dynamic>?) ?? {};
    final ctrlMap = (json['controller'] as Map<String, dynamic>?) ?? {};

    final rawTemp = _parseStrictDouble(sensorMap['temperature']);
    final rawHum = _parseStrictDouble(sensorMap['humidity']);
    final rawLux = _parseStrictDouble(sensorMap['light_lux']);
    final rawSoil = _parseStrictInt(sensorMap['soil_moisture_raw']);
    final rawSoilPct = _parseStrictDouble(sensorMap['soil_moisture_percent']);

    final validity = validMap.isNotEmpty
        ? SlaveSensorValidity.fromJson(validMap)
        : SlaveSensorValidity(
            aht20: rawTemp != null && rawHum != null,
            bh1750: rawLux != null,
            soilMoisture: rawSoil != null,
          );

    final effectiveTempValid = validity.aht20 && rawTemp != null;
    final effectiveHumValid = validity.aht20 && rawHum != null;
    final effectiveLuxValid = validity.bh1750 && rawLux != null;
    final effectiveSoilValid = validity.soilMoisture && rawSoil != null;

    final ledHeater = _parseStrictBool(actMap['led_heater']) ?? false;
    final mistMaker = _parseStrictBool(actMap['mist_maker']) ?? false;
    final fanSpeed = (_parseStrictInt(actMap['fan_speed']) ?? 0).clamp(0, 100);

    final status = connectionStatus ?? (isOnline ? 'online' : 'offline');

    return ChamberSlaveData(
      slaveKey: key,
      displayName: displayName ?? defaultDisplayName(key),
      schemaVersion: 2,
      sensor: SlaveSensorData(
        suhu1: effectiveTempValid ? rawTemp : 0.0,
        suhu2: 0.0,
        kelembaban1: effectiveHumValid ? rawHum : 0.0,
        kelembaban2: 0.0,
        waterLevel: 0,
        cahayaData: SlaveLightData(
          clear: effectiveLuxValid ? rawLux.round() : 0,
        ),
        explicitSuhuAvg: effectiveTempValid ? rawTemp : null,
        explicitKelembabanAvg: effectiveHumValid ? rawHum : null,
        hasSuhu1: effectiveTempValid,
        hasSuhu2: false,
        hasKelembaban1: effectiveHumValid,
        hasKelembaban2: false,
        hasWaterLevel: false,
        lightLux: effectiveLuxValid ? rawLux : null,
        soilMoistureRaw: effectiveSoilValid ? rawSoil : null,
        soilMoisturePercent: effectiveSoilValid ? rawSoilPct : null,
        hasLight: effectiveLuxValid,
        hasSoilMoisture: effectiveSoilValid,
        validity: validity,
      ),
      actuator: SlaveActuatorData(
        mistMaker: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? false
            : mistMaker,
        blower: false,
        intakeFan: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? 0
            : fanSpeed,
        exhaustFan: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? 0
            : fanSpeed,
        lampu1: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? false
            : ledHeater,
        ledHeater: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? false
            : ledHeater,
        fanSpeed: (ctrlMap.isNotEmpty &&
                (_parseStrictBool(ctrlMap['physical_outputs_enabled']) == false))
            ? 0
            : fanSpeed,
        hasActuatorData: actMap.isNotEmpty,
      ),
      controller: ctrlMap.isNotEmpty
          ? SlaveControllerStatus.fromJson(ctrlMap)
          : const SlaveControllerStatus(),
      requestedActuator: reqActMap.isNotEmpty
          ? SlaveActuatorData(
              mistMaker: _parseStrictBool(reqActMap['mist_maker']) ?? false,
              blower: false,
              intakeFan:
                  (_parseStrictInt(reqActMap['fan_speed']) ?? 0).clamp(0, 100),
              exhaustFan:
                  (_parseStrictInt(reqActMap['fan_speed']) ?? 0).clamp(0, 100),
              lampu1: _parseStrictBool(reqActMap['led_heater']) ?? false,
              ledHeater: _parseStrictBool(reqActMap['led_heater']) ?? false,
              fanSpeed:
                  (_parseStrictInt(reqActMap['fan_speed']) ?? 0).clamp(0, 100),
              hasActuatorData: true,
            )
          : null,
      isOnline: status.toLowerCase() == 'online',
      connectionStatus: status,
      lastSeenAt: lastSeenAt ?? DateTime.now(),
      hasSensorData: true,
    );
  }

  /// Factory untuk membuat [ChamberSlaveData] dari Flat JSON (firmware R6.16).
  /// Mempertahankan nilai sensor dan aktuator sebelumnya melalui non-destructive merge.
  factory ChamberSlaveData.fromFlatEntry(
    String key,
    Map<String, dynamic> json, {
    String? displayName,
    bool isOnline = true,
    String? connectionStatus,
    DateTime? lastSeenAt,
    ChamberSlaveData? existing,
  }) {
    final status = connectionStatus ?? (isOnline ? 'online' : 'offline');
    return ChamberSlaveData(
      slaveKey: key,
      displayName: displayName ?? existing?.displayName ?? defaultDisplayName(key),
      sensor: SlaveSensorData.fromFlatJson(json, existing: existing?.sensor),
      actuator: SlaveActuatorData.fromFlatJson(json, existing: existing?.actuator),
      isOnline: status.toLowerCase() == 'online',
      connectionStatus: status,
      lastSeenAt: lastSeenAt ?? DateTime.now(),
      hasSensorData: true,
    );
  }

  factory ChamberSlaveData.fromChamberItem(ChamberItem chamber) {
    return ChamberSlaveData(
      slaveKey: chamber.slaveKey,
      displayName: chamber.displayName,
      sensor: const SlaveSensorData(
        suhu1: 0.0,
        suhu2: 0.0,
        kelembaban1: 0.0,
        kelembaban2: 0.0,
        waterLevel: 0,
        cahaya: 0,
      ),
      actuator: const SlaveActuatorData(
        mistMaker: false,
        blower: false,
        intakeFan: 0,
        exhaustFan: 0,
        lampu: false,
      ),
      isOnline: chamber.connectionStatus == ChamberConnectionStatus.online,
      connectionStatus: chamber.connectionStatus.name,
      lastSeenAt: chamber.lastSeenAt,
      hasSensorData: false,
    );
  }


  static String defaultDisplayName(String key) {
    final match = RegExp(r'^slave(\d+)$').firstMatch(key);
    if (match != null) {
      return 'Chamber ${match.group(1)}';
    }
    return key;
  }
}

/// Root data model GerminationChamber
class GerminationChamberRoot {
  final Map<String, ChamberSlaveData> slaves;

  const GerminationChamberRoot({required this.slaves});

  Map<String, dynamic> toJson() => {
    'GerminationChamber': {
      for (final entry in slaves.entries)
        entry.key: entry.value.toJson(),
    },
  };

  factory GerminationChamberRoot.fromJson(
    Map<String, dynamic> json, {
    Map<String, String>? displayNames,
    Map<String, bool>? onlineStatuses,
  }) {
    final chamberMap =
        (json['GerminationChamber'] as Map<String, dynamic>?) ?? {};
    final map = <String, ChamberSlaveData>{};
    for (final entry in chamberMap.entries) {
      final key = entry.key;
      final val = (entry.value as Map<String, dynamic>?) ?? {};
      map[key] = ChamberSlaveData.fromEntry(
        key,
        val,
        displayName: displayNames?[key],
        isOnline: onlineStatuses?[key] ?? true,
      );
    }
    return GerminationChamberRoot(slaves: map);
  }
}

/// Validator & Generator untuk slaveKey dinamis
class SlaveKeyValidator {
  SlaveKeyValidator._();

  static bool isValidKeyFormat(String key) {
    if (key.trim().isEmpty) return false;
    return RegExp(r'^slave\d+$').hasMatch(key.trim());
  }

  static String? validateKey(String key, Iterable<String> existingKeys) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      return 'Slave key tidak boleh kosong';
    }
    if (existingKeys.contains(trimmed)) {
      return 'Slave key "$trimmed" sudah digunakan';
    }
    final validPattern = RegExp(r'^[a-zA-Z0-9_-]+$');
    if (!validPattern.hasMatch(trimmed)) {
      return 'Slave key hanya boleh berisi huruf, angka, garis bawah, atau tanda minus';
    }
    return null;
  }

  static String generateNextAvailableKey(Iterable<String> existingKeys) {
    final usedIndices = <int>{};
    final regExp = RegExp(r'^slave(\d+)$');
    for (final key in existingKeys) {
      final match = regExp.firstMatch(key);
      if (match != null) {
        final val = int.tryParse(match.group(1)!);
        if (val != null) usedIndices.add(val);
      }
    }
    int next = 1;
    while (usedIndices.contains(next)) {
      next++;
    }
    return 'slave$next';
  }
}
