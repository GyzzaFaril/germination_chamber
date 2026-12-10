/// Data model untuk seluruh parameter Setpoint
class SetpointData {
  final double tempSetpoint;
  final double tempUpper;
  final double tempLower;

  final int humiditySetpoint;
  final int humidityUpper;
  final int humidityLower;

  final int lightSetpoint;
  final int lightUpper;
  final int lightLower;

  final int intakeFanSpeed;
  final int exhaustFanSpeed;

  final int blowerDelay;
  final int mistOff;

  // Schema v2 hardware fields
  final int fanVentilationSpeed;
  final int fanCoolingSpeed;
  final int maxOnDurationSeconds;
  final int cooldownSeconds;

  const SetpointData({
    required this.tempSetpoint,
    required this.tempUpper,
    required this.tempLower,
    required this.humiditySetpoint,
    required this.humidityUpper,
    required this.humidityLower,
    required this.lightSetpoint,
    required this.lightUpper,
    required this.lightLower,
    required this.intakeFanSpeed,
    required this.exhaustFanSpeed,
    required this.blowerDelay,
    required this.mistOff,
    this.fanVentilationSpeed = 30,
    this.fanCoolingSpeed = 100,
    this.maxOnDurationSeconds = 60,
    this.cooldownSeconds = 120,
  });

  /// Nilai awal default sesuai desain sistem & Firmware v2
  factory SetpointData.initial() => const SetpointData(
        tempSetpoint: 28.0,
        tempUpper: 30.0,
        tempLower: 26.0,
        humiditySetpoint: 85,
        humidityUpper: 90,
        humidityLower: 80,
        lightSetpoint: 7000,
        lightUpper: 8000,
        lightLower: 6000,
        intakeFanSpeed: 60,
        exhaustFanSpeed: 50,
        blowerDelay: 60,
        mistOff: 50,
        fanVentilationSpeed: 30,
        fanCoolingSpeed: 100,
        maxOnDurationSeconds: 60,
        cooldownSeconds: 120,
      );

