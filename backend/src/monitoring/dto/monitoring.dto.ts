import { BadRequestException } from '@nestjs/common';

export type HistoryRange = '1h' | '6h' | '24h' | '7d';

export interface HistoryRangeConfig {
  range: HistoryRange;
  durationSeconds: number;
  bucketSeconds: number;
  label: string;
}

export const RANGE_CONFIGS: Record<HistoryRange, HistoryRangeConfig> = {
  '1h': {
    range: '1h',
    durationSeconds: 3600,
    bucketSeconds: 60, // 1 menit per bucket (maks 60 data points)
    label: '1 Jam',
  },
  '6h': {
    range: '6h',
    durationSeconds: 6 * 3600,
    bucketSeconds: 300, // 5 menit per bucket (maks 72 data points)
    label: '6 Jam',
  },
  '24h': {
    range: '24h',
    durationSeconds: 24 * 3600,
    bucketSeconds: 900, // 15 menit per bucket (maks 96 data points)
    label: '24 Jam',
  },
  '7d': {
    range: '7d',
    durationSeconds: 7 * 86400,
    bucketSeconds: 7200, // 2 jam per bucket (maks 84 data points)
    label: '7 Hari',
  },
};

export function normalizeRange(rawRange?: string): HistoryRange {
  if (!rawRange) {
    return '24h';
  }
  const clean = rawRange.trim().toLowerCase();
  if (clean === '1h' || clean === '6h' || clean === '24h' || clean === '7d') {
    return clean as HistoryRange;
  }
  throw new BadRequestException(
    `Rentang waktu '${rawRange}' tidak valid. Gunakan salah satu dari: 1h, 6h, 24h, atau 7d.`,
  );
}

export interface LatestTelemetryDto {
  slaveKey: string;
  suhu1: number | null;
  suhu2: number | null;
  suhuAvg: number | null;
  kelembaban1: number | null;
  kelembaban2: number | null;
  kelembabanAvg: number | null;
  cahayaRawClear: number | null;
  waterLevel: number | null;
  // Schema v2 hardware fields
  lightLux?: number | null;
  soilMoistureRaw?: number | null;
  soilMoisturePercent?: number | null;
  aht20Valid?: boolean | null;
  bh1750Valid?: boolean | null;
  soilValid?: boolean | null;
  schemaVersion?: number;
  recordedAt: string;
}

export interface TelemetryPointDto {
  timestamp: string;
  suhu1: number | null;
  suhu2: number | null;
  suhuAvg: number | null;
  kelembaban1: number | null;
  kelembaban2: number | null;
  kelembabanAvg: number | null;
  cahayaRawClear: number | null;
  lightLux: number | null;
  soilMoistureRaw: number | null;
  waterLevel: number | null;
  sampleCount: number;
}

export interface TelemetryHistoryDto {
  slaveKey: string;
  range: HistoryRange;
  bucketSeconds: number;
  count: number;
  data: TelemetryPointDto[];
}

export interface LatestSpectralDto {
  slaveKey: string;
  f1_415nm: number;
  f2_445nm: number;
  f3_480nm: number;
  f4_515nm: number;
  f5_555nm: number;
  f6_590nm: number;
  f7_630nm: number;
  f8_680nm: number;
  clearChannel: number;
  nirChannel: number;
  recordedAt: string;
}

export interface SpectralPointDto {
  timestamp: string;
  f1_415nm: number;
  f2_445nm: number;
  f3_480nm: number;
  f4_515nm: number;
  f5_555nm: number;
  f6_590nm: number;
  f7_630nm: number;
  f8_680nm: number;
  clearChannel: number;
  nirChannel: number;
  sampleCount: number;
}

export interface SpectralHistoryDto {
  slaveKey: string;
  range: HistoryRange;
  bucketSeconds: number;
  count: number;
  data: SpectralPointDto[];
}

export interface TelemetryReadingRowDto {
  id: number;
  slaveKey: string;
  suhu1: number | null;
  suhu2: number | null;
  suhuAvg: number | null;
  kelembaban1: number | null;
  kelembaban2: number | null;
  kelembabanAvg: number | null;
  cahayaRawClear: number | null;
  waterLevel: number | null;
  lightLux?: number | null;
  soilMoistureRaw?: number | null;
  soilMoisturePercent?: number | null;
  aht20Valid?: boolean | null;
  bh1750Valid?: boolean | null;
  soilValid?: boolean | null;
  schemaVersion?: number;
  recordedAt: string;
}
