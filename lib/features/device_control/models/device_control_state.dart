import 'device_mode.dart';

/// Model state untuk kontrol aktuator per chamber/slave
class DeviceControlState {
  final DeviceMode operatingMode;
  final DeviceMode mistMakerMode;
  final DeviceMode ledHeaterMode;
  final DeviceMode fanMode;
  final DeviceMode blowerMode;
  final DeviceMode intakeFanMode;
  final DeviceMode exhaustFanMode;
  final bool mistMakerOn;
  final bool blowerOn;
  final int intakeFanSpeed;
  final int exhaustFanSpeed;
  final bool lampu1On;
  final bool lampu2On;
  final bool lampu3On;
  final bool lampu4On;
  final bool lampu5On;
  final bool? _lampOn;

  // Status integrasi API / Jaringan & Command ACK (v2)
  final bool isLoading;
  final String? errorMessage;
  final String? deliveryStatus;
  final bool? isDelivered;
  final String? lastCommandId;
  final String? lastCommandStatus; // PENDING | APPLIED | REJECTED | FAILED | TIMEOUT
  final String? lastCommandError;

  // Status Sinkronisasi Mode Operasi & Safety Controller (v2)
  final String modeSyncStatus;
  final int modeVersion;
  final int modeAckVersion;
  final String? modeSyncError;
  final DeviceMode? confirmedOperatingMode;
  final String? controllerState;
  final bool safetyOverride;
  final bool? physicalOutputsEnabled;
  final int? mistCooldownRemainingSec;
  final int? mistOnElapsedSec;
  final bool hasSyncedModes;

  // Target aktuator yang diminta logika kontrol ESP32 (`requestedActuators` — terpisah dari kondisi fisik)
  final bool? requestedLedHeater;
  final bool? requestedMistMaker;
  final int? requestedFanSpeed;

  // Mode independen aktuator yang dilaporkan langsung oleh feedback ESP32 (`actuatorModes`)
  final DeviceMode? reportedMistMakerMode;
  final DeviceMode? reportedLedHeaterMode;
  final DeviceMode? reportedFanMode;

  // Feedback kondisi aktual fisik aktuator (dari database atau MQTT)
  final bool? mistMakerFeedback;
  final bool? ledHeaterFeedback;
  final int? fanSpeedFeedback;
  final bool? blowerFeedback;
  final int? intakeFanFeedback;
  final int? exhaustFanFeedback;
  final bool? lampu1Feedback;
  final bool? lampu2Feedback;
  final bool? lampu3Feedback;
  final bool? lampu4Feedback;
  final bool? lampu5Feedback;
  final DateTime? lastFeedbackReported;

  const DeviceControlState({
    this.operatingMode = DeviceMode.auto,
    this.mistMakerMode = DeviceMode.auto,
    DeviceMode? ledHeaterMode,
    DeviceMode? fanMode,
    this.blowerMode = DeviceMode.auto,
    this.intakeFanMode = DeviceMode.auto,
    this.exhaustFanMode = DeviceMode.auto,
    this.mistMakerOn = false,
    this.blowerOn = true,
    this.intakeFanSpeed = 60,
    this.exhaustFanSpeed = 50,
    this.lampu1On = false,
    this.lampu2On = false,
    this.lampu3On = false,
    this.lampu4On = false,
    this.lampu5On = false,
    bool? lampOn,
    this.isLoading = false,
    this.errorMessage,
    this.deliveryStatus,
    this.isDelivered,
    this.lastCommandId,
    this.lastCommandStatus,
    this.lastCommandError,
    this.modeSyncStatus = 'DEFAULT_UNCONFIRMED',
    this.modeVersion = 0,
    this.modeAckVersion = 0,
    this.modeSyncError,
    this.confirmedOperatingMode,
    this.controllerState,
    this.safetyOverride = false,
    this.physicalOutputsEnabled,
    this.mistCooldownRemainingSec,
    this.mistOnElapsedSec,
    this.hasSyncedModes = false,
    this.requestedLedHeater,
    this.requestedMistMaker,
    this.requestedFanSpeed,
    this.reportedMistMakerMode,
    this.reportedLedHeaterMode,
    this.reportedFanMode,
    this.mistMakerFeedback,
    this.ledHeaterFeedback,
    this.fanSpeedFeedback,
    this.blowerFeedback,
    this.intakeFanFeedback,
    this.exhaustFanFeedback,
    this.lampu1Feedback,
    this.lampu2Feedback,
    this.lampu3Feedback,
    this.lampu4Feedback,
    this.lampu5Feedback,
    this.lastFeedbackReported,
  })  : ledHeaterMode = ledHeaterMode ?? operatingMode,
        fanMode = fanMode ?? intakeFanMode,
        _lampOn = lampOn;

