import 'device_mode.dart';

/// Model state untuk kontrol aktuator per chamber/slave
class DeviceControlState {
  final DeviceMode operatingMode;
  final DeviceMode mistMakerMode;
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

  // Status integrasi API / Jaringan
  final bool isLoading;
  final String? errorMessage;
  final String? deliveryStatus;
  final bool? isDelivered;

  // Status Sinkronisasi Mode Operasi (Tahap 4)
  final String modeSyncStatus;
  final int modeVersion;
  final int modeAckVersion;
  final String? modeSyncError;
  final DeviceMode? confirmedOperatingMode;

  // Feedback kondisi aktual fisik aktuator (dari database atau MQTT)
  final bool? mistMakerFeedback;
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
    this.modeSyncStatus = 'DEFAULT_UNCONFIRMED',
    this.modeVersion = 0,
    this.modeAckVersion = 0,
    this.modeSyncError,
    this.confirmedOperatingMode,
    this.mistMakerFeedback,
    this.blowerFeedback,
    this.intakeFanFeedback,
    this.exhaustFanFeedback,
    this.lampu1Feedback,
    this.lampu2Feedback,
    this.lampu3Feedback,
    this.lampu4Feedback,
    this.lampu5Feedback,
    this.lastFeedbackReported,
  }) : _lampOn = lampOn;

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

  /// Status apakah seluruh aktuator otomatis dalam mode AUTO
  bool get isAllAuto =>
      mistMakerMode == DeviceMode.auto &&
      blowerMode == DeviceMode.auto &&
      intakeFanMode == DeviceMode.auto &&
      exhaustFanMode == DeviceMode.auto;

  /// Status apakah seluruh aktuator otomatis dalam mode MANUAL
  bool get isAllManual =>
      mistMakerMode == DeviceMode.manual &&
      blowerMode == DeviceMode.manual &&
      intakeFanMode == DeviceMode.manual &&
      exhaustFanMode == DeviceMode.manual;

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
    String? modeSyncStatus,
    int? modeVersion,
    int? modeAckVersion,
    String? modeSyncError,
    bool clearModeSyncError = false,
    DeviceMode? confirmedOperatingMode,
    bool clearConfirmedOperatingMode = false,
    bool? mistMakerFeedback,
    bool? blowerFeedback,
    int? intakeFanFeedback,
    int? exhaustFanFeedback,
    bool? lampu1Feedback,
    bool? lampu2Feedback,
    bool? lampu3Feedback,
    bool? lampu4Feedback,
    bool? lampu5Feedback,
    DateTime? lastFeedbackReported,
  }) {
    return DeviceControlState(
      operatingMode: operatingMode ?? this.operatingMode,
      mistMakerMode: mistMakerMode ?? this.mistMakerMode,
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
      modeSyncStatus: modeSyncStatus ?? this.modeSyncStatus,
      modeVersion: modeVersion ?? this.modeVersion,
      modeAckVersion: modeAckVersion ?? this.modeAckVersion,
      modeSyncError: clearModeSyncError ? null : (modeSyncError ?? this.modeSyncError),
      confirmedOperatingMode: clearConfirmedOperatingMode
          ? null
          : (confirmedOperatingMode ?? this.confirmedOperatingMode),
      mistMakerFeedback: mistMakerFeedback ?? this.mistMakerFeedback,
      blowerFeedback: blowerFeedback ?? this.blowerFeedback,
      intakeFanFeedback: intakeFanFeedback ?? this.intakeFanFeedback,
      exhaustFanFeedback: exhaustFanFeedback ?? this.exhaustFanFeedback,
      lampu1Feedback: lampu1Feedback ?? this.lampu1Feedback,
      lampu2Feedback: lampu2Feedback ?? this.lampu2Feedback,
      lampu3Feedback: lampu3Feedback ?? this.lampu3Feedback,
      lampu4Feedback: lampu4Feedback ?? this.lampu4Feedback,
      lampu5Feedback: lampu5Feedback ?? this.lampu5Feedback,
      lastFeedbackReported: lastFeedbackReported ?? this.lastFeedbackReported,
    );
  }
}
