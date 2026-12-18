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
  final Map<String, DeviceControlState> _pendingRollbackStates = {};
  final Set<String> _fetchingSlaves = {};
  final Set<String> _commandInFlightSlaves = {};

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
  /// Jika [silent] = true (digunakan oleh polling REST berkala), indikator loading tidak dikedipkan
  /// dan request dilewati bila sedang ada pengiriman perintah atau fetch aktif pada chamber yang sama.
  Future<bool> fetchActuators(String slaveKey, {bool silent = false}) async {
    final eff = _effectiveKey(slaveKey);

    if (apiService == null) return false;
    if (_fetchingSlaves.contains(eff)) return false;
    if (silent && _commandInFlightSlaves.contains(eff)) return false;

    _fetchingSlaves.add(eff);
    final current = getStateForSlave(eff);
    if (!silent) {
      _states[eff] = current.copyWith(isLoading: true, clearErrorMessage: true);
      notifyListeners();
    }

    try {
      final result = await apiService!.fetchActuators(eff);

      // Bila selama await berlangsung operator baru saja mengirim perintah manual, jangan timpa state optimistiknya
      if (silent && _commandInFlightSlaves.contains(eff)) {
        return false;
      }

      final latestCurrent = getStateForSlave(eff);

      if (result.isSuccess && result.dataOrNull != null) {
        final data = result.dataOrNull!;
        final cmd = data.commands;
        final fb = data.feedback;

        final repMistMode = _parseReportedMode(fb.actuatorModes?.mistMaker);
        final repLedMode = _parseReportedMode(fb.actuatorModes?.ledHeater);
        final repFanMode = _parseReportedMode(fb.actuatorModes?.fan);

        final cmdMistMode = cmd.mistMakerMode.toLowerCase() == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto;
        final cmdLedMode = cmd.ledHeaterMode.toLowerCase() == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto;
        final cmdFanMode = cmd.fanMode.toLowerCase() == 'manual'
            ? DeviceMode.manual
            : DeviceMode.auto;

        final resolvedMistMode = repMistMode ?? cmdMistMode;
        final resolvedLedMode = repLedMode ?? cmdLedMode;
        final resolvedFanMode = repFanMode ?? cmdFanMode;
        final hasReportedFeedback = fb.lastReported != null;

        final isCmdFailedOrRejected = cmd.lastCommandStatus == 'REJECTED' ||
            cmd.lastCommandStatus == 'TIMEOUT' ||
            cmd.lastCommandStatus == 'FAILED';
        final isModeFailedOrRejected = cmd.modeSyncStatus == 'REJECTED' ||
            cmd.modeSyncStatus == 'TIMEOUT' ||
            cmd.modeSyncStatus == 'FAILED';

        DeviceControlState? rollbackSnapshot;
        if (cmd.lastCommandId != null) {
          if (isCmdFailedOrRejected) {
            rollbackSnapshot =
                _pendingRollbackStates.remove('$eff:${cmd.lastCommandId}');
          } else if (cmd.lastCommandStatus == 'APPLIED') {
            _pendingRollbackStates.remove('$eff:${cmd.lastCommandId}');
          }
        }

        final resolvedMistTarget = rollbackSnapshot != null
            ? rollbackSnapshot.mistMakerOn
            : (isCmdFailedOrRejected && fb.requestedActuators?.mistMaker != null
                ? fb.requestedActuators!.mistMaker!
                : cmd.mistMakerCommand);
        final resolvedLedTarget = rollbackSnapshot != null
            ? rollbackSnapshot.ledHeaterOn
            : (isCmdFailedOrRejected && fb.requestedActuators?.ledHeater != null
                ? fb.requestedActuators!.ledHeater!
                : cmd.resolvedLedHeaterCommand);
        final resolvedFanTarget = rollbackSnapshot != null
            ? rollbackSnapshot.fanSpeed
            : (isCmdFailedOrRejected && fb.requestedActuators?.fanSpeed != null
                ? fb.requestedActuators!.fanSpeed!
                : cmd.fanSpeed);

        final asyncAckError = isCmdFailedOrRejected
            ? cmd.lastCommandError
            : (isModeFailedOrRejected ? cmd.modeSyncError : null);

        _states[eff] = latestCurrent.copyWith(
          isLoading: false,
          errorMessage: asyncAckError,
          clearErrorMessage:
              asyncAckError == null && (!silent || latestCurrent.errorMessage != null),
          hasSyncedModes: true,
          operatingMode: cmd.operatingMode.toLowerCase() == 'manual'
              ? DeviceMode.manual
              : DeviceMode.auto,
          mistMakerMode: resolvedMistMode,
          ledHeaterMode: resolvedLedMode,
          fanMode: resolvedFanMode,
          reportedMistMakerMode: repMistMode,
          reportedLedHeaterMode: repLedMode,
          reportedFanMode: repFanMode,
          clearReportedActuatorModes: fb.actuatorModes == null,
          mistMakerOn: resolvedMistTarget,
          blowerMode: cmd.blowerMode.toLowerCase() == 'manual'
              ? DeviceMode.manual
              : DeviceMode.auto,
          blowerOn: cmd.blowerCommand,
          intakeFanMode: resolvedFanMode,
          intakeFanSpeed: resolvedFanTarget,
          exhaustFanMode: cmd.exhaustFanMode.toLowerCase() == 'manual'
              ? DeviceMode.manual
              : DeviceMode.auto,
          exhaustFanSpeed: cmd.exhaustFanSpeed,
          lampu1On: resolvedLedTarget,
          lampu2On: cmd.lampu2Command,
          lampu3On: cmd.lampu3Command,
          lampu4On: cmd.lampu4Command,
          lampu5On: cmd.lampu5Command,
          lampOn: resolvedLedTarget,
          // Mode synchronization state (Tahap 4)
          modeVersion: cmd.modeVersion,
          modeAckVersion: cmd.modeAckVersion,
          modeSyncStatus: cmd.modeSyncStatus,
          modeSyncError: cmd.modeSyncError,
          clearModeSyncError: cmd.modeSyncError == null,
          confirmedOperatingMode: cmd.modeSyncStatus == 'IN_SYNC'
              ? (cmd.operatingMode.toLowerCase() == 'manual'
                  ? DeviceMode.manual
                  : DeviceMode.auto)
              : null,
          // Target kontrol yang diminta ESP32 (requestedActuators — terpisah dari output fisik!)
          requestedLedHeater: fb.requestedActuators?.ledHeater,
          requestedMistMaker: fb.requestedActuators?.mistMaker,
          requestedFanSpeed: fb.requestedActuators?.fanSpeed,
          clearRequestedActuators: fb.requestedActuators == null,
          // Feedback fisik aktual: hanya diisi bila ESP32 benar-benar pernah melaporkan telemetri (`lastReported != null`)
          mistMakerFeedback: hasReportedFeedback ? fb.mistMakerState : null,
          ledHeaterFeedback: hasReportedFeedback ? fb.ledHeaterState : null,
          fanSpeedFeedback: hasReportedFeedback ? fb.fanSpeed : null,
          blowerFeedback: hasReportedFeedback ? fb.blowerState : null,
          intakeFanFeedback: hasReportedFeedback ? fb.intakeFanSpeed : null,
          exhaustFanFeedback: hasReportedFeedback ? fb.exhaustFanSpeed : null,
          lampu1Feedback: hasReportedFeedback ? fb.lampu1State : null,
          lampu2Feedback: hasReportedFeedback ? fb.lampu2State : null,
          lampu3Feedback: hasReportedFeedback ? fb.lampu3State : null,
          lampu4Feedback: hasReportedFeedback ? fb.lampu4State : null,
          lampu5Feedback: hasReportedFeedback ? fb.lampu5State : null,
          clearPhysicalFeedback: !hasReportedFeedback,
          controllerState: fb.controllerState,
          safetyOverride: fb.safetyOverride,
          physicalOutputsEnabled: fb.physicalOutputsEnabled,
          mistCooldownRemainingSec: fb.mistCooldownRemainingSec,
          mistOnElapsedSec: fb.mistOnElapsedSec,
          lastCommandId: cmd.lastCommandId,
          clearLastCommandId: cmd.lastCommandId == null,
          lastCommandStatus: cmd.lastCommandStatus,
          clearLastCommandStatus: cmd.lastCommandStatus == null,
          lastCommandError: cmd.lastCommandError,
          clearLastCommandError: cmd.lastCommandError == null,
          lastFeedbackReported: fb.lastReported,
        );
        notifyListeners();
        return true;
      } else {
        if (!silent) {
          _states[eff] = latestCurrent.copyWith(
            isLoading: false,
            errorMessage: (result as dynamic).message as String? ??
                'Gagal memuat status aktuator',
          );
          notifyListeners();
        }
        return false;
      }
    } finally {
      _fetchingSlaves.remove(eff);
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

    if (request.commandId != null) {
      final trimmedCid = request.commandId!.trim();
      if (trimmedCid.isEmpty || trimmedCid.length > maxCommandIdLength) {
        _states[eff] = previousState.copyWith(
          isLoading: false,
          isDelivered: false,
          errorMessage:
              "Panjang 'command_id' harus antara 1 hingga $maxCommandIdLength karakter",
        );
        notifyListeners();
        return false;
      }
    }

    // Terapkan optimistic update segera di UI dan simpan snapshot rollback per commandId
    if (request.commandId != null) {
      _pendingRollbackStates['$eff:${request.commandId}'] = previousState;
    }
    _states[eff] = optimisticState;
    notifyListeners();

    if (!syncWithBackend || apiService == null) {
      return true;
    }

    _commandInFlightSlaves.add(eff);
    _states[eff] = _states[eff]!.copyWith(isLoading: true, clearErrorMessage: true);
    notifyListeners();

    final result = await apiService!.sendCommand(eff, request);
    _commandInFlightSlaves.remove(eff);

    if (result.isSuccess && result.dataOrNull != null) {
      final data = result.dataOrNull!;
      final cmd = data.commands;
      final resolvedCmdStatus = data.commandStatus ?? cmd.lastCommandStatus;
      final isRejectedOrFailed = resolvedCmdStatus == 'REJECTED' ||
          resolvedCmdStatus == 'FAILED' ||
          resolvedCmdStatus == 'TIMEOUT';

      if (isRejectedOrFailed) {
        _states[eff] = previousState.copyWith(
          isLoading: false,
          isDelivered: false,
          deliveryStatus: data.message,
          lastCommandId: data.commandId ?? cmd.lastCommandId,
          lastCommandStatus: resolvedCmdStatus,
          lastCommandError: cmd.lastCommandError ?? data.message,
          errorMessage: cmd.lastCommandError ?? data.message,
        );
        notifyListeners();
        return false;
      }

      _states[eff] = _states[eff]!.copyWith(
        isLoading: false,
        isDelivered: data.published,
        deliveryStatus: data.message,
        lastCommandId: data.commandId ?? cmd.lastCommandId,
        lastCommandStatus: resolvedCmdStatus,
        lastCommandError: cmd.lastCommandError,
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
      return data.published;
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
      hasSyncedModes: true,
      operatingMode: mode,
      mistMakerMode: mode,
      ledHeaterMode: mode,
      fanMode: mode,
      reportedMistMakerMode: mode,
      reportedLedHeaterMode: mode,
      reportedFanMode: mode,
      blowerMode: mode,
      intakeFanMode: mode,
      exhaustFanMode: mode,
      intakeFanSpeed: mode == DeviceMode.manual ? 0 : current.intakeFanSpeed,
      exhaustFanSpeed: mode == DeviceMode.manual ? 0 : current.exhaustFanSpeed,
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

  /// Mengatur status Mist Maker (ON/OFF — Hardware v2 Relay CH1 GPIO26)
  Future<bool> setMistMaker(
    String slaveKey,
    bool value, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final cid = commandId ?? _generateCommandId();
    final optimistic = current.copyWith(
      mistMakerOn: value,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'mist_maker',
        value: value,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode independen Mist Maker (AUTO/MANUAL) tanpa mengubah aktuator lain
  Future<bool> setMistMakerMode(
    String slaveKey,
    DeviceMode mode, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final cid = commandId ?? _generateCommandId();
    final optimistic = current.copyWith(
      hasSyncedModes: true,
      mistMakerMode: mode,
      reportedMistMakerMode: mode,
      mistMakerOn: false,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'mist_maker',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode independen LED Heater (AUTO/MANUAL) tanpa mengubah aktuator lain
  Future<bool> setLedHeaterMode(
    String slaveKey,
    DeviceMode mode, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final cid = commandId ?? _generateCommandId();
    final optimistic = current.copyWith(
      hasSyncedModes: true,
      ledHeaterMode: mode,
      reportedLedHeaterMode: mode,
      lampOn: false,
      lampu1On: false,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'led_heater',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur mode independen Fan Group (AUTO/MANUAL).
  /// Kebijakan eksplisit: transisi AUTO -> MANUAL langsung menginisialisasi target PWM ke 0%.
  Future<bool> setFanMode(
    String slaveKey,
    DeviceMode mode, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final cid = commandId ?? _generateCommandId();
    final isEnteringManual = mode == DeviceMode.manual;
    final optimistic = current.copyWith(
      hasSyncedModes: true,
      fanMode: mode,
      reportedFanMode: mode,
      intakeFanMode: mode,
      exhaustFanMode: mode,
      intakeFanSpeed: isEnteringManual ? 0 : current.intakeFanSpeed,
      exhaustFanSpeed: isEnteringManual ? 0 : current.exhaustFanSpeed,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'fan',
        mode: mode == DeviceMode.auto ? 'auto' : 'manual',
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Memproses COMMAND_ACK dan MODE_ACK langsung dari MQTT (tanpa menunggu polling REST)
  void handleIncomingAck(String slaveKey, Map<String, dynamic> ack) {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final type = (ack['type'] as String?)?.trim().toUpperCase() ?? '';
    final accepted = ack['accepted'] == true;
    final commandId = (ack['command_id'] ?? ack['commandId']) as String?;
    final errorReason = ack['errorReason'] as String?;
    final physEnabled = ack['physical_outputs_enabled'] is bool
        ? ack['physical_outputs_enabled'] as bool
        : current.physicalOutputsEnabled;

    if (type == 'COMMAND_ACK') {
      if (!accepted) {
        final rollbackBase =
            (commandId != null ? _pendingRollbackStates.remove('$eff:$commandId') : null) ??
            current;
        _states[eff] = rollbackBase.copyWith(
          isLoading: false,
          lastCommandId: commandId ?? current.lastCommandId,
          lastCommandStatus: 'REJECTED',
          lastCommandError: errorReason ?? 'Perintah ditolak oleh ESP32',
          errorMessage: errorReason ?? 'Perintah ditolak oleh ESP32',
          physicalOutputsEnabled: physEnabled,
        );
      } else {
        if (commandId != null) {
          _pendingRollbackStates.remove('$eff:$commandId');
        }
        _states[eff] = current.copyWith(
          isLoading: false,
          lastCommandId: commandId ?? current.lastCommandId,
          lastCommandStatus: 'APPLIED',
          clearLastCommandError: true,
          clearErrorMessage: true,
          physicalOutputsEnabled: physEnabled,
        );
      }
      notifyListeners();
      return;
    }

    if (type == 'MODE_ACK') {
      final ackVersion = (ack['version'] as num?)?.toInt() ?? current.modeAckVersion;
      if (!accepted) {
        final rollbackBase =
            (commandId != null ? _pendingRollbackStates.remove('$eff:$commandId') : null) ??
            current;
        _states[eff] = rollbackBase.copyWith(
          isLoading: false,
          modeSyncStatus: 'REJECTED',
          modeSyncError: errorReason ?? 'Perubahan mode ditolak oleh ESP32',
          lastCommandId: commandId ?? current.lastCommandId,
          lastCommandStatus: commandId != null ? 'REJECTED' : current.lastCommandStatus,
          lastCommandError: errorReason,
          errorMessage: errorReason ?? 'Perubahan mode ditolak oleh ESP32',
          physicalOutputsEnabled: physEnabled,
        );
      } else {
        if (commandId != null) {
          _pendingRollbackStates.remove('$eff:$commandId');
        }
        final modeStr = (ack['mode'] as String?)?.trim().toUpperCase();
        final resolvedMode = modeStr == 'MANUAL' ? DeviceMode.manual : DeviceMode.auto;
        final actStr = (ack['actuator'] as String?)?.trim().toLowerCase();

        var updated = current.copyWith(
          isLoading: false,
          modeAckVersion: ackVersion,
          modeSyncStatus: 'IN_SYNC',
          clearModeSyncError: true,
          lastCommandId: commandId ?? current.lastCommandId,
          lastCommandStatus: commandId != null ? 'APPLIED' : current.lastCommandStatus,
          clearLastCommandError: true,
          clearErrorMessage: true,
          physicalOutputsEnabled: physEnabled,
        );

        if (actStr == 'mist_maker') {
          updated = updated.copyWith(
            hasSyncedModes: true,
            mistMakerMode: resolvedMode,
            reportedMistMakerMode: resolvedMode,
          );
        } else if (actStr == 'led_heater') {
          updated = updated.copyWith(
            hasSyncedModes: true,
            ledHeaterMode: resolvedMode,
            reportedLedHeaterMode: resolvedMode,
          );
        } else if (actStr == 'fan' || actStr == 'fan_group') {
          updated = updated.copyWith(
            hasSyncedModes: true,
            fanMode: resolvedMode,
            reportedFanMode: resolvedMode,
            intakeFanMode: resolvedMode,
            exhaustFanMode: resolvedMode,
          );
        } else {
          updated = updated.copyWith(
            hasSyncedModes: true,
            operatingMode: resolvedMode,
            mistMakerMode: resolvedMode,
            ledHeaterMode: resolvedMode,
            fanMode: resolvedMode,
            reportedMistMakerMode: resolvedMode,
            reportedLedHeaterMode: resolvedMode,
            reportedFanMode: resolvedMode,
            confirmedOperatingMode: resolvedMode,
          );
        }
        _states[eff] = updated;
      }
      notifyListeners();
    }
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

  static DeviceMode? _parseReportedMode(String? raw) {
    final upper = raw?.trim().toUpperCase();
    if (upper == 'AUTO') return DeviceMode.auto;
    if (upper == 'MANUAL') return DeviceMode.manual;
    return null;
  }

  /// Batas panjang maksimum command_id lintas layer (kompatibel dengan buffer ESP32 char[40] null-terminated)
  static const int maxCommandIdLength = 39;

  static int _commandSeq = 0;

  static String _generateCommandId() {
    _commandSeq = (_commandSeq % 999999) + 1;
    return 'cmd-${DateTime.now().millisecondsSinceEpoch}-$_commandSeq';
  }

  /// Mengatur status LED Heater (Hardware v2 — Relay CH2 GPIO27)
  Future<bool> setLedHeater(
    String slaveKey,
    bool value, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final cid = commandId ?? _generateCommandId();
    final optimistic = current.copyWith(
      lampOn: value,
      lampu1On: value,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'led_heater',
        value: value,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur kecepatan Shared Fan (Hardware v2 — GPIO18 PWM 0-100%, Intake & Exhaust satu grup)
  Future<bool> setFanSpeed(
    String slaveKey,
    num value, {
    String? commandId,
    bool syncWithBackend = true,
  }) async {
    final eff = _effectiveKey(slaveKey);
    final current = getStateForSlave(eff);
    final rounded = value.round().clamp(0, 100);
    final cid = commandId ?? _generateCommandId();
    final optimistic = current.copyWith(
      intakeFanSpeed: rounded,
      exhaustFanSpeed: rounded,
      lastCommandId: cid,
      lastCommandStatus: 'PENDING',
      clearLastCommandError: true,
    );

    return _executeCommand(
      slaveKey: eff,
      optimisticState: optimistic,
      previousState: current,
      request: ActuatorCommandRequest(
        commandId: cid,
        actuator: 'fan',
        value: rounded,
      ),
      syncWithBackend: syncWithBackend,
    );
  }

  /// Mengatur status Lampu (ON/OFF — backward compatibility alias).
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

  /// Sinkronisasi state dari pembacaan data telemetri feedback aktual (misal MQTT v1 & v2)
  void updateFromActuator(
    String slaveKey,
    dynamic actuator, {
    dynamic controller,
    dynamic requestedActuator,
  }) {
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
    bool? ledHeaterVal;
    int? fanSpeedVal;
    try {
      ledHeaterVal = actuator.ledHeater as bool?;
      fanSpeedVal = actuator.fanSpeed as int?;
    } catch (_) {}

    String? ctrlState;
    bool? safetyOverride;
    bool? physEnabled;
    int? mistCooldownSec;
    int? mistElapsedSec;
    DeviceMode? reportedMode;
    DeviceMode? repMistMode;
    DeviceMode? repLedMode;
    DeviceMode? repFanMode;
    if (controller != null) {
      try {
        ctrlState = controller.state as String?;
        safetyOverride = controller.safetyOverride as bool?;
        physEnabled = controller.physicalOutputsEnabled as bool?;
        mistCooldownSec = controller.mistCooldownRemainingSec as int?;
        mistElapsedSec = controller.mistOnElapsedSec as int?;
        final mStr = (controller.mode as String?)?.toUpperCase();
        if (mStr == 'AUTO') reportedMode = DeviceMode.auto;
        if (mStr == 'MANUAL') reportedMode = DeviceMode.manual;
        final mmStr = (controller.mistMakerMode as String?)?.toUpperCase();
        final lhStr = (controller.ledHeaterMode as String?)?.toUpperCase();
        final fnStr = (controller.fanMode as String?)?.toUpperCase();
        if (mmStr == 'AUTO') repMistMode = DeviceMode.auto;
        if (mmStr == 'MANUAL') repMistMode = DeviceMode.manual;
        if (lhStr == 'AUTO') repLedMode = DeviceMode.auto;
        if (lhStr == 'MANUAL') repLedMode = DeviceMode.manual;
        if (fnStr == 'AUTO') repFanMode = DeviceMode.auto;
        if (fnStr == 'MANUAL') repFanMode = DeviceMode.manual;
      } catch (_) {}
    }

    bool? reqLedVal;
    bool? reqMistVal;
    int? reqFanVal;
    if (requestedActuator != null) {
      try {
        reqLedVal = requestedActuator.ledHeater as bool?;
        reqMistVal = requestedActuator.mistMaker as bool?;
        reqFanVal = requestedActuator.fanSpeed as int?;
      } catch (_) {}
    }

    final allImplicitAuto = repMistMode == null &&
        repLedMode == null &&
        repFanMode == null &&
        reportedMode == DeviceMode.auto;

    final effectiveMistMode =
        repMistMode ?? (allImplicitAuto ? DeviceMode.auto : current.mistMakerMode);
    final effectiveLedMode =
        repLedMode ?? (allImplicitAuto ? DeviceMode.auto : current.ledHeaterMode);
    final effectiveFanMode =
        repFanMode ?? (allImplicitAuto ? DeviceMode.auto : current.fanMode);
    final syncFanTarget = effectiveFanMode == DeviceMode.auto;
    final syncMistTarget = effectiveMistMode == DeviceMode.auto;
    final syncLedTarget = effectiveLedMode == DeviceMode.auto;

    _states[eff] = current.copyWith(
      hasSyncedModes: controller != null ? true : current.hasSyncedModes,
      operatingMode: reportedMode ?? current.operatingMode,
      mistMakerMode: effectiveMistMode,
      ledHeaterMode: effectiveLedMode,
      fanMode: effectiveFanMode,
      reportedMistMakerMode: repMistMode ??
          (allImplicitAuto ? DeviceMode.auto : current.reportedMistMakerMode),
      reportedLedHeaterMode: repLedMode ??
          (allImplicitAuto ? DeviceMode.auto : current.reportedLedHeaterMode),
      reportedFanMode: repFanMode ??
          (allImplicitAuto ? DeviceMode.auto : current.reportedFanMode),
      requestedLedHeater: reqLedVal ?? current.requestedLedHeater,
      requestedMistMaker: reqMistVal ?? current.requestedMistMaker,
      requestedFanSpeed: reqFanVal ?? current.requestedFanSpeed,
      blowerMode: reportedMode ?? current.blowerMode,
      intakeFanMode: effectiveFanMode,
      exhaustFanMode: effectiveFanMode,
      mistMakerOn: syncMistTarget ? (mVal ?? current.mistMakerOn) : current.mistMakerOn,
      blowerOn: bVal ?? current.blowerOn,
      intakeFanSpeed:
          syncFanTarget ? (ifVal ?? fanSpeedVal ?? current.intakeFanSpeed) : current.intakeFanSpeed,
      exhaustFanSpeed:
          syncFanTarget ? (efVal ?? fanSpeedVal ?? current.exhaustFanSpeed) : current.exhaustFanSpeed,
      lampu1On: syncLedTarget ? (l1Val ?? ledHeaterVal ?? current.lampu1On) : current.lampu1On,
      lampu2On: l2Val ?? current.lampu2On,
      lampu3On: l3Val ?? current.lampu3On,
      lampu4On: l4Val ?? current.lampu4On,
      lampu5On: l5Val ?? current.lampu5On,
      lampOn: syncLedTarget ? (lVal ?? ledHeaterVal ?? current.lampOn) : current.lampOn,
      mistMakerFeedback: mVal ?? current.mistMakerFeedback,
      ledHeaterFeedback: ledHeaterVal ?? l1Val ?? current.ledHeaterFeedback,
      fanSpeedFeedback: fanSpeedVal ?? ifVal ?? current.fanSpeedFeedback,
      blowerFeedback: bVal ?? current.blowerFeedback,
      intakeFanFeedback: ifVal ?? fanSpeedVal ?? current.intakeFanFeedback,
      exhaustFanFeedback: efVal ?? fanSpeedVal ?? current.exhaustFanFeedback,
      lampu1Feedback: ledHeaterVal ?? l1Val ?? current.lampu1Feedback,
      lampu2Feedback: l2Val ?? current.lampu2Feedback,
      lampu3Feedback: l3Val ?? current.lampu3Feedback,
      lampu4Feedback: l4Val ?? current.lampu4Feedback,
      lampu5Feedback: l5Val ?? current.lampu5Feedback,
      controllerState: ctrlState ?? current.controllerState,
      safetyOverride: safetyOverride ?? current.safetyOverride,
      physicalOutputsEnabled: physEnabled ?? current.physicalOutputsEnabled,
      mistCooldownRemainingSec: mistCooldownSec ?? current.mistCooldownRemainingSec,
      mistOnElapsedSec: mistElapsedSec ?? current.mistOnElapsedSec,
      lastFeedbackReported: DateTime.now(),
    );
    notifyListeners();
  }

  /// Reset seluruh state aktuator ke konfigurasi default mock awal
  void resetToDefault() {
    _pendingRollbackStates.clear();
    _fetchingSlaves.clear();
    _commandInFlightSlaves.clear();
    _initStates();
    notifyListeners();
  }
}