  SetpointData copyWith({
    double? tempSetpoint,
    double? tempUpper,
    double? tempLower,
    int? humiditySetpoint,
    int? humidityUpper,
    int? humidityLower,
    int? lightSetpoint,
    int? lightUpper,
    int? lightLower,
    int? intakeFanSpeed,
    int? exhaustFanSpeed,
    int? blowerDelay,
    int? mistOff,
    int? fanVentilationSpeed,
    int? fanCoolingSpeed,
    int? maxOnDurationSeconds,
    int? cooldownSeconds,
  }) {
    return SetpointData(
      tempSetpoint: tempSetpoint ?? this.tempSetpoint,
      tempUpper: tempUpper ?? this.tempUpper,
      tempLower: tempLower ?? this.tempLower,
      humiditySetpoint: humiditySetpoint ?? this.humiditySetpoint,
      humidityUpper: humidityUpper ?? this.humidityUpper,
      humidityLower: humidityLower ?? this.humidityLower,
      lightSetpoint: lightSetpoint ?? this.lightSetpoint,
      lightUpper: lightUpper ?? this.lightUpper,
      lightLower: lightLower ?? this.lightLower,
      intakeFanSpeed: intakeFanSpeed ?? this.intakeFanSpeed,
      exhaustFanSpeed: exhaustFanSpeed ?? this.exhaustFanSpeed,
      blowerDelay: blowerDelay ?? this.blowerDelay,
      mistOff: mistOff ?? this.mistOff,
      fanVentilationSpeed: fanVentilationSpeed ?? this.fanVentilationSpeed,
      fanCoolingSpeed: fanCoolingSpeed ?? this.fanCoolingSpeed,
      maxOnDurationSeconds: maxOnDurationSeconds ?? this.maxOnDurationSeconds,
      cooldownSeconds: cooldownSeconds ?? this.cooldownSeconds,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SetpointData &&
        (other.tempSetpoint - tempSetpoint).abs() < 0.001 &&
        (other.tempUpper - tempUpper).abs() < 0.001 &&
        (other.tempLower - tempLower).abs() < 0.001 &&
        other.humiditySetpoint == humiditySetpoint &&
        other.humidityUpper == humidityUpper &&
        other.humidityLower == humidityLower &&
        other.lightSetpoint == lightSetpoint &&
        other.lightUpper == lightUpper &&
        other.lightLower == lightLower &&
        other.intakeFanSpeed == intakeFanSpeed &&
        other.exhaustFanSpeed == exhaustFanSpeed &&
        other.blowerDelay == blowerDelay &&
        other.mistOff == mistOff &&
        other.fanVentilationSpeed == fanVentilationSpeed &&
        other.fanCoolingSpeed == fanCoolingSpeed &&
        other.maxOnDurationSeconds == maxOnDurationSeconds &&
        other.cooldownSeconds == cooldownSeconds;
  }

  @override
  int get hashCode => Object.hash(
        (tempSetpoint * 10).round(),
        (tempUpper * 10).round(),
        (tempLower * 10).round(),
        humiditySetpoint,
        humidityUpper,
        humidityLower,
        lightSetpoint,
        lightUpper,
        lightLower,
        intakeFanSpeed,
        exhaustFanSpeed,
        blowerDelay,
        mistOff,
        fanVentilationSpeed,
        fanCoolingSpeed,
        maxOnDurationSeconds,
        cooldownSeconds,
      );

  /// Deserialisasi dari JSON response backend NestJS (/api/chambers/:slaveKey/setpoints)
  factory SetpointData.fromJson(Map<String, dynamic> json) {
    return SetpointData(
      tempSetpoint: (json['tempSetpoint'] as num?)?.toDouble() ?? 28.0,
      tempLower: (json['tempLower'] as num?)?.toDouble() ?? 26.0,
      tempUpper: (json['tempUpper'] as num?)?.toDouble() ?? 30.0,
      humiditySetpoint: (json['humiditySetpoint'] as num?)?.toInt() ?? 85,
      humidityLower: (json['humidityLower'] as num?)?.toInt() ?? 80,
      humidityUpper: (json['humidityUpper'] as num?)?.toInt() ?? 90,
      lightSetpoint: (json['lightSetpoint'] as num?)?.toInt() ?? 7000,
      lightLower: (json['lightLower'] as num?)?.toInt() ?? 6000,
      lightUpper: (json['lightUpper'] as num?)?.toInt() ?? 8000,
      intakeFanSpeed: (json['intakeFanSpeed'] as num?)?.toInt() ?? 60,
      exhaustFanSpeed: (json['exhaustFanSpeed'] as num?)?.toInt() ?? 50,
      blowerDelay: (json['blowerDelay'] as num?)?.toInt() ?? 60,
      mistOff: (json['mistOff'] as num?)?.toInt() ?? 50,
      fanVentilationSpeed:
          (json['fanVentilationSpeed'] as num?)?.toInt() ?? 30,
      fanCoolingSpeed: (json['fanCoolingSpeed'] as num?)?.toInt() ?? 100,
      maxOnDurationSeconds:
          (json['maxOnDurationSeconds'] as num?)?.toInt() ?? 60,
      cooldownSeconds: (json['cooldownSeconds'] as num?)?.toInt() ?? 120,
    );
  }

  /// Serialisasi ke Map JSON
  Map<String, dynamic> toJson() => {
        'tempSetpoint': tempSetpoint,
        'tempLower': tempLower,
        'tempUpper': tempUpper,
        'humiditySetpoint': humiditySetpoint,
        'humidityLower': humidityLower,
        'humidityUpper': humidityUpper,
        'lightSetpoint': lightSetpoint,
        'lightLower': lightLower,
        'lightUpper': lightUpper,
        'intakeFanSpeed': intakeFanSpeed,
        'exhaustFanSpeed': exhaustFanSpeed,
        'blowerDelay': blowerDelay,
        'mistOff': mistOff,
        'fanVentilationSpeed': fanVentilationSpeed,
        'fanCoolingSpeed': fanCoolingSpeed,
        'maxOnDurationSeconds': maxOnDurationSeconds,
        'cooldownSeconds': cooldownSeconds,
      };

  /// Menghitung diff/perubahan parsial terhadap state tersimpan
  /// Hanya field yang berbeda yang disertakan untuk payload HTTP PATCH
  Map<String, dynamic> diff(SetpointData other) {
    final map = <String, dynamic>{};
    if ((tempSetpoint - other.tempSetpoint).abs() >= 0.05) {
      map['tempSetpoint'] = tempSetpoint;
    }
    if ((tempLower - other.tempLower).abs() >= 0.05) {
      map['tempLower'] = tempLower;
    }
    if ((tempUpper - other.tempUpper).abs() >= 0.05) {
      map['tempUpper'] = tempUpper;
    }
    if (humiditySetpoint != other.humiditySetpoint) {
      map['humiditySetpoint'] = humiditySetpoint;
    }
    if (humidityLower != other.humidityLower) {
      map['humidityLower'] = humidityLower;
    }
    if (humidityUpper != other.humidityUpper) {
      map['humidityUpper'] = humidityUpper;
    }
    if (lightSetpoint != other.lightSetpoint) {
      map['lightSetpoint'] = lightSetpoint;
    }
    if (lightLower != other.lightLower) {
      map['lightLower'] = lightLower;
    }
    if (lightUpper != other.lightUpper) {
      map['lightUpper'] = lightUpper;
    }
    if (intakeFanSpeed != other.intakeFanSpeed) {
      map['intakeFanSpeed'] = intakeFanSpeed;
    }
    if (exhaustFanSpeed != other.exhaustFanSpeed) {
      map['exhaustFanSpeed'] = exhaustFanSpeed;
    }
    if (blowerDelay != other.blowerDelay) {
      map['blowerDelay'] = blowerDelay;
    }
    if (mistOff != other.mistOff) {
      map['mistOff'] = mistOff;
    }
    if (fanVentilationSpeed != other.fanVentilationSpeed) {
      map['fanVentilationSpeed'] = fanVentilationSpeed;
    }
    if (fanCoolingSpeed != other.fanCoolingSpeed) {
      map['fanCoolingSpeed'] = fanCoolingSpeed;
    }
    if (maxOnDurationSeconds != other.maxOnDurationSeconds) {
      map['maxOnDurationSeconds'] = maxOnDurationSeconds;
    }
    if (cooldownSeconds != other.cooldownSeconds) {
      map['cooldownSeconds'] = cooldownSeconds;
    }
    return map;
  }
}

