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
}

export interface SetpointMqttPayload {
  version: number;
  timestamp: number;
  slaveKey: string;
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
    intakeFanSpeed: number;
    exhaustFanSpeed: number;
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
