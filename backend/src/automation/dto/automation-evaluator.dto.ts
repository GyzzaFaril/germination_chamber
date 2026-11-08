import type { ActuatorCommandState } from '../../actuators/dto/actuator.dto.js';
import type { SetpointResponseDto } from '../../setpoints/dto/setpoint.dto.js';
import type {
  AutomationRulesConfig,
  EvaluationStatus,
} from '../interfaces/automation-rules.interface.js';

export interface TelemetrySnapshotDto {
  suhu1?: number;
  suhu2?: number;
  suhuAvg?: number;
  kelembaban1?: number;
  kelembaban2?: number;
  kelembabanAvg?: number;
  cahayaRawClear?: number;
  waterLevel?: number;
  recordedAt: Date | string | number;
}

export interface EvaluationContextDto {
  slaveKey: string;
  chamberActive: boolean;
  telemetry: TelemetrySnapshotDto | null;
  setpoint: SetpointResponseDto | null;
  currentCommands: ActuatorCommandState;
  evaluationTime?: Date | string | number;
  rulesConfig?: Partial<AutomationRulesConfig>;
}

export interface EvaluationDecisionDto {
  slaveKey: string;
  status: EvaluationStatus;
  hasChanges: boolean;
  proposedCommands: ActuatorCommandState;
  reasons: string[];
  evaluatedAt: string;
}
