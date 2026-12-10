/// Result of validating the Firmware v2 setpoint form inputs.
class SetpointValidationResult {
  /// Map of field key -> user-facing validation error message.
  /// Empty when all fields are valid.
  final Map<String, String> fieldErrors;

  /// Parsed values when valid (null for individual fields that failed to parse).
  final double? tempSetpoint;
  final double? tempLower;
  final double? tempUpper;
  final int? humiditySetpoint;
  final int? humidityLower;
  final int? humidityUpper;
  final int? fanVentilationSpeed;
  final int? fanCoolingSpeed;
  final int? maxOnDurationSeconds;
  final int? cooldownSeconds;

  const SetpointValidationResult({
    required this.fieldErrors,
    this.tempSetpoint,
    this.tempLower,
    this.tempUpper,
    this.humiditySetpoint,
    this.humidityLower,
    this.humidityUpper,
    this.fanVentilationSpeed,
    this.fanCoolingSpeed,
    this.maxOnDurationSeconds,
    this.cooldownSeconds,
  });

  bool get isValid => fieldErrors.isEmpty;

  List<String> get errorMessages => fieldErrors.values.toList(growable: false);
}

/// Client-side validator for Firmware v2 Germination Chamber setpoints.
///
/// Enforces exact hardware & backend bounds without silently clamping
/// invalid user input:
/// - Temperature: 0.0..50.0 °C, tempLower <= tempSetpoint <= tempUpper
/// - Humidity: 0..100 %RH, humidityLower <= humiditySetpoint <= humidityUpper
/// - Shared Fan: 0..100 %, fanCoolingSpeed >= fanVentilationSpeed
/// - Mist Maker Safety: maxOnDurationSeconds 5..600 s, cooldownSeconds 0..3600 s
class SetpointV2Validator {
  static const double minTemp = 0.0;
  static const double maxTemp = 50.0;

  static const int minHumidity = 0;
  static const int maxHumidity = 100;

  static const int minFanSpeed = 0;
  static const int maxFanSpeed = 100;

  static const int minMistMaxOnSeconds = 5;
  static const int maxMistMaxOnSeconds = 600;

  static const int minMistCooldownSeconds = 0;
  static const int maxMistCooldownSeconds = 3600;

  static double round1(double value) => (value * 10).roundToDouble() / 10.0;

