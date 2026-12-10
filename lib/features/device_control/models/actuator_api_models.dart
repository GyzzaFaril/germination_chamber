/// Model DTO untuk target perintah aktuator yang tersimpan di database
class ActuatorCommandsModel {
  final String operatingMode;
  final int modeVersion;
  final int modeAckVersion;
  final String modeSyncStatus;
  final String? modeSyncError;
  final DateTime? modeSyncRequestedAt;
  final String mistMakerMode;
  final String ledHeaterMode;
  final String fanMode;
  final bool mistMakerCommand;
  final String blowerMode;
  final bool blowerCommand;
  final String intakeFanMode;
  final int intakeFanSpeed;
  final String exhaustFanMode;
  final int exhaustFanSpeed;
  final bool lampu1Command;
  final bool lampu2Command;
  final bool lampu3Command;
  final bool lampu4Command;
  final bool lampu5Command;
  // Schema v2 hardware fields
  final bool ledHeaterCommand;
  final bool? _explicitLedHeaterCommand;
  final int fanSpeed;
  final String? lastCommandId;
  final String? lastCommandStatus;
  final String? lastCommandError;
  final DateTime? updatedAt;

  const ActuatorCommandsModel({
    required this.operatingMode,
    this.modeVersion = 0,
    this.modeAckVersion = 0,
    this.modeSyncStatus = 'DEFAULT_UNCONFIRMED',
    this.modeSyncError,
    this.modeSyncRequestedAt,
    required this.mistMakerMode,
    String? ledHeaterMode,
    String? fanMode,
    required this.mistMakerCommand,
    required this.blowerMode,
    required this.blowerCommand,
    required this.intakeFanMode,
    required this.intakeFanSpeed,
    required this.exhaustFanMode,
    required this.exhaustFanSpeed,
    required this.lampu1Command,
    required this.lampu2Command,
    required this.lampu3Command,
    required this.lampu4Command,
    required this.lampu5Command,
    bool? ledHeaterCommand,
    int? fanSpeed,
    this.lastCommandId,
    this.lastCommandStatus,
    this.lastCommandError,
    this.updatedAt,
  })  : ledHeaterMode = ledHeaterMode ?? operatingMode,
        fanMode = fanMode ?? intakeFanMode,
        _explicitLedHeaterCommand = ledHeaterCommand,
        ledHeaterCommand = ledHeaterCommand ?? lampu1Command,
        fanSpeed = fanSpeed ?? intakeFanSpeed;

  bool get lampCommand =>
      lampu1Command ||
      lampu2Command ||
      lampu3Command ||
      lampu4Command ||
      lampu5Command;

  /// Mengutamakan field v2 `ledHeaterCommand` bila tersedia di payload REST, fallback ke legacy `lampCommand`
  bool get resolvedLedHeaterCommand => _explicitLedHeaterCommand ?? lampCommand;

  factory ActuatorCommandsModel.fromJson(Map<String, dynamic> json) {
    return ActuatorCommandsModel(
      operatingMode: json['operatingMode'] as String? ?? 'auto',
      modeVersion: (json['modeVersion'] as num?)?.toInt() ?? 0,
      modeAckVersion: (json['modeAckVersion'] as num?)?.toInt() ?? 0,
      modeSyncStatus: json['modeSyncStatus'] as String? ?? 'DEFAULT_UNCONFIRMED',
      modeSyncError: json['modeSyncError'] as String?,
      modeSyncRequestedAt: json['modeSyncRequestedAt'] != null
          ? DateTime.tryParse(json['modeSyncRequestedAt'].toString())
          : null,
      mistMakerMode: json['mistMakerMode'] as String? ?? 'auto',
      ledHeaterMode: json['ledHeaterMode'] as String?,
      fanMode: json['fanMode'] as String?,
      mistMakerCommand: json['mistMakerCommand'] as bool? ?? false,
      blowerMode: json['blowerMode'] as String? ?? 'auto',
      blowerCommand: json['blowerCommand'] as bool? ?? false,
      intakeFanMode: json['intakeFanMode'] as String? ?? 'auto',
      intakeFanSpeed: (json['intakeFanSpeed'] as num?)?.toInt() ?? 60,
      exhaustFanMode: json['exhaustFanMode'] as String? ?? 'auto',
      exhaustFanSpeed: (json['exhaustFanSpeed'] as num?)?.toInt() ?? 50,
      lampu1Command: json['lampu1Command'] as bool? ?? false,
      lampu2Command: json['lampu2Command'] as bool? ?? false,
      lampu3Command: json['lampu3Command'] as bool? ?? false,
      lampu4Command: json['lampu4Command'] as bool? ?? false,
      lampu5Command: json['lampu5Command'] as bool? ?? false,
      ledHeaterCommand: json['ledHeaterCommand'] as bool?,
      fanSpeed: (json['fanSpeed'] as num?)?.toInt(),
      lastCommandId: json['lastCommandId'] as String?,
      lastCommandStatus: json['lastCommandStatus'] as String?,
      lastCommandError: json['lastCommandError'] as String?,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }
}

/// Target aktuator yang dievaluasi oleh logika kontrol ESP32 (`feedback.requestedActuators`)
/// Terpisah dari output fisik aktual (`ledHeaterState`, `mistMakerState`, `fanSpeed`) saat dry-run atau override.
class RequestedActuatorsModel {
  final bool? ledHeater;
  final bool? mistMaker;
  final int? fanSpeed;

