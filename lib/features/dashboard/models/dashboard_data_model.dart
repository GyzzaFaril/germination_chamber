/// Model data untuk informasi sensor suhu & kelembapan
class SensorMetric {
  final String title;
  final String tag;
  final double temperature;
  final int humidity;
  final String? statusLabel;

  const SensorMetric({
    required this.title,
    required this.tag,
    required this.temperature,
    required this.humidity,
    this.statusLabel,
  });
}

/// Model data untuk aktuator / perangkat chamber
class ActuatorDevice {
  final String name;
  final String description;
  final String stateText;
  final String modeText;
  final bool isActive;
  final bool hasIcon;

  const ActuatorDevice({
    required this.name,
    required this.description,
    required this.stateText,
    required this.modeText,
    this.isActive = true,
    this.hasIcon = false,
  });
}

/// Model agregat untuk seluruh data Dashboard Germination Chamber
class DashboardDataModel {
  final String timeText;
  final String dateText;
  final String systemState;
  final String systemMode;
  final String subheaderText;
  final SensorMetric sensor1;
  final SensorMetric sensor2;
  final SensorMetric roomAverage;
  final int lightLux;
  final String lightStatus;
  final List<ActuatorDevice> actuators;
  final int waterLevelPercent;
  final String waterLevelStatus;
  final String waterLevelSubtitle;
  final String lightConditionSubtitle;

  // Firmware v2 hardware fields
  final String temperatureDisplay;
  final String temperatureStatus;
  final String humidityDisplay;
  final String humidityStatus;
  final String lightLuxDisplay;
  final String soilMoistureRawDisplay;
  final String soilMoisturePercentDisplay;
  final String soilMoistureStatus;
  final bool? aht20Valid;
  final bool? bh1750Valid;
  final bool? soilValid;
  final String controllerState;
  final bool safetyOverride;
  final bool physicalOutputsEnabled;
  final String? requestedActuatorSummary;
  final int? mistCooldownRemainingSec;

  const DashboardDataModel({
    required this.timeText,
    required this.dateText,
    required this.systemState,
    required this.systemMode,
    required this.subheaderText,
    required this.sensor1,
    required this.sensor2,
    required this.roomAverage,
    required this.lightLux,
    required this.lightStatus,
    required this.actuators,
    required this.waterLevelPercent,
    required this.waterLevelStatus,
    required this.waterLevelSubtitle,
    required this.lightConditionSubtitle,
    String? temperatureDisplay,
    this.temperatureStatus = 'Normal',
    String? humidityDisplay,
    this.humidityStatus = 'Normal',
    String? lightLuxDisplay,
    this.soilMoistureRawDisplay = '--',
    this.soilMoisturePercentDisplay = 'Uncalibrated',
    this.soilMoistureStatus = 'Uncalibrated',
    this.aht20Valid,
    this.bh1750Valid,
    this.soilValid,
    String? controllerState,
    this.safetyOverride = false,
    this.physicalOutputsEnabled = true,
    this.requestedActuatorSummary,
    this.mistCooldownRemainingSec,
  })  : temperatureDisplay = temperatureDisplay ?? '--',
        humidityDisplay = humidityDisplay ?? '--',
        lightLuxDisplay = lightLuxDisplay ?? '--',
        controllerState = controllerState ?? systemState;
}
