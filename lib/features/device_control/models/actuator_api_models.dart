/// Model DTO untuk target perintah aktuator yang tersimpan di database
class ActuatorCommandsModel {
  final String operatingMode;
  final int modeVersion;
  final int modeAckVersion;
  final String modeSyncStatus;
  final String? modeSyncError;
  final DateTime? modeSyncRequestedAt;
  final String mistMakerMode;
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
  final DateTime? updatedAt;

  const ActuatorCommandsModel({
    required this.operatingMode,
    this.modeVersion = 0,
    this.modeAckVersion = 0,
    this.modeSyncStatus = 'DEFAULT_UNCONFIRMED',
    this.modeSyncError,
    this.modeSyncRequestedAt,
    required this.mistMakerMode,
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
    this.updatedAt,
  });

  bool get lampCommand =>
      lampu1Command ||
      lampu2Command ||
      lampu3Command ||
      lampu4Command ||
      lampu5Command;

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
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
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
    this.lastReported,
  });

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
  final String? actuator;
  final dynamic value;
  final String? mode;

  const ActuatorCommandRequest({
    this.actuator,
    this.value,
    this.mode,
  });

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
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
  final String message;
  final Map<String, dynamic>? mqttPayload;
  final ActuatorCommandsModel commands;

  const ActuatorPostResponse({
    required this.success,
    required this.slaveKey,
    required this.published,
    required this.message,
    this.mqttPayload,
    required this.commands,
  });

  factory ActuatorPostResponse.fromJson(Map<String, dynamic> json) {
    return ActuatorPostResponse(
      success: json['success'] as bool? ?? false,
      slaveKey: json['slaveKey'] as String? ?? '',
      published: json['published'] as bool? ?? false,
      message: json['message'] as String? ?? '',
      mqttPayload: json['mqttPayload'] as Map<String, dynamic>?,
      commands: ActuatorCommandsModel.fromJson(
        (json['commands'] as Map<String, dynamic>?) ?? {},
      ),
    );
  }
}
