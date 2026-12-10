export type ModeSyncStatus =
  | 'DEFAULT_UNCONFIRMED'
  | 'PENDING'
  | 'IN_SYNC'
  | 'REJECTED'
  | 'FAILED'
  | 'TIMEOUT';

export type CommandStatus =
  | 'PENDING'
  | 'APPLIED'
  | 'REJECTED'
  | 'FAILED'
  | 'TIMEOUT';

export interface CommandAckDto {
  slaveKey: string;
  type?: string;
  command_id: string;
  accepted: boolean;
  errorReason?: string;
  timestamp?: number;
}

export interface ActuatorCommandState {
  operatingMode: 'auto' | 'manual';
  modeVersion?: number;
  modeAckVersion?: number;
  modeSyncStatus?: ModeSyncStatus;
  modeSyncError?: string | null;
  modeSyncRequestedAt?: string | null;
  mistMakerMode: 'auto' | 'manual';
  ledHeaterMode?: 'auto' | 'manual';
  fanMode?: 'auto' | 'manual';
  mistMakerCommand: boolean;
  ledHeaterCommand?: boolean;
  fanSpeed?: number;
  blowerMode: 'auto' | 'manual';
  blowerCommand: boolean;
  intakeFanMode: 'auto' | 'manual';
  intakeFanSpeed: number;
  exhaustFanMode: 'auto' | 'manual';
  exhaustFanSpeed: number;
  lampu1Command: boolean;
  lampu2Command: boolean;
  lampu3Command: boolean;
  lampu4Command: boolean;
  lampu5Command: boolean;
  lastCommandId?: string | null;
  lastCommandStatus?: CommandStatus | null;
  lastCommandError?: string | null;
  updatedAt: string;
}

export interface ModeMqttPayload {
  command_id?: string;
  slaveKey: string;
  actuator?: 'mist_maker' | 'led_heater' | 'fan' | 'all';
  mode: 'auto' | 'manual' | 'AUTO' | 'MANUAL';
  version: number;
  timestamp: number;
}

export interface ModeAckDto {
  slaveKey: string;
  type?: string;
  actuator?: string;
  command_id?: string;
  mode: 'auto' | 'manual' | 'AUTO' | 'MANUAL';
  version: number;
  accepted: boolean;
  persistedNvs?: boolean;
  physical_outputs_enabled?: boolean;
  dry_run?: boolean;
  errorReason?: string;
  timestamp?: number;
}

export type CommandAuditActionType =
  | 'MODE_CHANGE'
  | 'MANUAL_COMMAND'
  | 'SETPOINT_UPDATE';

export interface CommandAuditLogRecord {
  id: number;
  slaveKey: string;
  commandId: string | null;
  actionType: CommandAuditActionType;
  actuator: string;
  requestedValue: string;
  status: CommandStatus;
  errorReason: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface ActuatorFeedbackState {
  mistMakerState: boolean;
  ledHeaterState?: boolean;
  fanSpeed?: number;
  blowerState: boolean;
  intakeFanSpeed: number;
  exhaustFanSpeed: number;
  lampu1State: boolean;
  lampu2State: boolean;
  lampu3State: boolean;
  lampu4State: boolean;
  lampu5State: boolean;
  controllerMode?: string | null;
  controllerState?: string | null;
  safetyOverride?: boolean;
  physicalOutputsEnabled?: boolean | null;
  requestedActuators?: {
    ledHeater: boolean | null;
    mistMaker: boolean | null;
    fanSpeed: number | null;
  } | null;
  mistCooldownRemainingSec?: number | null;
  mistOnElapsedSec?: number | null;
  actuatorModes?: {
    mistMaker: 'AUTO' | 'MANUAL' | null;
    ledHeater: 'AUTO' | 'MANUAL' | null;
    fan: 'AUTO' | 'MANUAL' | null;
  } | null;
  lastReported: string | null;
}

export interface GetActuatorsResponseDto {
  slaveKey: string;
  commands: ActuatorCommandState;
  feedback: ActuatorFeedbackState;
}

export interface PostActuatorResponseDto {
  success: boolean;
  slaveKey: string;
  published: boolean;
  commandId?: string;
  commandStatus?: CommandStatus;
  message: string;
  mqttPayload: Record<string, unknown> | null;
  commands: ActuatorCommandState;
}

export interface UpdateActuatorDto {
  // Format 1: Target-based (v1 & v2)
  command_id?: string;
  commandId?: string;
  actuator?: string;
  value?: unknown;
  mode?: string;
  led_heater?: boolean;
  ledHeater?: boolean;
  fan?: number;
  fan_speed?: number;
  fanSpeed?: number;

  // Format 2: Direct / Batch field properties
  operatingMode?: string;
  operating_mode?: string;

  mistMakerMode?: string;
  mist_maker_mode?: string;
  ledHeaterMode?: string;
  led_heater_mode?: string;
  fanMode?: string;
  fan_mode?: string;
  mistMakerCommand?: boolean;
  mist_maker_command?: boolean;
  mistMaker?: boolean;
  mist_maker?: boolean;

  blowerMode?: string;
  blower_mode?: string;
  blowerCommand?: boolean;
  blower_command?: boolean;
  blower?: boolean;

  intakeFanMode?: string;
  intake_fan_mode?: string;
  intakeFanSpeed?: number;
  intake_fan_speed?: number;
  intakefan?: number;
  intakeFan?: number;

  exhaustFanMode?: string;
  exhaust_fan_mode?: string;
  exhaustFanSpeed?: number;
  exhaust_fan_speed?: number;
  exhaustfan?: number;
  exhaustFan?: number;

  lampuCommand?: boolean;
  lampCommand?: boolean;
  lamp?: boolean;
  lampu?: boolean;

  lampu1Command?: boolean;
  lampu1_command?: boolean;
  lampu1?: boolean;

  lampu2Command?: boolean;
  lampu2_command?: boolean;
  lampu2?: boolean;

  lampu3Command?: boolean;
  lampu3_command?: boolean;
  lampu3?: boolean;

  lampu4Command?: boolean;
  lampu4_command?: boolean;
  lampu4?: boolean;

  lampu5Command?: boolean;
  lampu5_command?: boolean;
  lampu5?: boolean;
}
