export type SetpointSyncStatus =
  | 'IN_SYNC'
  | 'PENDING'
  | 'REJECTED'
  | 'FAILED'
  | 'TIMEOUT'
  | 'DEFAULT_UNCONFIRMED'
  | 'UNKNOWN';

export interface SetpointResponseDto {
  slaveKey: string;
  tempSetpoint: number;
  tempLower: number;
  tempUpper: number;
  humiditySetpoint: number;
  humidityLower: number;
  humidityUpper: number;
  lightSetpoint: number;
  lightLower: number;
  lightUpper: number;
  intakeFanSpeed: number;
  exhaustFanSpeed: number;
  blowerDelay: number;
  mistOff: number;
  // Schema v2 hardware fields
  fanVentilationSpeed?: number;
  fanCoolingSpeed?: number;
  maxOnDurationSeconds?: number;
  cooldownSeconds?: number;
  updatedAt: string;
  syncStatus?: SetpointSyncStatus;
  activeVersion?: number;
  acknowledgedVersion?: number;
  syncErrorReason?: string;
}

export interface UpdateSetpointDto {
  tempSetpoint?: number;
  tempLower?: number;
  tempUpper?: number;
  humiditySetpoint?: number;
  humidityLower?: number;
  humidityUpper?: number;
  lightSetpoint?: number;
  lightLower?: number;
  lightUpper?: number;
  intakeFanSpeed?: number;
  exhaustFanSpeed?: number;
  blowerDelay?: number;
  mistOff?: number;
  // Schema v2 hardware fields
  fanVentilationSpeed?: number;
  fanCoolingSpeed?: number;
  maxOnDurationSeconds?: number;
  cooldownSeconds?: number;
}

export interface SetpointMqttPayload {
  version: number;
  timestamp: number;
  slaveKey: string;
  temperature?: {
    target: number;
    lower: number;
    upper: number;
  };
  temp: {
    target: number;
    lower: number;
    upper: number;
  };
  humidity: {
    target: number;
    lower: number;
    upper: number;
  };
  light: {
    target: number;
    lower: number;
    upper: number;
  };
  ventilation: {
    fan_ventilation_speed?: number;
    fan_cooling_speed?: number;
    intakeFanSpeed: number;
    exhaustFanSpeed: number;
  };
  mist_maker?: {
    max_on_duration_seconds: number;
    cooldown_seconds: number;
  };
  timing: {
    blowerDelay: number;
    mistOff: number;
  };
}

export interface SetpointAckDto {
  slaveKey: string;
  type: string;
  version: number;
  accepted: boolean;
  persistedNvs: boolean;
  errorReason?: string;
  timestamp?: number;
}