  const RequestedActuatorsModel({
    this.ledHeater,
    this.mistMaker,
    this.fanSpeed,
  });

  factory RequestedActuatorsModel.fromJson(Map<String, dynamic> json) {
    return RequestedActuatorsModel(
      ledHeater: json['ledHeater'] as bool?,
      mistMaker: json['mistMaker'] as bool?,
      fanSpeed: (json['fanSpeed'] as num?)?.toInt(),
    );
  }
}

/// Mode independen masing-masing aktuator yang dilaporkan ESP32 (`feedback.actuatorModes`)
class ReportedActuatorModesModel {
  final String? mistMaker;
  final String? ledHeater;
  final String? fan;

  const ReportedActuatorModesModel({
    this.mistMaker,
    this.ledHeater,
    this.fan,
  });

  factory ReportedActuatorModesModel.fromJson(Map<String, dynamic> json) {
    return ReportedActuatorModesModel(
      mistMaker: (json['mistMaker'] as String?)?.trim().toUpperCase(),
      ledHeater: (json['ledHeater'] as String?)?.trim().toUpperCase(),
      fan: (json['fan'] as String?)?.trim().toUpperCase(),
    );
  }
}

/// Model DTO untuk feedback kondisi aktual perangkat/relay
class ActuatorFeedbackModel {
  final bool mistMakerState;
  final bool blowerState;
  final int intakeFanSpeed;
  final int exhaustFanSpeed;
  final bool lampu1State;
  final bool lampu2State;
  final bool lampu3State;
  final bool lampu4State;
  final bool lampu5State;
  // Schema v2 hardware fields
  final bool ledHeaterState;
  final int fanSpeed;
  final String? controllerMode;
  final String? controllerState;
  final bool safetyOverride;
  final bool? physicalOutputsEnabled;
  final RequestedActuatorsModel? requestedActuators;
  final int? mistCooldownRemainingSec;
  final int? mistOnElapsedSec;
  final ReportedActuatorModesModel? actuatorModes;
  final DateTime? lastReported;

  const ActuatorFeedbackModel({
    required this.mistMakerState,
    required this.blowerState,
    required this.intakeFanSpeed,
    required this.exhaustFanSpeed,
    required this.lampu1State,
    required this.lampu2State,
    required this.lampu3State,
    required this.lampu4State,
    required this.lampu5State,
    bool? ledHeaterState,
    int? fanSpeed,
    this.controllerMode,
    this.controllerState,
    this.safetyOverride = false,
    this.physicalOutputsEnabled,
    this.requestedActuators,
    this.mistCooldownRemainingSec,
    this.mistOnElapsedSec,
    this.actuatorModes,
    this.lastReported,
  })  : ledHeaterState = ledHeaterState ?? lampu1State,
        fanSpeed = fanSpeed ?? intakeFanSpeed;

  bool get lampState =>
      lampu1State ||
      lampu2State ||
      lampu3State ||
      lampu4State ||
      lampu5State;

