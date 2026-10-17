import 'package:flutter/material.dart';
import '../models/device_control_state.dart';
import '../models/device_mode.dart';

/// Controller terpusat untuk state Device Control berbasis ChangeNotifier.
/// Mengelola status aktuator per slaveKey tanpa bercampur antar chamber.
class DeviceControlController extends ChangeNotifier {
  DeviceControlController._() {
    _initStates();
  }

  /// Singleton shared instance
  static final DeviceControlController instance = DeviceControlController._();

  late Map<String, DeviceControlState> _states;

  void _initStates() {
    _states = {
      'slave1': DeviceControlState.defaultSlave1,
      'slave2': DeviceControlState.defaultSlave2,
      'slave3': DeviceControlState.defaultSlave3,
    };
  }

  static String _effectiveKey(String key) {
    if (key == 'chamber-a') return 'slave1';
    if (key == 'chamber-b') return 'slave2';
    if (key == 'chamber-c') return 'slave3';
    return key;
  }

  /// Mengambil state aktuator berdasarkan slaveKey (fallback ke default slave1)
  DeviceControlState getStateForSlave(String slaveKey) {
    final eff = _effectiveKey(slaveKey);
    return _states[eff] ?? DeviceControlState.defaultSlave1;
  }

  /// Kompatibilitas alias untuk pemanggil lama
  DeviceControlState getStateForDevice(String deviceId) =>
      getStateForSlave(deviceId);

  /// Mengubah Operating Mode global (AUTO/MANUAL) untuk aktuator otomatis pada slave tertentu.
  /// CATATAN: Lampu adalah MANUAL ONLY dan TIDAK terpengaruh oleh operating mode ini.
  void setOperatingMode(String slaveKey, DeviceMode mode) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(
      operatingMode: mode,
      mistMakerMode: mode,
      blowerMode: mode,
      intakeFanMode: mode,
      exhaustFanMode: mode,
    );
    notifyListeners();
  }

  /// Mengatur status Mist Maker (ON/OFF)
  void setMistMaker(String slaveKey, bool value) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(mistMakerOn: value);
    notifyListeners();
  }

  /// Mengatur mode Mist Maker (AUTO/MANUAL)
  void setMistMakerMode(String slaveKey, DeviceMode mode) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(mistMakerMode: mode);
    notifyListeners();
  }

  /// Mengatur status Blower (ON/OFF)
  void setBlower(String slaveKey, bool value) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(blowerOn: value);
    notifyListeners();
  }

  /// Mengatur mode Blower (AUTO/MANUAL)
  void setBlowerMode(String slaveKey, DeviceMode mode) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(blowerMode: mode);
    notifyListeners();
  }

  /// Mengatur kecepatan Intake Fan (0 - 100%)
  void setIntakeFan(String slaveKey, num value) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(intakeFanSpeed: value.round());
    notifyListeners();
  }

  /// Mengatur mode Intake Fan (AUTO/MANUAL)
  void setIntakeFanMode(String slaveKey, DeviceMode mode) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(intakeFanMode: mode);
    notifyListeners();
  }

  /// Mengatur kecepatan Exhaust Fan (0 - 100%)
  void setExhaustFan(String slaveKey, num value) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(exhaustFanSpeed: value.round());
    notifyListeners();
  }

  /// Mengatur mode Exhaust Fan (AUTO/MANUAL)
  void setExhaustFanMode(String slaveKey, DeviceMode mode) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(exhaustFanMode: mode);
    notifyListeners();
  }

  /// Mengatur status Lampu (ON/OFF).
  /// Lampu hanya beroperasi dalam mode Manual.
  void setLamp(String slaveKey, bool value) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(
      lampOn: value,
      lampu1On: value,
      lampu2On: value,
      lampu3On: value,
      lampu4On: value,
      lampu5On: value,
    );
    notifyListeners();
  }

  /// Sinkronisasi state dari pembacaan data aktuator realtime (misal MQTT)
  void updateFromActuator(String slaveKey, dynamic actuator) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    _states[eff] = current.copyWith(
      mistMakerOn: actuator.mistMaker as bool?,
      blowerOn: actuator.blower as bool?,
      intakeFanSpeed: actuator.intakeFan as int?,
      exhaustFanSpeed: actuator.exhaustFan as int?,
      lampu1On: actuator.lampu1 as bool?,
      lampu2On: actuator.lampu2 as bool?,
      lampu3On: actuator.lampu3 as bool?,
      lampu4On: actuator.lampu4 as bool?,
      lampu5On: actuator.lampu5 as bool?,
      lampOn: actuator.lampu as bool?,
    );
    notifyListeners();
  }

  /// Reset seluruh state aktuator ke konfigurasi default mock awal
  void resetToDefault() {
    _initStates();
    notifyListeners();
  }
}