  /// Status LED Heater (Hardware v2 — Relay CH2 GPIO27)
  bool get ledHeaterOn => lampOn;

  /// Status Fan grup tunggal (Hardware v2 — Shared PWM GPIO18)
  int get fanSpeed => intakeFanSpeed;

  /// Status lampu tunggal untuk tampilan UI
  bool get lampOn =>
      _lampOn ?? (lampu1On || lampu2On || lampu3On || lampu4On || lampu5On);

  /// Status feedback lampu tunggal untuk tampilan UI
  bool get lampFeedback =>
      lampu1Feedback == true ||
      lampu2Feedback == true ||
      lampu3Feedback == true ||
      lampu4Feedback == true ||
      lampu5Feedback == true;

  /// Status apakah ketiga aktuator v2 berada dalam mode AUTO
  bool get isAllAuto =>
      mistMakerMode == DeviceMode.auto &&
      ledHeaterMode == DeviceMode.auto &&
      fanMode == DeviceMode.auto;

  /// Status apakah ketiga aktuator v2 berada dalam mode MANUAL
  bool get isAllManual =>
      mistMakerMode == DeviceMode.manual &&
      ledHeaterMode == DeviceMode.manual &&
      fanMode == DeviceMode.manual;

  /// Teks status aktual LED Heater berdasarkan feedback ESP32 (bukan sekadar target perintah).
  /// Saat Dry-Run (`physicalOutputsEnabled == false`), output fisik aktual selalu OFF.
  String actualLedHeaterStatusText({required bool allowMockCommandFallback}) {
    if (physicalOutputsEnabled == false) return 'OFF';
    if (ledHeaterFeedback != null) return ledHeaterFeedback! ? 'ON' : 'OFF';
    if (allowMockCommandFallback) return ledHeaterOn ? 'ON' : 'OFF';
    return 'N/A';
  }

  /// Teks status aktual Mist Maker berdasarkan feedback ESP32 (bukan sekadar target perintah).
  String actualMistMakerStatusText({required bool allowMockCommandFallback}) {
    if (physicalOutputsEnabled == false) return 'OFF';
    if (mistMakerFeedback != null) return mistMakerFeedback! ? 'ON' : 'OFF';
    if (allowMockCommandFallback) return mistMakerOn ? 'ON' : 'OFF';
    return 'N/A';
  }

  /// Teks status aktual Fan Group PWM berdasarkan feedback ESP32 (bukan sekadar target perintah).
  String actualFanSpeedStatusText({required bool allowMockCommandFallback}) {
    if (physicalOutputsEnabled == false) return '0 %';
    if (fanSpeedFeedback != null) return '$fanSpeedFeedback %';
    if (allowMockCommandFallback) return '$fanSpeed %';
    return 'N/A';
  }

  /// Default mock state untuk slave1:
  static const DeviceControlState defaultSlave1 = DeviceControlState(
    operatingMode: DeviceMode.auto,
    mistMakerMode: DeviceMode.auto,
    blowerMode: DeviceMode.auto,
    intakeFanMode: DeviceMode.auto,
    exhaustFanMode: DeviceMode.auto,
    mistMakerOn: false,
    blowerOn: true,
    intakeFanSpeed: 60,
    exhaustFanSpeed: 50,
    lampOn: false,
  );

  /// Default mock state untuk slave2:
  static const DeviceControlState defaultSlave2 = DeviceControlState(
    operatingMode: DeviceMode.manual,
    mistMakerMode: DeviceMode.manual,
    blowerMode: DeviceMode.manual,
    intakeFanMode: DeviceMode.manual,
    exhaustFanMode: DeviceMode.manual,
    mistMakerOn: true,
    blowerOn: false,
    intakeFanSpeed: 30,
    exhaustFanSpeed: 40,
    lampOn: true,
  );

