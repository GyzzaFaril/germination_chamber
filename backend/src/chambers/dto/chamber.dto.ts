export type ChamberConnectionStatus =
  | 'online'
  | 'offline'
  | 'unknown'
  | 'inactive';

export interface ChamberDto {
  slaveKey: string;
  displayName: string;
  isActive: boolean;
  connectionStatus: ChamberConnectionStatus;
  lastSeenAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface CreateChamberDto {
  slaveKey: string;
  displayName: string;
  isActive?: boolean;
}

export interface UpdateChamberDto {
  displayName?: string;
  isActive?: boolean;
}

