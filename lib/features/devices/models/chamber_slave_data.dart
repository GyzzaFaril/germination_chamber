import 'chamber_item.dart';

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
        clear: (value['clear'] as num?)?.toInt() ?? 0,
        nir: (value['nir'] as num?)?.toInt() ?? 0,
        f1_415nm: (value['F1_415nm'] as num?)?.toInt() ?? 0,
        f2_445nm: (value['F2_445nm'] as num?)?.toInt() ?? 0,
        f3_480nm: (value['F3_480nm'] as num?)?.toInt() ?? 0,
        f4_515nm: (value['F4_515nm'] as num?)?.toInt() ?? 0,
        f5_555nm: (value['F5_555nm'] as num?)?.toInt() ?? 0,
        f6_590nm: (value['F6_590nm'] as num?)?.toInt() ?? 0,
        f7_630nm: (value['F7_630nm'] as num?)?.toInt() ?? 0,
        f8_680nm: (value['F8_680nm'] as num?)?.toInt() ?? 0,
      );
    } else if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      return SlaveLightData.fromValue(map);
    } else if (value is num) {
      return SlaveLightData(clear: value.toInt());
    }
    return const SlaveLightData();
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

/// Data sensor untuk satu slave chamber sesuai struktur JSON
class SlaveSensorData {
  final double suhu1;
  final double suhu2;
  final double kelembaban1;
  final double kelembaban2;
  final int waterLevel;
  final SlaveLightData cahayaData;

  const SlaveSensorData({
    required this.suhu1,
    required this.suhu2,
    required this.kelembaban1,
    required this.kelembaban2,
    required this.waterLevel,
    this.cahayaData = const SlaveLightData(),
    int? cahaya,
  }) : _legacyCahaya = cahaya;

  final int? _legacyCahaya;

  /// Nilai cahaya utama UI berasal dari sensor.cahaya.clear
  int get cahaya => _legacyCahaya ?? cahayaData.clear;

  /// Getter turunan untuk konsumsi UI
  double get suhuAverage => (suhu1 + suhu2) / 2.0;
  double get kelembabanAverage => (kelembaban1 + kelembaban2) / 2.0;

  SlaveSensorData copyWith({
    double? suhu1,
    double? suhu2,
    double? kelembaban1,
    double? kelembaban2,
    int? waterLevel,
    SlaveLightData? cahayaData,
    int? cahaya,
  }) {
    return SlaveSensorData(
      suhu1: suhu1 ?? this.suhu1,
      suhu2: suhu2 ?? this.suhu2,
      kelembaban1: kelembaban1 ?? this.kelembaban1,
      kelembaban2: kelembaban2 ?? this.kelembaban2,
      waterLevel: waterLevel ?? this.waterLevel,
      cahayaData: cahayaData ?? this.cahayaData,
      cahaya: cahaya ?? _legacyCahaya,
    );
  }

  Map<String, dynamic> toJson() => {
    'suhu1': suhu1,
    'suhu2': suhu2,
    'kelembaban1': kelembaban1,
    'kelembaban2': kelembaban2,
    'water_level': waterLevel,
    'cahaya': cahayaData.toJson(),
  };

  factory SlaveSensorData.fromJson(Map<String, dynamic> json) => SlaveSensorData(
    suhu1: (json['suhu1'] as num?)?.toDouble() ?? 0.0,
    suhu2: (json['suhu2'] as num?)?.toDouble() ?? 0.0,
    kelembaban1: (json['kelembaban1'] as num?)?.toDouble() ?? 0.0,
    kelembaban2: (json['kelembaban2'] as num?)?.toDouble() ?? 0.0,
    waterLevel: (json['water_level'] as num?)?.toInt() ?? 0,
    cahayaData: SlaveLightData.fromValue(json['cahaya']),
  );
}

/// Data aktuator untuk satu slave chamber sesuai struktur JSON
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
  }) : _legacyLampu = lampu;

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
    final legacyLampu = json['lampu'] as bool? ?? false;
    return SlaveActuatorData(
      mistMaker: json['mist_maker'] as bool? ?? false,
      blower: json['blower'] as bool? ?? false,
      intakeFan:
          ((json['intakefan'] ?? json['intake_fan']) as num?)?.toInt() ?? 0,
      exhaustFan:
          ((json['exhaustfan'] ?? json['exhaust_fan']) as num?)?.toInt() ?? 0,
      lampu1: json['lampu1'] as bool? ?? legacyLampu,
      lampu2: json['lampu2'] as bool? ?? false,
      lampu3: json['lampu3'] as bool? ?? false,
      lampu4: json['lampu4'] as bool? ?? false,
      lampu5: json['lampu5'] as bool? ?? false,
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

  const ChamberSlaveData({
    required this.slaveKey,
    required this.displayName,
    required this.sensor,
    required this.actuator,
    this.isOnline = true,
    String? connectionStatus,
    this.lastSeenAt,
    this.hasSensorData = false,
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
