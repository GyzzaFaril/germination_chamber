import {
  BadRequestException,
  Injectable,
  InternalServerErrorException,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import type { RowDataPacket } from 'mysql2/promise';
import { DatabaseService } from '../database/database.service.js';
import {
  type HistoryRange,
  type LatestSpectralDto,
  type LatestTelemetryDto,
  normalizeRange,
  RANGE_CONFIGS,
  type SpectralHistoryDto,
  type SpectralPointDto,
  type TelemetryHistoryDto,
  type TelemetryPointDto,
  type TelemetryReadingRowDto,
} from './dto/monitoring.dto.js';

interface ChamberRow extends RowDataPacket {
  slave_key: string;
}

interface SensorLogRow extends RowDataPacket {
  id: number;
  slave_key: string;
  suhu1: string | number | null;
  suhu2: string | number | null;
  suhu_avg: string | number | null;
  kelembaban1: string | number | null;
  kelembaban2: string | number | null;
  kelembaban_avg: string | number | null;
  cahaya_raw_clear: string | number | null;
  light_lux?: string | number | null;
  water_level: string | number | null;
  soil_moisture_raw?: number | null;
  soil_moisture_percent?: string | number | null;
  aht20_valid?: number | null;
  bh1750_valid?: number | null;
  soil_valid?: number | null;
  schema_version?: number | null;
  recorded_at: Date | string;
}

interface SensorBucketRow extends RowDataPacket {
  bucket_time: Date | string;
  suhu1: string | number | null;
  suhu2: string | number | null;
  suhu_avg: string | number | null;
  kelembaban1: string | number | null;
  kelembaban2: string | number | null;
  kelembaban_avg: string | number | null;
  cahaya_raw_clear: string | number | null;
  light_lux?: string | number | null;
  soil_moisture_raw?: string | number | null;
  water_level: string | number | null;
  sample_count: number | string;
}

interface SpectralLogRow extends RowDataPacket {
  id: number;
  slave_key: string;
  f1_415nm: number | null;
  f2_445nm: number | null;
  f3_480nm: number | null;
  f4_515nm: number | null;
  f5_555nm: number | null;
  f6_590nm: number | null;
  f7_630nm: number | null;
  f8_680nm: number | null;
  clear_channel: number | null;
  nir_channel: number | null;
  recorded_at: Date | string;
}

interface SpectralBucketRow extends RowDataPacket {
  bucket_time: Date | string;
  f1_415nm: string | number | null;
  f2_445nm: string | number | null;
  f3_480nm: string | number | null;
  f4_515nm: string | number | null;
  f5_555nm: string | number | null;
  f6_590nm: string | number | null;
  f7_630nm: string | number | null;
  f8_680nm: string | number | null;
  clear_channel: string | number | null;
  nir_channel: string | number | null;
  sample_count: number | string;
}

@Injectable()
export class MonitoringService {
  private readonly logger = new Logger(MonitoringService.name);

  constructor(private readonly databaseService: DatabaseService) {}

  /**
   * Mengambil data telemetri sensor paling mutakhir untuk satu chamber
   */
  async getLatestTelemetry(slaveKey: string): Promise<LatestTelemetryDto | null> {
    this.validateSlaveKeyFormat(slaveKey);
    await this.ensureChamberExists(slaveKey);

    try {
      const [rows] = await this.databaseService.query<SensorLogRow[]>(
        `SELECT id, slave_key, suhu1, suhu2, suhu_avg, kelembaban1, kelembaban2, kelembaban_avg,
                cahaya_raw_clear, light_lux, water_level,
                soil_moisture_raw, soil_moisture_percent,
                aht20_valid, bh1750_valid, soil_valid, schema_version, recorded_at
         FROM chamber_sensor_logs
         WHERE slave_key = ?
         ORDER BY id DESC
         LIMIT 1`,
        [slaveKey],
      );

      if (!rows || rows.length === 0) {
        return null;
      }

      return this.mapToLatestTelemetryDto(rows[0]);
    } catch (err: unknown) {
      if (err instanceof NotFoundException || err instanceof BadRequestException) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membaca telemetri terbaru [${slaveKey}]: ${msg}`);
      throw new InternalServerErrorException('Gagal mengambil data telemetri dari database');
    }
  }

  /**
   * Mengambil histori telemetri sensor dengan agregasi downsampling sesuai rentang waktu
   */
  async getTelemetryHistory(
    slaveKey: string,
    rawRange?: string,
  ): Promise<TelemetryHistoryDto> {
    this.validateSlaveKeyFormat(slaveKey);
    await this.ensureChamberExists(slaveKey);

    const range: HistoryRange = normalizeRange(rawRange);
    const config = RANGE_CONFIGS[range];
    const since = new Date(Date.now() - config.durationSeconds * 1000);

    try {
      const sql = `
        SELECT 
          FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / ?) * ?) as bucket_time,
          ROUND(AVG(suhu1), 1) as suhu1,
          ROUND(AVG(suhu2), 1) as suhu2,
          ROUND(AVG(suhu_avg), 1) as suhu_avg,
          ROUND(AVG(kelembaban1), 1) as kelembaban1,
          ROUND(AVG(kelembaban2), 1) as kelembaban2,
          ROUND(AVG(kelembaban_avg), 1) as kelembaban_avg,
          ROUND(AVG(cahaya_raw_clear)) as cahaya_raw_clear,
          ROUND(AVG(light_lux), 2) as light_lux,
          ROUND(AVG(soil_moisture_raw)) as soil_moisture_raw,
          ROUND(AVG(water_level)) as water_level,
          COUNT(*) as sample_count
        FROM chamber_sensor_logs
        WHERE slave_key = ? AND recorded_at >= ?
        GROUP BY bucket_time
        ORDER BY bucket_time ASC
      `;

      const [rows] = await this.databaseService.query<SensorBucketRow[]>(sql, [
        config.bucketSeconds,
        config.bucketSeconds,
        slaveKey,
        since,
      ]);

      const points: TelemetryPointDto[] = (rows || []).map((r) => ({
        timestamp: this.formatDate(r.bucket_time),
        suhu1: this.parseNullableNumber(r.suhu1),
        suhu2: this.parseNullableNumber(r.suhu2),
        suhuAvg: this.parseNullableNumber(r.suhu_avg),
        kelembaban1: this.parseNullableNumber(r.kelembaban1),
        kelembaban2: this.parseNullableNumber(r.kelembaban2),
        kelembabanAvg: this.parseNullableNumber(r.kelembaban_avg),
        cahayaRawClear: this.parseNullableNumber(r.cahaya_raw_clear),
        lightLux: this.parseNullableNumber(r.light_lux),
        soilMoistureRaw: this.parseNullableNumber(r.soil_moisture_raw),
        waterLevel: this.parseNullableNumber(r.water_level),
        sampleCount: Number(r.sample_count ?? 0),
      }));

      return {
        slaveKey,
        range,
        bucketSeconds: config.bucketSeconds,
        count: points.length,
        data: points,
      };
    } catch (err: unknown) {
      if (err instanceof NotFoundException || err instanceof BadRequestException) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membaca histori telemetri [${slaveKey}]: ${msg}`);
      throw new InternalServerErrorException('Gagal mengambil histori telemetri dari database');
    }
  }

  /**
   * Mengambil data spektral AS7341 paling mutakhir untuk satu chamber
   */
  async getLatestSpectral(slaveKey: string): Promise<LatestSpectralDto | null> {
    this.validateSlaveKeyFormat(slaveKey);
    await this.ensureChamberExists(slaveKey);

    try {
      const [rows] = await this.databaseService.query<SpectralLogRow[]>(
        `SELECT id, slave_key, f1_415nm, f2_445nm, f3_480nm, f4_515nm, f5_555nm, f6_590nm, f7_630nm, f8_680nm, clear_channel, nir_channel, recorded_at
         FROM chamber_spectral_logs
         WHERE slave_key = ?
         ORDER BY id DESC
         LIMIT 1`,
        [slaveKey],
      );

      if (!rows || rows.length === 0) {
        return null;
      }

      const r = rows[0];
      return {
        slaveKey: r.slave_key,
        f1_415nm: Number(r.f1_415nm ?? 0),
        f2_445nm: Number(r.f2_445nm ?? 0),
        f3_480nm: Number(r.f3_480nm ?? 0),
        f4_515nm: Number(r.f4_515nm ?? 0),
        f5_555nm: Number(r.f5_555nm ?? 0),
        f6_590nm: Number(r.f6_590nm ?? 0),
        f7_630nm: Number(r.f7_630nm ?? 0),
        f8_680nm: Number(r.f8_680nm ?? 0),
        clearChannel: Number(r.clear_channel ?? 0),
        nirChannel: Number(r.nir_channel ?? 0),
        recordedAt: this.formatDate(r.recorded_at),
      };
    } catch (err: unknown) {
      if (err instanceof NotFoundException || err instanceof BadRequestException) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membaca spektral terbaru [${slaveKey}]: ${msg}`);
      throw new InternalServerErrorException('Gagal mengambil data spektral dari database');
    }
  }

  /**
   * Mengambil histori spektral dengan agregasi downsampling
   */
  async getSpectralHistory(
    slaveKey: string,
    rawRange?: string,
  ): Promise<SpectralHistoryDto> {
    this.validateSlaveKeyFormat(slaveKey);
    await this.ensureChamberExists(slaveKey);

    const range: HistoryRange = normalizeRange(rawRange);
    const config = RANGE_CONFIGS[range];
    const since = new Date(Date.now() - config.durationSeconds * 1000);

    try {
      const sql = `
        SELECT 
          FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(recorded_at) / ?) * ?) as bucket_time,
          ROUND(AVG(f1_415nm)) as f1_415nm,
          ROUND(AVG(f2_445nm)) as f2_445nm,
          ROUND(AVG(f3_480nm)) as f3_480nm,
          ROUND(AVG(f4_515nm)) as f4_515nm,
          ROUND(AVG(f5_555nm)) as f5_555nm,
          ROUND(AVG(f6_590nm)) as f6_590nm,
          ROUND(AVG(f7_630nm)) as f7_630nm,
          ROUND(AVG(f8_680nm)) as f8_680nm,
          ROUND(AVG(clear_channel)) as clear_channel,
          ROUND(AVG(nir_channel)) as nir_channel,
          COUNT(*) as sample_count
        FROM chamber_spectral_logs
        WHERE slave_key = ? AND recorded_at >= ?
        GROUP BY bucket_time
        ORDER BY bucket_time ASC
      `;

      const [rows] = await this.databaseService.query<SpectralBucketRow[]>(sql, [
        config.bucketSeconds,
        config.bucketSeconds,
        slaveKey,
        since,
      ]);

      const points: SpectralPointDto[] = (rows || []).map((r) => ({
        timestamp: this.formatDate(r.bucket_time),
        f1_415nm: Number(r.f1_415nm ?? 0),
        f2_445nm: Number(r.f2_445nm ?? 0),
        f3_480nm: Number(r.f3_480nm ?? 0),
        f4_515nm: Number(r.f4_515nm ?? 0),
        f5_555nm: Number(r.f5_555nm ?? 0),
        f6_590nm: Number(r.f6_590nm ?? 0),
        f7_630nm: Number(r.f7_630nm ?? 0),
        f8_680nm: Number(r.f8_680nm ?? 0),
        clearChannel: Number(r.clear_channel ?? 0),
        nirChannel: Number(r.nir_channel ?? 0),
        sampleCount: Number(r.sample_count ?? 0),
      }));

      return {
        slaveKey,
        range,
        bucketSeconds: config.bucketSeconds,
        count: points.length,
        data: points,
      };
    } catch (err: unknown) {
      if (err instanceof NotFoundException || err instanceof BadRequestException) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membaca histori spektral [${slaveKey}]: ${msg}`);
      throw new InternalServerErrorException('Gagal mengambil histori spektral dari database');
    }
  }

  /**
   * Mengambil daftar baris pembacaan telemetri mentah terbaru (untuk tabel Latest Readings)
   */
  async getLatestReadings(
    slaveKey: string,
    limit = 20,
  ): Promise<TelemetryReadingRowDto[]> {
    this.validateSlaveKeyFormat(slaveKey);
    await this.ensureChamberExists(slaveKey);

    const safeLimit = Math.min(100, Math.max(1, limit));

    try {
      const [rows] = await this.databaseService.query<SensorLogRow[]>(
        `SELECT id, slave_key, suhu1, suhu2, suhu_avg, kelembaban1, kelembaban2, kelembaban_avg,
                cahaya_raw_clear, light_lux, water_level,
                soil_moisture_raw, soil_moisture_percent,
                aht20_valid, bh1750_valid, soil_valid, schema_version, recorded_at
         FROM chamber_sensor_logs
         WHERE slave_key = ?
         ORDER BY id DESC
         LIMIT ?`,
        [slaveKey, safeLimit],
      );

      return (rows || []).map((r) => {
        const dto: TelemetryReadingRowDto = {
          id: Number(r.id),
          slaveKey: r.slave_key,
          suhu1: this.parseNullableNumber(r.suhu1),
          suhu2: this.parseNullableNumber(r.suhu2),
          suhuAvg: this.parseNullableNumber(r.suhu_avg),
          kelembaban1: this.parseNullableNumber(r.kelembaban1),
          kelembaban2: this.parseNullableNumber(r.kelembaban2),
          kelembabanAvg: this.parseNullableNumber(r.kelembaban_avg),
          cahayaRawClear: this.parseNullableNumber(r.cahaya_raw_clear),
          waterLevel: this.parseNullableNumber(r.water_level),
          recordedAt: this.formatDate(r.recorded_at),
        };
        if (r.schema_version !== undefined && r.schema_version !== null) {
          dto.schemaVersion = Number(r.schema_version);
        }
        if (r.light_lux !== undefined) {
          dto.lightLux = this.parseNullableNumber(r.light_lux);
        }
        if (r.soil_moisture_raw !== undefined) {
          dto.soilMoistureRaw = this.parseNullableNumber(r.soil_moisture_raw);
        }
        if (r.soil_moisture_percent !== undefined) {
          dto.soilMoisturePercent = this.parseNullableNumber(r.soil_moisture_percent);
        }
        if (r.aht20_valid !== undefined) {
          dto.aht20Valid = this.parseNullableBoolean(r.aht20_valid);
        }
        if (r.bh1750_valid !== undefined) {
          dto.bh1750Valid = this.parseNullableBoolean(r.bh1750_valid);
        }
        if (r.soil_valid !== undefined) {
          dto.soilValid = this.parseNullableBoolean(r.soil_valid);
        }
        return dto;
      });
    } catch (err: unknown) {
      if (err instanceof NotFoundException || err instanceof BadRequestException) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membaca pembacaan sensor terbaru [${slaveKey}]: ${msg}`);
      throw new InternalServerErrorException('Gagal mengambil data pembacaan sensor dari database');
    }
  }

  private validateSlaveKeyFormat(slaveKey: string): void {
    if (!slaveKey || typeof slaveKey !== 'string') {
      throw new BadRequestException('slaveKey harus berupa string yang valid');
    }
    const pattern = /^slave[1-9]\d*$/;
    if (!pattern.test(slaveKey.trim())) {
      throw new BadRequestException(
        `slaveKey '${slaveKey}' tidak valid. Harus menggunakan format 'slave1', 'slave2', dst.`,
      );
    }
  }

  private async ensureChamberExists(slaveKey: string): Promise<void> {
    const [rows] = await this.databaseService.query<ChamberRow[]>(
      'SELECT slave_key FROM chambers WHERE slave_key = ?',
      [slaveKey.trim()],
    );

    if (!rows || rows.length === 0) {
      throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
    }
  }

  private mapToLatestTelemetryDto(row: SensorLogRow): LatestTelemetryDto {
    const base: LatestTelemetryDto = {
      slaveKey: row.slave_key,
      suhu1: this.parseNullableNumber(row.suhu1),
      suhu2: this.parseNullableNumber(row.suhu2),
      suhuAvg: this.parseNullableNumber(row.suhu_avg),
      kelembaban1: this.parseNullableNumber(row.kelembaban1),
      kelembaban2: this.parseNullableNumber(row.kelembaban2),
      kelembabanAvg: this.parseNullableNumber(row.kelembaban_avg),
      cahayaRawClear: this.parseNullableNumber(row.cahaya_raw_clear),
      waterLevel: this.parseNullableNumber(row.water_level),
      recordedAt: this.formatDate(row.recorded_at),
    };

    if (row.schema_version !== undefined && row.schema_version !== null) {
      base.schemaVersion = Number(row.schema_version);
    }
    if (row.light_lux !== undefined) {
      base.lightLux = this.parseNullableNumber(row.light_lux);
    }
    if (row.soil_moisture_raw !== undefined) {
      base.soilMoistureRaw = this.parseNullableNumber(row.soil_moisture_raw);
    }
    if (row.soil_moisture_percent !== undefined) {
      base.soilMoisturePercent = this.parseNullableNumber(row.soil_moisture_percent);
    }
    if (row.aht20_valid !== undefined) {
      base.aht20Valid = this.parseNullableBoolean(row.aht20_valid);
    }
    if (row.bh1750_valid !== undefined) {
      base.bh1750Valid = this.parseNullableBoolean(row.bh1750_valid);
    }
    if (row.soil_valid !== undefined) {
      base.soilValid = this.parseNullableBoolean(row.soil_valid);
    }

    return base;
  }

  private parseNullableNumber(val: unknown): number | null {
    if (val === null || val === undefined || val === '') {
      return null;
    }
    const parsed = Number(val);
    return Number.isFinite(parsed) ? parsed : null;
  }

  private parseNullableBoolean(val: unknown): boolean | null {
    if (val === null || val === undefined) {
      return null;
    }
    if (typeof val === 'boolean') {
      return val;
    }
    if (typeof val === 'number') {
      return val !== 0;
    }
    if (typeof val === 'string') {
      const normalized = val.trim().toLowerCase();
      if (normalized === '1' || normalized === 'true') return true;
      if (normalized === '0' || normalized === 'false') return false;
      return null;
    }
    if (Buffer.isBuffer(val)) {
      return val.length > 0 && val[0] !== 0;
    }
    return Boolean(val);
  }

  private formatDate(val: Date | string): string {
    if (val instanceof Date) {
      return val.toISOString();
    }
    return new Date(val).toISOString();
  }
}
