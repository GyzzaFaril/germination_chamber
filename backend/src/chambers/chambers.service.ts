import {
  BadRequestException,
  ConflictException,
  Injectable,
  InternalServerErrorException,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import type { RowDataPacket } from 'mysql2/promise';
import { DatabaseService } from '../database/database.service.js';
import type {
  ChamberConnectionStatus,
  ChamberDto,
  CreateChamberDto,
  UpdateChamberDto,
} from './dto/chamber.dto.js';

interface ChamberDbRow extends RowDataPacket {
  slave_key: string;
  display_name: string;
  is_active: number;
  last_seen_at: Date | string | null;
  created_at: Date | string;
  updated_at: Date | string;
}

/**
 * Menghitung status koneksi chamber secara dinamis:
 * - 'inactive': jika chamber dinonaktifkan (isActive = false)
 * - 'unknown': jika belum pernah menerima telemetri (last_seen_at is null)
 * - 'online': telemetri terakhir diterima dalam 15 detik terakhir (<= 15000 ms)
 * - 'offline': telemetri terakhir diterima lebih dari 15 detik yang lalu (> 15000 ms)
 */
export function computeConnectionStatus(
  isActive: boolean,
  lastSeenAt: Date | string | null | undefined,
  referenceTime: Date = new Date(),
  thresholdMs = 15000,
): ChamberConnectionStatus {
  if (!isActive) {
    return 'inactive';
  }
  if (!lastSeenAt) {
    return 'unknown';
  }
  const lastSeenDate =
    lastSeenAt instanceof Date ? lastSeenAt : new Date(lastSeenAt);
  if (isNaN(lastSeenDate.getTime())) {
    return 'unknown';
  }
  const diffMs = referenceTime.getTime() - lastSeenDate.getTime();
  if (diffMs <= thresholdMs && diffMs >= -5000) {
    return 'online';
  }
  return 'offline';
}

@Injectable()
export class ChambersService {
  private readonly logger = new Logger(ChambersService.name);

  constructor(private readonly databaseService: DatabaseService) {}

  /**
   * Mengambil daftar seluruh chamber (aktif maupun nonaktif jika diminta query)
   */
  async getAllChambers(includeInactive = false): Promise<ChamberDto[]> {
    const sql = includeInactive
      ? 'SELECT slave_key, display_name, is_active, last_seen_at, created_at, updated_at FROM chambers ORDER BY slave_key ASC'
      : 'SELECT slave_key, display_name, is_active, last_seen_at, created_at, updated_at FROM chambers WHERE is_active = 1 ORDER BY slave_key ASC';

    const [rows] = await this.databaseService.query<ChamberDbRow[]>(sql);
    return rows.map((r) => this.mapToDto(r));
  }

  /**
   * Mengambil detail chamber berdasarkan slaveKey
   */
  async getChamberBySlaveKey(slaveKey: string): Promise<ChamberDto> {
    this.validateSlaveKeyFormat(slaveKey);

    const [rows] = await this.databaseService.query<ChamberDbRow[]>(
      'SELECT slave_key, display_name, is_active, last_seen_at, created_at, updated_at FROM chambers WHERE slave_key = ?',
      [slaveKey],
    );

    if (!rows || rows.length === 0) {
      throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
    }

    return this.mapToDto(rows[0]);
  }


  /**
   * Membuat chamber baru menggunakan transaksi multi-tabel:
   * 1. chambers
   * 2. chamber_setpoints
   * 3. chamber_actuator_commands
   * 4. chamber_actuator_feedback
   */
  async createChamber(dto: CreateChamberDto): Promise<ChamberDto> {
    if (!dto || typeof dto !== 'object' || Array.isArray(dto)) {
      throw new BadRequestException('Payload request harus berupa objek JSON');
    }

    // Validasi field tidak dikenal
    const allowedKeys: (keyof CreateChamberDto)[] = [
      'slaveKey',
      'displayName',
      'isActive',
    ];
    for (const key of Object.keys(dto) as (keyof CreateChamberDto)[]) {
      if (!allowedKeys.includes(key)) {
        throw new BadRequestException(`Field '${key}' tidak dikenali dalam pembuatan chamber`);
      }
    }

    if (!dto.slaveKey || typeof dto.slaveKey !== 'string') {
      throw new BadRequestException('slaveKey wajib diisi dan berupa string');
    }
    const slaveKey = dto.slaveKey.trim();
    this.validateSlaveKeyFormat(slaveKey);

    if (!dto.displayName || typeof dto.displayName !== 'string') {
      throw new BadRequestException('displayName wajib diisi dan berupa string');
    }
    const displayName = dto.displayName.trim();
    if (displayName.length < 1 || displayName.length > 100) {
      throw new BadRequestException('displayName harus memiliki panjang antara 1 dan 100 karakter');
    }

    const isActive = dto.isActive !== undefined ? (dto.isActive ? 1 : 0) : 1;

    // Cek apakah slaveKey sudah terdaftar
    const [existing] = await this.databaseService.query<ChamberDbRow[]>(
      'SELECT slave_key FROM chambers WHERE slave_key = ?',
      [slaveKey],
    );

    if (existing && existing.length > 0) {
      throw new ConflictException(`Kabinet dengan slaveKey '${slaveKey}' sudah terdaftar`);
    }

    // Jalankan transaksi
    try {
      await this.databaseService.withTransaction(async (conn) => {
        // 1. Insert master chamber
        await conn.query(
          'INSERT INTO chambers (slave_key, display_name, is_active) VALUES (?, ?, ?)',
          [slaveKey, displayName, isActive],
        );

        // 2. Insert default chamber_setpoints
        await conn.query(
          `INSERT INTO chamber_setpoints (
            slave_key, temp_target, temp_lower, temp_upper,
            humidity_target, humidity_lower, humidity_upper,
            light_target, light_lower, light_upper,
            intake_fan_speed, exhaust_fan_speed, blower_delay, mist_off
          ) VALUES (?, 28.0, 26.0, 30.0, 85, 80, 90, 7000, 6000, 8000, 60, 50, 60, 50)`,
          [slaveKey],
        );

        // 3. Insert default chamber_actuator_commands (All Auto)
        await conn.query(
          `INSERT INTO chamber_actuator_commands (
            slave_key, operating_mode, mist_maker_mode, mist_maker_command,
            blower_mode, blower_command, intake_fan_mode, intake_fan_speed,
            exhaust_fan_mode, exhaust_fan_speed,
            lampu1_command, lampu2_command, lampu3_command, lampu4_command, lampu5_command
          ) VALUES (?, 'auto', 'auto', 0, 'auto', 0, 'auto', 60, 'auto', 50, 0, 0, 0, 0, 0)`,
          [slaveKey],
        );

        // 4. Insert default initial chamber_actuator_feedback (semua OFF/0, belum terkoneksi fisik)
        await conn.query(
          `INSERT INTO chamber_actuator_feedback (
            slave_key, mist_maker_state, blower_state, intake_fan_speed, exhaust_fan_speed,
            lampu1_state, lampu2_state, lampu3_state, lampu4_state, lampu5_state
          ) VALUES (?, 0, 0, 0, 0, 0, 0, 0, 0, 0)`,
          [slaveKey],
        );
      });
    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal membuat chamber [${slaveKey}]: ${message}`);
      throw new InternalServerErrorException('Gagal membuat chamber dan konfigurasi terkait di database');
    }

    return this.getChamberBySlaveKey(slaveKey);
  }

  /**
   * Memperbarui chamber (displayName dan/atau isActive/soft-delete)
   */
  async updateChamber(
    slaveKey: string,
    dto: UpdateChamberDto,
  ): Promise<ChamberDto> {
    this.validateSlaveKeyFormat(slaveKey);

    if (!dto || typeof dto !== 'object' || Array.isArray(dto)) {
      throw new BadRequestException('Payload request harus berupa objek JSON');
    }

    // Validasi field tidak dikenal
    const allowedKeys: (keyof UpdateChamberDto)[] = ['displayName', 'isActive'];
    for (const key of Object.keys(dto) as (keyof UpdateChamberDto)[]) {
      if (!allowedKeys.includes(key)) {
        throw new BadRequestException(`Field '${key}' tidak dikenali dalam pembaruan chamber`);
      }
    }

    // Pastikan chamber ada
    const [existing] = await this.databaseService.query<ChamberDbRow[]>(
      'SELECT slave_key, display_name, is_active FROM chambers WHERE slave_key = ?',
      [slaveKey],
    );

    if (!existing || existing.length === 0) {
      throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
    }

    const updateFields: string[] = [];
    const updateValues: unknown[] = [];

    if (dto.displayName !== undefined) {
      if (typeof dto.displayName !== 'string') {
        throw new BadRequestException('displayName harus berupa string');
      }
      const trimmedName = dto.displayName.trim();
      if (trimmedName.length < 1 || trimmedName.length > 100) {
        throw new BadRequestException('displayName harus memiliki panjang antara 1 dan 100 karakter');
      }
      updateFields.push('display_name = ?');
      updateValues.push(trimmedName);
    }

    if (dto.isActive !== undefined) {
      if (typeof dto.isActive !== 'boolean') {
        throw new BadRequestException('isActive harus berupa boolean (true/false)');
      }
      updateFields.push('is_active = ?');
      updateValues.push(dto.isActive ? 1 : 0);
    }

    if (updateFields.length === 0) {
      return this.mapToDto(existing[0]);
    }

    updateFields.push('updated_at = CURRENT_TIMESTAMP(3)');
    updateValues.push(slaveKey);

    const sql = `UPDATE chambers SET ${updateFields.join(', ')} WHERE slave_key = ?`;

    try {
      await this.databaseService.query(sql, updateValues);
    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal update chamber [${slaveKey}]: ${message}`);
      throw new InternalServerErrorException('Gagal memperbarui data chamber di database');
    }

    return this.getChamberBySlaveKey(slaveKey);
  }

  /**
   * Validasi format slaveKey: wajib mengikuti pola 'slave' diikuti angka positif (misal: slave1, slave2, slave10)
   */
  private validateSlaveKeyFormat(slaveKey: string): void {
    if (!slaveKey || typeof slaveKey !== 'string') {
      throw new BadRequestException('slaveKey harus berupa string yang valid');
    }
    const pattern = /^slave[1-9]\d*$/;
    if (!pattern.test(slaveKey)) {
      throw new BadRequestException(
        `slaveKey '${slaveKey}' tidak valid. Harus menggunakan format 'slave1', 'slave2', dst.`,
      );
    }
  }

  private mapToDto(row: ChamberDbRow, referenceTime: Date = new Date()): ChamberDto {
    const isActive = Boolean(row.is_active);
    const lastSeenAt = row.last_seen_at
      ? row.last_seen_at instanceof Date
        ? row.last_seen_at.toISOString()
        : new Date(row.last_seen_at).toISOString()
      : null;

    return {
      slaveKey: row.slave_key,
      displayName: row.display_name,
      isActive,
      connectionStatus: computeConnectionStatus(
        isActive,
        row.last_seen_at,
        referenceTime,
      ),
      lastSeenAt,
      createdAt:
        row.created_at instanceof Date
          ? row.created_at.toISOString()
          : new Date(row.created_at).toISOString(),
      updatedAt:
        row.updated_at instanceof Date
          ? row.updated_at.toISOString()
          : new Date(row.updated_at).toISOString(),
    };
  }
}