  static SetpointValidationResult validateRaw({
    required String tempSetpointRaw,
    required String tempLowerRaw,
    required String tempUpperRaw,
    required String humiditySetpointRaw,
    required String humidityLowerRaw,
    required String humidityUpperRaw,
    required String fanVentilationSpeedRaw,
    required String fanCoolingSpeedRaw,
    required String maxOnDurationSecondsRaw,
    required String cooldownSecondsRaw,
  }) {
    final errors = <String, String>{};

    // 1. Temperature
    final tempSetpoint = double.tryParse(tempSetpointRaw.trim().replaceAll(',', '.'));
    final tempLower = double.tryParse(tempLowerRaw.trim().replaceAll(',', '.'));
    final tempUpper = double.tryParse(tempUpperRaw.trim().replaceAll(',', '.'));

    if (tempSetpoint == null) {
      errors['tempSetpoint'] = 'Temperature setpoint must be a valid number';
    } else if (tempSetpoint < minTemp || tempSetpoint > maxTemp) {
      errors['tempSetpoint'] =
          'Temperature setpoint must be between 0.0 and 50.0 °C';
    }

    if (tempLower == null) {
      errors['tempLower'] = 'Temperature lower limit must be a valid number';
    } else if (tempLower < minTemp || tempLower > maxTemp) {
      errors['tempLower'] =
          'Temperature lower limit must be between 0.0 and 50.0 °C';
    }

    if (tempUpper == null) {
      errors['tempUpper'] = 'Temperature upper limit must be a valid number';
    } else if (tempUpper < minTemp || tempUpper > maxTemp) {
      errors['tempUpper'] =
          'Temperature upper limit must be between 0.0 and 50.0 °C';
    }

    if (tempLower != null && tempSetpoint != null && tempLower > tempSetpoint) {
      errors.putIfAbsent(
        'tempLower',
        () =>
            'Temperature lower limit (${tempLower.toStringAsFixed(1)} °C) cannot exceed setpoint (${tempSetpoint.toStringAsFixed(1)} °C)',
      );
    }
    if (tempSetpoint != null && tempUpper != null && tempSetpoint > tempUpper) {
      errors.putIfAbsent(
        'tempUpper',
        () =>
            'Temperature upper limit (${tempUpper.toStringAsFixed(1)} °C) must be >= setpoint (${tempSetpoint.toStringAsFixed(1)} °C)',
      );
    }
    if (tempLower != null && tempUpper != null && tempLower > tempUpper) {
      errors.putIfAbsent(
        'tempUpper',
        () =>
            'Temperature upper limit (${tempUpper.toStringAsFixed(1)} °C) must be >= lower limit (${tempLower.toStringAsFixed(1)} °C)',
      );
    }

    // 2. Humidity
    final humiditySetpoint = int.tryParse(humiditySetpointRaw.trim());
    final humidityLower = int.tryParse(humidityLowerRaw.trim());
    final humidityUpper = int.tryParse(humidityUpperRaw.trim());

    if (humiditySetpoint == null) {
      errors['humiditySetpoint'] = 'Humidity setpoint must be a whole number';
    } else if (humiditySetpoint < minHumidity || humiditySetpoint > maxHumidity) {
      errors['humiditySetpoint'] =
          'Humidity setpoint must be between 0 and 100 %RH';
    }

    if (humidityLower == null) {
      errors['humidityLower'] = 'Humidity lower limit must be a whole number';
    } else if (humidityLower < minHumidity || humidityLower > maxHumidity) {
      errors['humidityLower'] =
          'Humidity lower limit must be between 0 and 100 %RH';
    }

    if (humidityUpper == null) {
      errors['humidityUpper'] = 'Humidity upper limit must be a whole number';
    } else if (humidityUpper < minHumidity || humidityUpper > maxHumidity) {
      errors['humidityUpper'] =
          'Humidity upper limit must be between 0 and 100 %RH';
    }

    if (humidityLower != null &&
        humiditySetpoint != null &&
        humidityLower > humiditySetpoint) {
      errors.putIfAbsent(
        'humidityLower',
        () =>
            'Humidity lower limit ($humidityLower %RH) cannot exceed setpoint ($humiditySetpoint %RH)',
      );
    }
    if (humiditySetpoint != null &&
        humidityUpper != null &&
        humiditySetpoint > humidityUpper) {
      errors.putIfAbsent(
        'humidityUpper',
        () =>
            'Humidity upper limit ($humidityUpper %RH) must be >= setpoint ($humiditySetpoint %RH)',
      );
    }
    if (humidityLower != null &&
        humidityUpper != null &&
        humidityLower > humidityUpper) {
      errors.putIfAbsent(
        'humidityUpper',
        () =>
            'Humidity upper limit ($humidityUpper %RH) must be >= lower limit ($humidityLower %RH)',
      );
    }

    // 3. Ventilation / Shared Fan
    final fanVentilationSpeed = int.tryParse(fanVentilationSpeedRaw.trim());
    final fanCoolingSpeed = int.tryParse(fanCoolingSpeedRaw.trim());

    if (fanVentilationSpeed == null) {
      errors['fanVentilationSpeed'] =
          'Fan ventilation speed must be a whole number';
    } else if (fanVentilationSpeed < minFanSpeed ||
        fanVentilationSpeed > maxFanSpeed) {
      errors['fanVentilationSpeed'] =
          'Fan ventilation speed must be between 0 and 100 %';
    }

    if (fanCoolingSpeed == null) {
      errors['fanCoolingSpeed'] = 'Fan cooling speed must be a whole number';
    } else if (fanCoolingSpeed < minFanSpeed || fanCoolingSpeed > maxFanSpeed) {
      errors['fanCoolingSpeed'] =
          'Fan cooling speed must be between 0 and 100 %';
    }

    if (fanVentilationSpeed != null &&
        fanCoolingSpeed != null &&
        fanCoolingSpeed < fanVentilationSpeed) {
      errors.putIfAbsent(
        'fanCoolingSpeed',
        () =>
            'Fan cooling speed ($fanCoolingSpeed%) must be >= ventilation speed ($fanVentilationSpeed%)',
      );
    }

    // 4. Mist Maker Safety
    final maxOnDurationSeconds = int.tryParse(maxOnDurationSecondsRaw.trim());
    final cooldownSeconds = int.tryParse(cooldownSecondsRaw.trim());

    if (maxOnDurationSeconds == null) {
      errors['maxOnDurationSeconds'] =
          'Mist maker max ON duration must be a whole number';
    } else if (maxOnDurationSeconds < minMistMaxOnSeconds ||
        maxOnDurationSeconds > maxMistMaxOnSeconds) {
      errors['maxOnDurationSeconds'] =
          'Mist maker max ON duration must be between 5 and 600 s';
    }

    if (cooldownSeconds == null) {
      errors['cooldownSeconds'] =
          'Mist maker cooldown duration must be a whole number';
    } else if (cooldownSeconds < minMistCooldownSeconds ||
        cooldownSeconds > maxMistCooldownSeconds) {
      errors['cooldownSeconds'] =
          'Mist maker cooldown duration must be between 0 and 3600 s';
    }

    return SetpointValidationResult(
      fieldErrors: errors,
      tempSetpoint: tempSetpoint != null ? round1(tempSetpoint) : null,
      tempLower: tempLower != null ? round1(tempLower) : null,
      tempUpper: tempUpper != null ? round1(tempUpper) : null,
      humiditySetpoint: humiditySetpoint,
      humidityLower: humidityLower,
      humidityUpper: humidityUpper,
      fanVentilationSpeed: fanVentilationSpeed,
      fanCoolingSpeed: fanCoolingSpeed,
      maxOnDurationSeconds: maxOnDurationSeconds,
      cooldownSeconds: cooldownSeconds,
    );
  }
}
