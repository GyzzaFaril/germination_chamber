import 'package:flutter/material.dart';
import '../models/actuator_api_models.dart';
import '../models/device_control_state.dart';
import '../models/device_mode.dart';
import 'actuator_api_service.dart';

/// Controller terpusat untuk state Device Control berbasis ChangeNotifier.
/// Mengelola status target perintah, feedback fisik, dan sinkronisasi REST API per slaveKey.
class DeviceControlController extends ChangeNotifier {
  ActuatorApiService? apiService;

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

  /// Mengambil target perintah tersimpan dan feedback terakhir dari backend: GET /api/chambers/:slaveKey/actuators
  Future<bool> fetchActuators(String slaveKey) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);

    if (apiService == null) return false;

    _states[eff] = current.copyWith(isLoading: true, clearErrorMessage: true);
    notifyListeners();

    final result = await apiService!.fetchActuators(eff);

    if (result.isSuccess && result.dataOrNull != null) {
      final data = result.dataOrNull!;
      final cmd = data.commands;
      final fb = data.feedback;

      _states[eff] = current.copyWith(
        isLoading: false,
        clearErrorMessage: true,
        operatingMode: cmd.operatingMode == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto,
        mistMakerMode: cmd.mistMakerMode == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto,
        mistMakerOn: cmd.mistMakerCommand,
        blowerMode: cmd.blowerMode == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto,
        blowerOn: cmd.blowerCommand,
        intakeFanMode: cmd.intakeFanMode == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto,
        intakeFanSpeed: cmd.intakeFanSpeed,
        exhaustFanMode: cmd.exhaustFanMode == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto,
        exhaustFanSpeed: cmd.exhaustFanSpeed,
        lampu1On: cmd.lampu1Command,
        lampu2On: cmd.lampu2Command,
        lampu3On: cmd.lampu3Command,
        lampu4On: cmd.lampu4Command,
        lampu5On: cmd.lampu5Command,
        lampOn: cmd.lampCommand,
        // Mode synchronization state (Tahap 4)
        modeVersion: cmd.modeVersion,
        modeAckVersion: cmd.modeAckVersion,
        modeSyncStatus: cmd.modeSyncStatus,
        modeSyncError: cmd.modeSyncError,
        confirmedOperatingMode: cmd.modeSyncStatus == 'IN_SYNC'
            ? (cmd.operatingMode == 'manual' ? DeviceMode.manual : DeviceMode.auto)
            : null,
        // Feedback fisik
        mistMakerFeedback: fb.mistMakerState,
        blowerFeedback: fb.blowerState,
        intakeFanFeedback: fb.intakeFanSpeed,
        exhaustFanFeedback: fb.exhaustFanSpeed,
        lampu1Feedback: fb.lampu1State,
        lampu2Feedback: fb.lampu2State,
        lampu3Feedback: fb.lampu3State,
        lampu4Feedback: fb.lampu4State,
        lampu5Feedback: fb.lampu5State,
        lastFeedbackReported: fb.lastReported,
      );
      notifyListeners();
      return true;
    } else {
      _states[eff] = current.copyWith(
        isLoading: false,
        errorMessage: (result as dynamic).message as String? ?? 'Gagal memuat status aktuator',
      );
      notifyListeners();
      return false;
    }
  }

  /// Eksekusi pengiriman perintah ke backend dengan penanganan error dan rollback state
  Future<bool> _executeCommand({
    required String slaveKey,
    required DeviceControlState optimisticState,
    required DeviceControlState previousState,
    required ActuatorCommandRequest request,
    required bool syncWithBackend,
  }) async {
    final eff = _effectiveKey(slaveKey);

    // Terapkan optimistic update segera di UI
    _states[eff] = optimisticState;
    notifyListeners();

    if (!syncWithBackend || apiService == null) {
      return true;
    }

    _states[eff] = _states[eff]!.copyWith(isLoading: true, clearErrorMessage: true);
    notifyListeners();

    final result = await apiService!.sendCommand(eff, request);

    if (result.isSuccess && result.dataOrNull != null) {
      final data = result.dataOrNull!;
      final cmd = data.commands;
      _states[eff] = _states[eff]!.copyWith(
        isLoading: false,
        isDelivered: data.published,
        deliveryStatus: data.message,
        clearErrorMessage: true,
        modeVersion: cmd.modeVersion,
        modeAckVersion: cmd.modeAckVersion,
        modeSyncStatus: cmd.modeSyncStatus,
        modeSyncError: cmd.modeSyncError,
        confirmedOperatingMode: cmd.modeSyncStatus == 'IN_SYNC'
            ? (cmd.operatingMode == 'manual' ? DeviceMode.manual : DeviceMode.auto)
            : null,
      );
      notifyListeners();
      return true;
    } else {
      // Rollback jika request HTTP ke backend gagal
      final errorMsg = (result as dynamic).message as String? ?? 'Gagal mengirim perintah aktuator';
      _states[eff] = previousState.copyWith(
        isLoading: false,
        isDelivered: false,
        errorMessage: errorMsg,
      );
      notifyListeners();
      return false;
    }
  }

  /// Mengubah Operating Mode global (AUTO/MANUAL) untuk aktuator otomatis pada slave tertentu.
  /// CATATAN: Lampu adalah MANUAL ONLY dan TIDAK terpengaruh oleh operating mode ini.
  Future<bool> setOperatingMode(
    String slaveKey,
    DeviceMode mode, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(
      operatingMode: mode,
      mistMakerMode: mode,
      blowerMode: mode,
      intakeFanMode: mode,
      exhaustFanMode: mode,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'operating_mode',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur status Mist Maker (ON/OFF)
  Future<bool> setMistMaker(
    String slaveKey,
    bool value, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(mistMakerOn: value);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'mist_maker',
        value: value,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode Mist Maker (AUTO/MANUAL)
  Future<bool> setMistMakerMode(
    String slaveKey,
    DeviceMode mode, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(mistMakerMode: mode);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'mist_maker',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur status Blower (ON/OFF)
  Future<bool> setBlower(
    String slaveKey,
    bool value, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(blowerOn: value);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'blower',
        value: value,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode Blower (AUTO/MANUAL)
  Future<bool> setBlowerMode(
    String slaveKey,
    DeviceMode mode, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(blowerMode: mode);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'blower',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur kecepatan Intake Fan (0 - 100%)
  Future<bool> setIntakeFan(
    String slaveKey,
    num value, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final rounded = value.round();
    final optimistic = current.copyWith(intakeFanSpeed: rounded);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'intake_fan',
        value: rounded,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode Intake Fan (AUTO/MANUAL)
  Future<bool> setIntakeFanMode(
    String slaveKey,
    DeviceMode mode, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(intakeFanMode: mode);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'intake_fan',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur kecepatan Exhaust Fan (0 - 100%)
  Future<bool> setExhaustFan(
    String slaveKey,
    num value, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final rounded = value.round();
    final optimistic = current.copyWith(exhaustFanSpeed: rounded);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'exhaust_fan',
        value: rounded,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode Exhaust Fan (AUTO/MANUAL)
  Future<bool> setExhaustFanMode(
    String slaveKey,
    DeviceMode mode, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(exhaustFanMode: mode);

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'exhaust_fan',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur status Lampu (ON/OFF).
  /// Lampu hanya beroperasi dalam mode Manual.
  Future<bool> setLamp(
    String slaveKey,
    bool value, {
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final optimistic = current.copyWith(
      lampOn: value,
      lampu1On: value,
      lampu2On: value,
      lampu3On: value,
      lampu4On: value,
      lampu5On: value,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        actuator: 'lampu',
        value: value,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Sinkronisasi state dari pembacaan data telemetri feedback aktual (misal MQTT)
  void updateFromActuator(String slaveKey, dynamic actuator) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);

    // Baca nilai feedback fisik jika tersedia
    final bool? mVal = actuator.mistMaker as bool?;
    final bool? bVal = actuator.blower as bool?;
    final int? ifVal = actuator.intakeFan as int?;
    final int? efVal = actuator.exhaustFan as int?;
    final bool? l1Val = actuator.lampu1 as bool?;
    final bool? l2Val = actuator.lampu2 as bool?;
    final bool? l3Val = actuator.lampu3 as bool?;
    final bool? l4Val = actuator.lampu4 as bool?;
    final bool? l5Val = actuator.lampu5 as bool?;
    final bool? lVal = actuator.lampu as bool?;

    _states[eff] = current.copyWith(
      // Pertahankan kompatibilitas tampilan utama
      mistMakerOn: mVal ?? current.mistMakerOn,
      blowerOn: bVal ?? current.blowerOn,
      intakeFanSpeed: ifVal ?? current.intakeFanSpeed,
      exhaustFanSpeed: efVal ?? current.exhaustFanSpeed,
      lampu1On: l1Val ?? current.lampu1On,
      lampu2On: l2Val ?? current.lampu2On,
      lampu3On: l3Val ?? current.lampu3On,
      lampu4On: l4Val ?? current.lampu4On,
      lampu5On: l5Val ?? current.lampu5On,
      lampOn: lVal ?? current.lampOn,
      // Field feedback fisik terpisah
      mistMakerFeedback: mVal ?? current.mistMakerFeedback,
      blowerFeedback: bVal ?? current.blowerFeedback,
      intakeFanFeedback: ifVal ?? current.intakeFanFeedback,
      exhaustFanFeedback: efVal ?? current.exhaustFanFeedback,
      lampu1Feedback: l1Val ?? current.lampu1Feedback,
      lampu2Feedback: l2Val ?? current.lampu2Feedback,
      lampu3Feedback: l3Val ?? current.lampu3Feedback,
      lampu4Feedback: l4Val ?? current.lampu4Feedback,
      lampu5Feedback: l5Val ?? current.lampu5Feedback,
      lastFeedbackReported: DateTime.now(),
    );
    notifyListeners();
  }

  /// Reset seluruh state aktuator ke konfigurasi default mock awal
  void resetToDefault() {
    _initStates();
    notifyListeners();
  }
}