  factory ActuatorFeedbackModel.fromJson(Map<String, dynamic> json) {
    return ActuatorFeedbackModel(
      mistMakerState: json['mistMakerState'] as bool? ?? false,
      blowerState: json['blowerState'] as bool? ?? false,
      intakeFanSpeed: (json['intakeFanSpeed'] as num?)?.toInt() ?? 0,
      exhaustFanSpeed: (json['exhaustFanSpeed'] as num?)?.toInt() ?? 0,
      lampu1State: json['lampu1State'] as bool? ?? false,
      lampu2State: json['lampu2State'] as bool? ?? false,
      lampu3State: json['lampu3State'] as bool? ?? false,
      lampu4State: json['lampu4State'] as bool? ?? false,
      lampu5State: json['lampu5State'] as bool? ?? false,
      ledHeaterState: json['ledHeaterState'] as bool?,
      fanSpeed: (json['fanSpeed'] as num?)?.toInt(),
      controllerMode: json['controllerMode'] as String?,
      controllerState: json['controllerState'] as String?,
      safetyOverride: json['safetyOverride'] as bool? ?? false,
      physicalOutputsEnabled: json['physicalOutputsEnabled'] as bool?,
      requestedActuators: json['requestedActuators'] is Map<String, dynamic>
          ? RequestedActuatorsModel.fromJson(
              json['requestedActuators'] as Map<String, dynamic>,
            )
          : null,
      mistCooldownRemainingSec: (json['mistCooldownRemainingSec'] as num?)?.toInt(),
      mistOnElapsedSec: (json['mistOnElapsedSec'] as num?)?.toInt(),
      actuatorModes: json['actuatorModes'] is Map<String, dynamic>
          ? ReportedActuatorModesModel.fromJson(
              json['actuatorModes'] as Map<String, dynamic>,
            )
          : null,
      lastReported: json['lastReported'] != null
          ? DateTime.tryParse(json['lastReported'].toString())
          : null,
    );
  }
}

/// Respon lengkap GET /api/chambers/:slaveKey/actuators
class ActuatorsGetResponse {
  final String slaveKey;
  final ActuatorCommandsModel commands;
  final ActuatorFeedbackModel feedback;

  const ActuatorsGetResponse({
    required this.slaveKey,
    required this.commands,
    required this.feedback,
  });

  factory ActuatorsGetResponse.fromJson(Map<String, dynamic> json) {
    return ActuatorsGetResponse(
      slaveKey: json['slaveKey'] as String? ?? '',
      commands: ActuatorCommandsModel.fromJson(
        (json['commands'] as Map<String, dynamic>?) ?? {},
      ),
      feedback: ActuatorFeedbackModel.fromJson(
        (json['feedback'] as Map<String, dynamic>?) ?? {},
      ),
    );
  }
}

/// Request body untuk POST /api/chambers/:slaveKey/actuators
class ActuatorCommandRequest {
  /// Batas panjang maksimum command_id lintas layer (1..39 karakter)
  static const int maxCommandIdLength = 39;

  final String? commandId;
  final String? actuator;
  final dynamic value;
  final String? mode;

  const ActuatorCommandRequest({
    this.commandId,
    this.actuator,
    this.value,
    this.mode,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (commandId != null) map['command_id'] = commandId!.trim();
    if (actuator != null) map['actuator'] = actuator;
    if (value != null) map['value'] = value;
    if (mode != null) map['mode'] = mode;
    return map;
  }
}

/// Respon POST /api/chambers/:slaveKey/actuators
class ActuatorPostResponse {
  final bool success;
  final String slaveKey;
  final bool published;
  final String? commandId;
  final String? commandStatus;
  final String message;
  final Map<String, dynamic>? mqttPayload;
  final ActuatorCommandsModel commands;

  const ActuatorPostResponse({
    required this.success,
    required this.slaveKey,
    required this.published,
    this.commandId,
    this.commandStatus,
    required this.message,
    this.mqttPayload,
    required this.commands,
  });

  factory ActuatorPostResponse.fromJson(Map<String, dynamic> json) {
    return ActuatorPostResponse(
      success: json['success'] as bool? ?? false,
      slaveKey: json['slaveKey'] as String? ?? '',
      published: json['published'] as bool? ?? false,
      commandId: json['commandId'] as String?,
      commandStatus: json['commandStatus'] as String?,
      message: json['message'] as String? ?? '',
      mqttPayload: json['mqttPayload'] as Map<String, dynamic>?,
      commands: ActuatorCommandsModel.fromJson(
        (json['commands'] as Map<String, dynamic>?) ?? {},
      ),
    );
  }
}
