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
  }) : _lampOn = lampOn;

  /// Status lampu tunggal untuk tampilan UI
  bool get lampOn =>
      _lampOn ?? (lampu1On || lampu2On || lampu3On || lampu4On || lampu5On);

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
  /// Operating Mode: AUTO, Mist Maker: OFF, Blower: ON, Intake: 60%, Exhaust: 50%, Lampu: OFF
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
  /// Operating Mode: MANUAL, Mist Maker: ON, Blower: OFF, Intake: 30%, Exhaust: 40%, Lampu: ON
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
  /// Operating Mode: AUTO, Mist Maker: OFF, Blower: OFF, Intake: 20%, Exhaust: 20%, Lampu: OFF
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
    );
  }
}
