export type ModeSyncStatus =
  | 'DEFAULT_UNCONFIRMED'
  | 'PENDING'
  | 'IN_SYNC'
  | 'REJECTED'
  | 'FAILED'
  | 'TIMEOUT';

export interface ActuatorCommandState {
  operatingMode: 'auto' | 'manual';
  modeVersion?: number;
  modeAckVersion?: number;
  modeSyncStatus?: ModeSyncStatus;
  modeSyncError?: string | null;
  modeSyncRequestedAt?: string | null;
  mistMakerMode: 'auto' | 'manual';
  mistMakerCommand: boolean;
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
  updatedAt: string;
}

export interface ModeMqttPayload {
  slaveKey: string;
  mode: 'auto' | 'manual';
  version: number;
  timestamp: number;
}

export interface ModeAckDto {
  slaveKey: string;
  type?: string;
  mode: 'auto' | 'manual';
  version: number;
  accepted: boolean;
  persistedNvs?: boolean;
  errorReason?: string;
  timestamp?: number;
}

export interface ActuatorFeedbackState {
  mistMakerState: boolean;
  blowerState: boolean;
  intakeFanSpeed: number;
  exhaustFanSpeed: number;
  lampu1State: boolean;
  lampu2State: boolean;
  lampu3State: boolean;
  lampu4State: boolean;
  lampu5State: boolean;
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
  message: string;
  mqttPayload: Record<string, unknown> | null;
  commands: ActuatorCommandState;
}

export interface UpdateActuatorDto {
  // Format 1: Target-based
  actuator?: string;
  value?: unknown;
  mode?: string;

  // Format 2: Direct / Batch field properties
  operatingMode?: string;
  operating_mode?: string;

  mistMakerMode?: string;
  mist_maker_mode?: string;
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