  /// Default mock state untuk slave3:
  static const DeviceControlState defaultSlave3 = DeviceControlState(
    operatingMode: DeviceMode.auto,
    mistMakerMode: DeviceMode.auto,
    blowerMode: DeviceMode.auto,
    intakeFanMode: DeviceMode.auto,
    exhaustFanMode: DeviceMode.auto,
    mistMakerOn: false,
    blowerOn: false,
    intakeFanSpeed: 20,
    exhaustFanSpeed: 20,
    lampOn: false,
  );

  // Kompatibilitas alias lama
  static const DeviceControlState defaultChamberA = defaultSlave1;
  static const DeviceControlState defaultChamberB = defaultSlave2;
  static const DeviceControlState defaultChamberC = defaultSlave3;

  DeviceControlState copyWith({
    DeviceMode? operatingMode,
    DeviceMode? mistMakerMode,
    DeviceMode? ledHeaterMode,
    DeviceMode? fanMode,
    DeviceMode? blowerMode,
    DeviceMode? intakeFanMode,
    DeviceMode? exhaustFanMode,
    bool? mistMakerOn,
    bool? blowerOn,
    int? intakeFanSpeed,
    int? exhaustFanSpeed,
    bool? lampu1On,
    bool? lampu2On,
    bool? lampu3On,
    bool? lampu4On,
    bool? lampu5On,
    bool? lampOn,
    bool? isLoading,
    String? errorMessage,
    bool clearErrorMessage = false,
    String? deliveryStatus,
    bool? isDelivered,
    String? lastCommandId,
    bool clearLastCommandId = false,
    String? lastCommandStatus,
    bool clearLastCommandStatus = false,
    String? lastCommandError,
    bool clearLastCommandError = false,
    String? modeSyncStatus,
    int? modeVersion,
    int? modeAckVersion,
    String? modeSyncError,
    bool clearModeSyncError = false,
    DeviceMode? confirmedOperatingMode,
    bool clearConfirmedOperatingMode = false,
    String? controllerState,
    bool? safetyOverride,
    bool? physicalOutputsEnabled,
    int? mistCooldownRemainingSec,
    int? mistOnElapsedSec,
    bool? hasSyncedModes,
    bool? requestedLedHeater,
    bool? requestedMistMaker,
    int? requestedFanSpeed,
    bool clearRequestedActuators = false,
    DeviceMode? reportedMistMakerMode,
    DeviceMode? reportedLedHeaterMode,
    DeviceMode? reportedFanMode,
    bool clearReportedActuatorModes = false,
    bool? mistMakerFeedback,
    bool? ledHeaterFeedback,
    int? fanSpeedFeedback,
    bool? blowerFeedback,
    int? intakeFanFeedback,
    int? exhaustFanFeedback,
    bool? lampu1Feedback,
    bool? lampu2Feedback,
    bool? lampu3Feedback,
    bool? lampu4Feedback,
    bool? lampu5Feedback,
    DateTime? lastFeedbackReported,
    bool clearPhysicalFeedback = false,
  }) {
    return DeviceControlState(
      operatingMode: operatingMode ?? this.operatingMode,
      mistMakerMode: mistMakerMode ?? this.mistMakerMode,
      ledHeaterMode: ledHeaterMode ?? this.ledHeaterMode,
      fanMode: fanMode ?? this.fanMode,
      blowerMode: blowerMode ?? this.blowerMode,
      intakeFanMode: intakeFanMode ?? this.intakeFanMode,
      exhaustFanMode: exhaustFanMode ?? this.exhaustFanMode,
      mistMakerOn: mistMakerOn ?? this.mistMakerOn,
      blowerOn: blowerOn ?? this.blowerOn,
      intakeFanSpeed: intakeFanSpeed ?? this.intakeFanSpeed,
      exhaustFanSpeed: exhaustFanSpeed ?? this.exhaustFanSpeed,
      lampu1On: lampu1On ?? this.lampu1On,
      lampu2On: lampu2On ?? this.lampu2On,
      lampu3On: lampu3On ?? this.lampu3On,
      lampu4On: lampu4On ?? this.lampu4On,
      lampu5On: lampu5On ?? this.lampu5On,
      lampOn: lampOn ?? _lampOn,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      deliveryStatus: deliveryStatus ?? this.deliveryStatus,
      isDelivered: isDelivered ?? this.isDelivered,
      lastCommandId:
          clearLastCommandId ? null : (lastCommandId ?? this.lastCommandId),
      lastCommandStatus: clearLastCommandStatus
          ? null
          : (lastCommandStatus ?? this.lastCommandStatus),
      lastCommandError: clearLastCommandError
          ? null
          : (lastCommandError ?? this.lastCommandError),
      modeSyncStatus: modeSyncStatus ?? this.modeSyncStatus,
      modeVersion: modeVersion ?? this.modeVersion,
      modeAckVersion: modeAckVersion ?? this.modeAckVersion,
      modeSyncError: clearModeSyncError ? null : (modeSyncError ?? this.modeSyncError),
      confirmedOperatingMode: clearConfirmedOperatingMode
          ? null
          : (confirmedOperatingMode ?? this.confirmedOperatingMode),
      controllerState: controllerState ?? this.controllerState,
      safetyOverride: safetyOverride ?? this.safetyOverride,
      physicalOutputsEnabled:
          physicalOutputsEnabled ?? this.physicalOutputsEnabled,
      mistCooldownRemainingSec:
          mistCooldownRemainingSec ?? this.mistCooldownRemainingSec,
      mistOnElapsedSec: mistOnElapsedSec ?? this.mistOnElapsedSec,
      hasSyncedModes: hasSyncedModes ?? this.hasSyncedModes,
      requestedLedHeater: clearRequestedActuators
          ? null
          : (requestedLedHeater ?? this.requestedLedHeater),
      requestedMistMaker: clearRequestedActuators
          ? null
          : (requestedMistMaker ?? this.requestedMistMaker),
      requestedFanSpeed: clearRequestedActuators
          ? null
          : (requestedFanSpeed ?? this.requestedFanSpeed),
      reportedMistMakerMode: clearReportedActuatorModes
          ? null
          : (reportedMistMakerMode ?? this.reportedMistMakerMode),
      reportedLedHeaterMode: clearReportedActuatorModes
          ? null
          : (reportedLedHeaterMode ?? this.reportedLedHeaterMode),
      reportedFanMode: clearReportedActuatorModes
          ? null
          : (reportedFanMode ?? this.reportedFanMode),
      mistMakerFeedback: clearPhysicalFeedback
          ? null
          : (mistMakerFeedback ?? this.mistMakerFeedback),
      ledHeaterFeedback: clearPhysicalFeedback
          ? null
          : (ledHeaterFeedback ?? this.ledHeaterFeedback),
      fanSpeedFeedback: clearPhysicalFeedback
          ? null
          : (fanSpeedFeedback ?? this.fanSpeedFeedback),
      blowerFeedback: clearPhysicalFeedback
          ? null
          : (blowerFeedback ?? this.blowerFeedback),
      intakeFanFeedback: clearPhysicalFeedback
          ? null
          : (intakeFanFeedback ?? this.intakeFanFeedback),
      exhaustFanFeedback: clearPhysicalFeedback
          ? null
          : (exhaustFanFeedback ?? this.exhaustFanFeedback),
      lampu1Feedback: clearPhysicalFeedback
          ? null
          : (lampu1Feedback ?? this.lampu1Feedback),
      lampu2Feedback: clearPhysicalFeedback
          ? null
          : (lampu2Feedback ?? this.lampu2Feedback),
      lampu3Feedback: clearPhysicalFeedback
          ? null
          : (lampu3Feedback ?? this.lampu3Feedback),
      lampu4Feedback: clearPhysicalFeedback
          ? null
          : (lampu4Feedback ?? this.lampu4Feedback),
      lampu5Feedback: clearPhysicalFeedback
          ? null
          : (lampu5Feedback ?? this.lampu5Feedback),
      lastFeedbackReported: clearPhysicalFeedback
          ? null
          : (lastFeedbackReported ?? this.lastFeedbackReported),
    );
  }
}
