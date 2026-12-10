import {
  BadRequestException,
  Injectable,
  InternalServerErrorException,
  Logger,
  NotFoundException,
  OnModuleInit,
} from '@nestjs/common';
import type { RowDataPacket } from 'mysql2/promise';
import { DatabaseService } from '../database/database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import type {
  SetpointAckDto,
  SetpointMqttPayload,
  SetpointResponseDto,
  SetpointSyncStatus,
  UpdateSetpointDto,
} from './dto/setpoint.dto.js';

interface ChamberDbRow extends RowDataPacket {
  slave_key: string;
  display_name: string;
  is_active: number;
}

interface SetpointDbRow extends RowDataPacket {
  id: number;
  slave_key: string;
  temp_target: string | number;
  temp_lower: string | number;
  temp_upper: string | number;
  humidity_target: number;
  humidity_lower: number;
  humidity_upper: number;
  light_target: number;
  light_lower: number;
  light_upper: number;
  intake_fan_speed: number;
  exhaust_fan_speed: number;
  fan_ventilation_speed?: number;
  fan_cooling_speed?: number;
  blower_delay: number;
  mist_off: number;
  mist_max_on_duration_sec?: number;
  mist_cooldown_sec?: number;
  config_version?: number;
  ack_version?: number;
  sync_status?: SetpointSyncStatus;
  sync_error?: string | null;
  sync_requested_at?: Date | string | null;
  updated_at: Date | string;
}

interface SetpointSyncState {
  syncStatus: SetpointSyncStatus;
  activeVersion: number;
  acknowledgedVersion?: number;
  syncErrorReason?: string;
  lastUpdated: Date;
}

@Injectable()
export class SetpointsService implements OnModuleInit {
  private readonly logger = new Logger(SetpointsService.name);
  private readonly syncStates = new Map<string, SetpointSyncState>();
  private readonly chamberLocks = new Map<string, Promise<void>>();
  private ackTimeoutMs = 10000; // Default: 10 detik

  constructor(
    private readonly databaseService: DatabaseService,
    private readonly mqttService: MqttService,
  ) {}

  onModuleInit(): void {
    this.mqttService.registerAckHandler(
      'SETPOINT_ACK',
      async (slaveKey: string, ack: SetpointAckDto) => {
        await this.handleSetpointAck(slaveKey, ack);
      },
    );
    this.logger.log('Setpoint ACK handler terdaftar pada MqttService.');
  }

  /**
   * Mengatur batas waktu timeout ACK (dalam milidetik) untuk pengujian / konfigurasi
   */
  setAckTimeoutMs(ms: number): void {
    this.ackTimeoutMs = ms;
  }

  /**
   * Membaca batas waktu timeout ACK saat ini
   */
  getAckTimeoutMs(): number {
    return this.ackTimeoutMs;
  }

  /**
   * Antrian kunci serial per chamber untuk mencegah race condition pada dua permintaan PATCH bersamaan
   */
  private async withChamberLock<T>(slaveKey: string, fn: () => Promise<T>): Promise<T> {
    const prevLock = this.chamberLocks.get(slaveKey) || Promise.resolve();
    let releaseLock: () => void = () => {};
    const newLock = new Promise<void>((resolve) => {
      releaseLock = resolve;
    });
    this.chamberLocks.set(slaveKey, newLock);

    try {
      await prevLock;
      return await fn();
    } finally {
      releaseLock();
      if (this.chamberLocks.get(slaveKey) === newLock) {
        this.chamberLocks.delete(slaveKey);
      }
    }
  }

  /**
   * Menangani ACK setpoint yang dikirim oleh ESP32
   */
  async handleSetpointAck(slaveKey: string, ack: SetpointAckDto): Promise<void> {
    if (!ack || typeof ack !== 'object') return;

    if (ack.slaveKey && ack.slaveKey !== slaveKey) {
      this.logger.warn(
        `[${slaveKey}] Mismatch slaveKey pada ACK: topik=${slaveKey}, payload=${ack.slaveKey}`,
      );
      return;
    }

    // Ambil data aktif dari database untuk memeriksa versi persisten
    let activeVersion = 0;
    try {
      const [rows] = await this.databaseService.query<SetpointDbRow[]>(
        'SELECT config_version, ack_version, sync_status FROM chamber_setpoints WHERE slave_key = ?',
        [slaveKey],
      );
      if (rows && rows.length > 0) {
        activeVersion = Number(rows[0].config_version || 0);
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`Gagal membaca versi database untuk ACK: ${msg}`);
      const memSync = this.syncStates.get(slaveKey);
      activeVersion = memSync?.activeVersion || 0;
    }

    // Idempotensi: jika ACK versi lebih rendah dari versi target aktif, abaikan (stale ACK)
    if (activeVersion > 0 && ack.version < activeVersion) {
      this.logger.warn(
        `[${slaveKey}] Mengabaikan stale ACK v${ack.version} (activeVersion: v${activeVersion})`,
      );
      return;
    }

    const nextStatus: SetpointSyncStatus = ack.accepted ? 'IN_SYNC' : 'REJECTED';
    const errorReason = ack.accepted ? null : (ack.errorReason || 'ESP32 menolak konfigurasi');

    // Update in-memory state
    this.syncStates.set(slaveKey, {
      syncStatus: nextStatus,
      activeVersion: ack.version,
      acknowledgedVersion: ack.version,
      syncErrorReason: errorReason || undefined,
      lastUpdated: new Date(),
    });

    // Update database secara persisten
    try {
      await this.databaseService.query(
        'UPDATE chamber_setpoints SET sync_status = ?, ack_version = ?, sync_error = ? WHERE slave_key = ?',
        [nextStatus, ack.version, errorReason, slaveKey],
      );
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`Gagal memperbarui status ACK ke database: ${msg}`);
    }

    if (ack.accepted) {
      this.logger.log(
        `[${slaveKey}] Setpoint v${ack.version} berhasil disinkronkan ke ESP32 (IN_SYNC).`,
      );
    } else {
      this.logger.warn(
        `[${slaveKey}] Setpoint v${ack.version} ditolak oleh ESP32 (REJECTED): ${ack.errorReason}`,
      );
    }
  }

  /**
   * Mengambil setpoint dari chamber_setpoints berdasarkan slaveKey.
   * Mendukung pengecekan timeout ACK yang deterministik melalui parameter opsional now.
   */
  async getSetpoints(slaveKey: string, now = Date.now()): Promise<SetpointResponseDto> {
    if (!slaveKey || typeof slaveKey !== 'string') {
      throw new BadRequestException('Parameter slaveKey harus berupa string');
    }

    // 1. Cek ketersediaan chamber
    const [chamberRows] = await this.databaseService.query<ChamberDbRow[]>(
      'SELECT slave_key, display_name, is_active FROM chambers WHERE slave_key = ?',
      [slaveKey],
    );

    if (!chamberRows || chamberRows.length === 0) {
      throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
    }

    // 2. Ambil data setpoint
    const [setpointRows] = await this.databaseService.query<SetpointDbRow[]>(
      'SELECT * FROM chamber_setpoints WHERE slave_key = ?',
      [slaveKey],
    );

    if (!setpointRows || setpointRows.length === 0) {
      throw new NotFoundException(
        `Setpoint untuk kabinet '${slaveKey}' belum dikonfigurasi`,
      );
    }

    const row = setpointRows[0];

    // 3. Evaluasi ACK Timeout jika status saat ini PENDING
    let currentStatus = (row.sync_status as SetpointSyncStatus) || 'DEFAULT_UNCONFIRMED';
    let currentError = row.sync_error || undefined;

    if (currentStatus === 'PENDING' && row.sync_requested_at) {
      const requestedTime = new Date(row.sync_requested_at).getTime();
      if (now - requestedTime > this.ackTimeoutMs) {
        currentStatus = 'TIMEOUT';
        currentError = 'Batas waktu respons ACK dari ESP32 tercapai (timeout)';

        try {
          await this.databaseService.query(
            'UPDATE chamber_setpoints SET sync_status = ?, sync_error = ? WHERE slave_key = ? AND sync_status = ?',
            ['TIMEOUT', currentError, slaveKey, 'PENDING'],
          );
          row.sync_status = 'TIMEOUT';
          row.sync_error = currentError;
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.warn(`Gagal memperbarui status timeout ke database: ${msg}`);
        }

        const memSync = this.syncStates.get(slaveKey);
        if (memSync) {
          this.syncStates.set(slaveKey, {
            ...memSync,
            syncStatus: 'TIMEOUT',
            syncErrorReason: currentError,
          });
        }
      }
    }

    return this.mapToResponseDto(row, currentStatus, currentError);
  }

  /**
   * Memperbarui sebagian (partial update) setpoint untuk slaveKey.
   * Terlindungi dengan per-chamber mutex dan database monotonic versioning.
   */
  async updateSetpoints(
    slaveKey: string,
    dto: UpdateSetpointDto,
  ): Promise<SetpointResponseDto> {
    if (!slaveKey || typeof slaveKey !== 'string') {
      throw new BadRequestException('Parameter slaveKey harus berupa string');
    }

    if (!dto || typeof dto !== 'object' || Array.isArray(dto)) {
      throw new BadRequestException('Payload request harus berupa objek JSON');
    }

    // Validasi field payload (tipe data, non-NaN, finite, dan rentang individual)
    this.validateIncomingDto(dto);

    return this.withChamberLock(slaveKey, async () => {
      // 1. Validasi keberadaan chamber & ambil setpoint yang ada saat ini
      const [chamberRows] = await this.databaseService.query<ChamberDbRow[]>(
        'SELECT slave_key FROM chambers WHERE slave_key = ?',
        [slaveKey],
      );

      if (!chamberRows || chamberRows.length === 0) {
        throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
      }

      const [currentRows] = await this.databaseService.query<SetpointDbRow[]>(
        'SELECT * FROM chamber_setpoints WHERE slave_key = ?',
        [slaveKey],
      );

      if (!currentRows || currentRows.length === 0) {
        throw new NotFoundException(
          `Setpoint untuk kabinet '${slaveKey}' belum dikonfigurasi`,
        );
      }

      const current = currentRows[0];

      // 2. Hitung nilai kandidat (merge state saat ini dengan payload)
      const candidate = {
        tempSetpoint:
          dto.tempSetpoint !== undefined
            ? Number(dto.tempSetpoint)
            : Number(current.temp_target),
        tempLower:
          dto.tempLower !== undefined
            ? Number(dto.tempLower)
            : Number(current.temp_lower),
        tempUpper:
          dto.tempUpper !== undefined
            ? Number(dto.tempUpper)
            : Number(current.temp_upper),
        humiditySetpoint:
          dto.humiditySetpoint !== undefined
            ? Number(dto.humiditySetpoint)
            : Number(current.humidity_target),
        humidityLower:
          dto.humidityLower !== undefined
            ? Number(dto.humidityLower)
            : Number(current.humidity_lower),
        humidityUpper:
          dto.humidityUpper !== undefined
            ? Number(dto.humidityUpper)
            : Number(current.humidity_upper),
        lightSetpoint:
          dto.lightSetpoint !== undefined
            ? Number(dto.lightSetpoint)
            : Number(current.light_target),
        lightLower:
          dto.lightLower !== undefined
            ? Number(dto.lightLower)
            : Number(current.light_lower),
        lightUpper:
          dto.lightUpper !== undefined
            ? Number(dto.lightUpper)
            : Number(current.light_upper),
        intakeFanSpeed:
          dto.intakeFanSpeed !== undefined
            ? Number(dto.intakeFanSpeed)
            : Number(current.intake_fan_speed),
        exhaustFanSpeed:
          dto.exhaustFanSpeed !== undefined
            ? Number(dto.exhaustFanSpeed)
            : Number(current.exhaust_fan_speed),
        fanVentilationSpeed:
          dto.fanVentilationSpeed !== undefined
            ? Number(dto.fanVentilationSpeed)
            : Number(current.fan_ventilation_speed ?? current.intake_fan_speed ?? 30),
        fanCoolingSpeed:
          dto.fanCoolingSpeed !== undefined
            ? Number(dto.fanCoolingSpeed)
            : Number(current.fan_cooling_speed ?? 100),
        blowerDelay:
          dto.blowerDelay !== undefined
            ? Number(dto.blowerDelay)
            : Number(current.blower_delay),
        mistOff:
          dto.mistOff !== undefined
            ? Number(dto.mistOff)
            : Number(current.mist_off),
        maxOnDurationSeconds:
          dto.maxOnDurationSeconds !== undefined
            ? Number(dto.maxOnDurationSeconds)
            : Number(current.mist_max_on_duration_sec ?? 60),
        cooldownSeconds:
          dto.cooldownSeconds !== undefined
            ? Number(dto.cooldownSeconds)
            : Number(current.mist_cooldown_sec ?? current.mist_off ?? 120),
      };

      // 3. Validasi aturan relasional (lower <= target <= upper)
      this.validateRelationalRules(candidate);

      // 4. Hitung versi monotonik strictly increasing berdasarkan nilai persisten di database
      const currentVersion = Number(current.config_version || 0);
      const nowEpoch = Math.floor(Date.now() / 1000);
      const version = Math.max(nowEpoch, currentVersion + 1);

      // 5. Susun query UPDATE terparameterisasi
      const updateFields: string[] = [];
      const updateValues: unknown[] = [];

      if (dto.tempSetpoint !== undefined) {
        updateFields.push('temp_target = ?');
        updateValues.push(candidate.tempSetpoint);
      }
      if (dto.tempLower !== undefined) {
        updateFields.push('temp_lower = ?');
        updateValues.push(candidate.tempLower);
      }
      if (dto.tempUpper !== undefined) {
        updateFields.push('temp_upper = ?');
        updateValues.push(candidate.tempUpper);
      }
      if (dto.humiditySetpoint !== undefined) {
        updateFields.push('humidity_target = ?');
        updateValues.push(candidate.humiditySetpoint);
      }
      if (dto.humidityLower !== undefined) {
        updateFields.push('humidity_lower = ?');
        updateValues.push(candidate.humidityLower);
      }
      if (dto.humidityUpper !== undefined) {
        updateFields.push('humidity_upper = ?');
        updateValues.push(candidate.humidityUpper);
      }
      if (dto.lightSetpoint !== undefined) {
        updateFields.push('light_target = ?');
        updateValues.push(candidate.lightSetpoint);
      }
      if (dto.lightLower !== undefined) {
        updateFields.push('light_lower = ?');
        updateValues.push(candidate.lightLower);
      }
      if (dto.lightUpper !== undefined) {
        updateFields.push('light_upper = ?');
        updateValues.push(candidate.lightUpper);
      }
      if (dto.intakeFanSpeed !== undefined) {
        updateFields.push('intake_fan_speed = ?');
        updateValues.push(candidate.intakeFanSpeed);
      }
      if (dto.exhaustFanSpeed !== undefined) {
        updateFields.push('exhaust_fan_speed = ?');
        updateValues.push(candidate.exhaustFanSpeed);
      }
      if (dto.blowerDelay !== undefined) {
        updateFields.push('blower_delay = ?');
        updateValues.push(candidate.blowerDelay);
      }
      if (dto.mistOff !== undefined) {
        updateFields.push('mist_off = ?');
        updateValues.push(candidate.mistOff);
      }
      if (dto.fanVentilationSpeed !== undefined) {
        updateFields.push('fan_ventilation_speed = ?');
        updateValues.push(candidate.fanVentilationSpeed);
      }
      if (dto.fanCoolingSpeed !== undefined) {
        updateFields.push('fan_cooling_speed = ?');
        updateValues.push(candidate.fanCoolingSpeed);
      }
      if (dto.maxOnDurationSeconds !== undefined) {
        updateFields.push('mist_max_on_duration_sec = ?');
        updateValues.push(candidate.maxOnDurationSeconds);
      }
      if (dto.cooldownSeconds !== undefined) {
        updateFields.push('mist_cooldown_sec = ?');
        updateValues.push(candidate.cooldownSeconds);
      }

      if (updateFields.length === 0) {
        return this.mapToResponseDto(current);
      }

      // Update kolom sinkronisasi persisten
      updateFields.push('config_version = ?');
      updateValues.push(version);

      updateFields.push('sync_status = ?');
      updateValues.push('PENDING');

      updateFields.push('sync_error = NULL');
      updateFields.push('sync_requested_at = CURRENT_TIMESTAMP(3)');
      updateFields.push('updated_at = CURRENT_TIMESTAMP(3)');

      updateValues.push(slaveKey);

      const sql = `UPDATE chamber_setpoints SET ${updateFields.join(', ')} WHERE slave_key = ?`;

      try {
        await this.databaseService.query(sql, updateValues);
      } catch (err: unknown) {
        const message = err instanceof Error ? err.message : String(err);
        this.logger.error(`Gagal update setpoint [${slaveKey}]: ${message}`);
        throw new InternalServerErrorException('Gagal memperbarui setpoint pada database');
      }

      // Update in-memory state
      this.syncStates.set(slaveKey, {
        syncStatus: 'PENDING',
        activeVersion: version,
        acknowledgedVersion: current.ack_version ? Number(current.ack_version) : undefined,
        lastUpdated: new Date(),
      });

      // 6. Publikasikan konfigurasi lengkap ke MQTT broker (QoS 1, retain: true)
      const mqttPayload: SetpointMqttPayload = {
        version,
        timestamp: nowEpoch,
        slaveKey,
        temperature: {
          target: candidate.tempSetpoint,
          lower: candidate.tempLower,
          upper: candidate.tempUpper,
        },
        temp: {
          target: candidate.tempSetpoint,
          lower: candidate.tempLower,
          upper: candidate.tempUpper,
        },
        humidity: {
          target: candidate.humiditySetpoint,
          lower: candidate.humidityLower,
          upper: candidate.humidityUpper,
        },
        light: {
          target: candidate.lightSetpoint,
          lower: candidate.lightLower,
          upper: candidate.lightUpper,
        },
        ventilation: {
          fan_ventilation_speed: candidate.fanVentilationSpeed,
          fan_cooling_speed: candidate.fanCoolingSpeed,
          intakeFanSpeed: candidate.intakeFanSpeed,
          exhaustFanSpeed: candidate.exhaustFanSpeed,
        },
        mist_maker: {
          max_on_duration_seconds: candidate.maxOnDurationSeconds,
          cooldown_seconds: candidate.cooldownSeconds,
        },
        timing: {
          blowerDelay: candidate.blowerDelay,
          mistOff: candidate.mistOff,
        },
      };

      const topic = `GerminationChamber/${slaveKey}/setpoint`;
      const published = await this.mqttService.publish(
        topic,
        JSON.stringify(mqttPayload),
        1,
        5000,
        true,
      );

      if (published) {
        this.logger.log(`[${slaveKey}] Setpoint v${version} dipublikasikan via MQTT. Status: PENDING`);
      } else {
        const failReason = 'Gagal mempublikasikan payload ke MQTT broker';
        this.syncStates.set(slaveKey, {
          syncStatus: 'FAILED',
          activeVersion: version,
          acknowledgedVersion: current.ack_version ? Number(current.ack_version) : undefined,
          syncErrorReason: failReason,
          lastUpdated: new Date(),
        });

        try {
          await this.databaseService.query(
            'UPDATE chamber_setpoints SET sync_status = ?, sync_error = ? WHERE slave_key = ?',
            ['FAILED', failReason, slaveKey],
          );
        } catch (dbErr: unknown) {
          const m = dbErr instanceof Error ? dbErr.message : String(dbErr);
          this.logger.warn(`Gagal memperbarui status FAILED ke database: ${m}`);
        }

        this.logger.warn(`[${slaveKey}] Gagal mempublikasikan setpoint v${version} ke broker. Status: FAILED`);
      }

      // 7. Kembalikan data terbaru
      return this.getSetpoints(slaveKey);
    });
  }

  /**
   * Validasi tipe data, non-NaN, finite, dan rentang fisik individual setiap field DTO
   */
  private validateIncomingDto(dto: UpdateSetpointDto): void {
    const allowedKeys: (keyof UpdateSetpointDto)[] = [
      'tempSetpoint',
      'tempLower',
      'tempUpper',
      'humiditySetpoint',
      'humidityLower',
      'humidityUpper',
      'lightSetpoint',
      'lightLower',
      'lightUpper',
      'intakeFanSpeed',
      'exhaustFanSpeed',
      'blowerDelay',
      'mistOff',
      'fanVentilationSpeed',
      'fanCoolingSpeed',
      'maxOnDurationSeconds',
      'cooldownSeconds',
    ];

    for (const key of Object.keys(dto) as (keyof UpdateSetpointDto)[]) {
      if (!allowedKeys.includes(key)) {
        throw new BadRequestException(`Field '${key}' tidak dikenali dalam skema setpoint`);
      }

      const val = dto[key];
      if (
        val === null ||
        val === undefined ||
        typeof val !== 'number' ||
        Number.isNaN(val) ||
        !Number.isFinite(val)
      ) {
        throw new BadRequestException(`Field '${key}' harus berupa angka numerik yang valid (finite)`);
      }
    }

    // Suhu: 0.0 - 50.0 °C
    if (dto.tempSetpoint !== undefined && (dto.tempSetpoint < 0 || dto.tempSetpoint > 50)) {
      throw new BadRequestException('tempSetpoint harus berada dalam rentang 0.0 - 50.0 °C');
    }
    if (dto.tempLower !== undefined && (dto.tempLower < 0 || dto.tempLower > 50)) {
      throw new BadRequestException('tempLower harus berada dalam rentang 0.0 - 50.0 °C');
    }
    if (dto.tempUpper !== undefined && (dto.tempUpper < 0 || dto.tempUpper > 50)) {
      throw new BadRequestException('tempUpper harus berada dalam rentang 0.0 - 50.0 °C');
    }

    // Kelembapan: 0 - 100 %
    if (dto.humiditySetpoint !== undefined && (dto.humiditySetpoint < 0 || dto.humiditySetpoint > 100)) {
      throw new BadRequestException('humiditySetpoint harus berada dalam rentang 0 - 100 %');
    }
    if (dto.humidityLower !== undefined && (dto.humidityLower < 0 || dto.humidityLower > 100)) {
      throw new BadRequestException('humidityLower harus berada dalam rentang 0 - 100 %');
    }
    if (dto.humidityUpper !== undefined && (dto.humidityUpper < 0 || dto.humidityUpper > 100)) {
      throw new BadRequestException('humidityUpper harus berada dalam rentang 0 - 100 %');
    }

    // Cahaya: 0 - 20000 Lux / raw count
    if (dto.lightSetpoint !== undefined && (dto.lightSetpoint < 0 || dto.lightSetpoint > 20000)) {
      throw new BadRequestException('lightSetpoint harus berada dalam rentang 0 - 20000');
    }
    if (dto.lightLower !== undefined && (dto.lightLower < 0 || dto.lightLower > 20000)) {
      throw new BadRequestException('lightLower harus berada dalam rentang 0 - 20000');
    }
    if (dto.lightUpper !== undefined && (dto.lightUpper < 0 || dto.lightUpper > 20000)) {
      throw new BadRequestException('lightUpper harus berada dalam rentang 0 - 20000');
    }

    // Fan Speeds: 0 - 100 %
    if (dto.intakeFanSpeed !== undefined && (dto.intakeFanSpeed < 0 || dto.intakeFanSpeed > 100)) {
      throw new BadRequestException('intakeFanSpeed harus berada dalam rentang 0 - 100 %');
    }
    if (dto.exhaustFanSpeed !== undefined && (dto.exhaustFanSpeed < 0 || dto.exhaustFanSpeed > 100)) {
      throw new BadRequestException('exhaustFanSpeed harus berada dalam rentang 0 - 100 %');
    }

    // Timing (detik): 0 - 3600
    if (dto.blowerDelay !== undefined && (dto.blowerDelay < 0 || dto.blowerDelay > 3600)) {
      throw new BadRequestException('blowerDelay harus berada dalam rentang 0 - 3600 detik');
    }
    if (dto.mistOff !== undefined && (dto.mistOff < 0 || dto.mistOff > 3600)) {
      throw new BadRequestException('mistOff harus berada dalam rentang 0 - 3600 detik');
    }

    // Schema v2 Fan & Mist Maker Safety
    if (
      dto.fanVentilationSpeed !== undefined &&
      (dto.fanVentilationSpeed < 0 || dto.fanVentilationSpeed > 100)
    ) {
      throw new BadRequestException('fanVentilationSpeed harus berada dalam rentang 0 - 100 %');
    }
    if (
      dto.fanCoolingSpeed !== undefined &&
      (dto.fanCoolingSpeed < 0 || dto.fanCoolingSpeed > 100)
    ) {
      throw new BadRequestException('fanCoolingSpeed harus berada dalam rentang 0 - 100 %');
    }
    if (
      dto.maxOnDurationSeconds !== undefined &&
      (dto.maxOnDurationSeconds < 5 || dto.maxOnDurationSeconds > 600)
    ) {
      throw new BadRequestException('maxOnDurationSeconds harus berada dalam rentang 5 - 600 detik');
    }
    if (
      dto.cooldownSeconds !== undefined &&
      (dto.cooldownSeconds < 0 || dto.cooldownSeconds > 3600)
    ) {
      throw new BadRequestException('cooldownSeconds harus berada dalam rentang 0 - 3600 detik');
    }
  }

  /**
   * Validasi aturan relasional (lower <= target <= upper & fanCooling >= fanVentilation)
   */
  private validateRelationalRules(candidate: {
    tempSetpoint: number;
    tempLower: number;
    tempUpper: number;
    humiditySetpoint: number;
    humidityLower: number;
    humidityUpper: number;
    lightSetpoint: number;
    lightLower: number;
    lightUpper: number;
    fanVentilationSpeed?: number;
    fanCoolingSpeed?: number;
  }): void {
    if (candidate.tempLower > candidate.tempSetpoint) {
      throw new BadRequestException(
        `Batas bawah suhu (tempLower: ${candidate.tempLower}) tidak boleh lebih besar dari target suhu (tempSetpoint: ${candidate.tempSetpoint})`,
      );
    }
    if (candidate.tempSetpoint > candidate.tempUpper) {
      throw new BadRequestException(
        `Target suhu (tempSetpoint: ${candidate.tempSetpoint}) tidak boleh lebih besar dari batas atas suhu (tempUpper: ${candidate.tempUpper})`,
      );
    }

    if (candidate.humidityLower > candidate.humiditySetpoint) {
      throw new BadRequestException(
        `Batas bawah kelembapan (humidityLower: ${candidate.humidityLower}) tidak boleh lebih besar dari target kelembapan (humiditySetpoint: ${candidate.humiditySetpoint})`,
      );
    }
    if (candidate.humiditySetpoint > candidate.humidityUpper) {
      throw new BadRequestException(
        `Target kelembapan (humiditySetpoint: ${candidate.humiditySetpoint}) tidak boleh lebih besar dari batas atas kelembapan (humidityUpper: ${candidate.humidityUpper})`,
      );
    }

    if (candidate.lightLower > candidate.lightSetpoint) {
      throw new BadRequestException(
        `Batas bawah cahaya (lightLower: ${candidate.lightLower}) tidak boleh lebih besar dari target cahaya (lightSetpoint: ${candidate.lightSetpoint})`,
      );
    }
    if (candidate.lightSetpoint > candidate.lightUpper) {
      throw new BadRequestException(
        `Target cahaya (lightSetpoint: ${candidate.lightSetpoint}) tidak boleh lebih besar dari batas atas cahaya (lightUpper: ${candidate.lightUpper})`,
      );
    }
    if (
      candidate.fanVentilationSpeed !== undefined &&
      candidate.fanCoolingSpeed !== undefined &&
      candidate.fanCoolingSpeed < candidate.fanVentilationSpeed
    ) {
      throw new BadRequestException(
        `fanCoolingSpeed (${candidate.fanCoolingSpeed}) tidak boleh lebih rendah dari fanVentilationSpeed (${candidate.fanVentilationSpeed})`,
      );
    }
  }

  private mapToResponseDto(
    row: SetpointDbRow,
    overrideStatus?: SetpointSyncStatus,
    overrideError?: string,
  ): SetpointResponseDto {
    const memSync = this.syncStates.get(row.slave_key);

    const status: SetpointSyncStatus =
      overrideStatus ||
      (row.sync_status as SetpointSyncStatus) ||
      memSync?.syncStatus ||
      'DEFAULT_UNCONFIRMED';

    const activeVer =
      row.config_version !== undefined && row.config_version !== null && Number(row.config_version) > 0
        ? Number(row.config_version)
        : memSync?.activeVersion;

    const ackVer =
      row.ack_version !== undefined && row.ack_version !== null && Number(row.ack_version) > 0
        ? Number(row.ack_version)
        : memSync?.acknowledgedVersion;

    const error =
      overrideError !== undefined
        ? overrideError
        : (row.sync_error || memSync?.syncErrorReason || undefined);

    return {
      slaveKey: row.slave_key,
      tempSetpoint: Number(row.temp_target),
      tempLower: Number(row.temp_lower),
      tempUpper: Number(row.temp_upper),
      humiditySetpoint: Number(row.humidity_target),
      humidityLower: Number(row.humidity_lower),
      humidityUpper: Number(row.humidity_upper),
      lightSetpoint: Number(row.light_target),
      lightLower: Number(row.light_lower),
      lightUpper: Number(row.light_upper),
      intakeFanSpeed: Number(row.intake_fan_speed),
      exhaustFanSpeed: Number(row.exhaust_fan_speed),
      blowerDelay: Number(row.blower_delay),
      mistOff: Number(row.mist_off),
      fanVentilationSpeed: Number(row.fan_ventilation_speed ?? row.intake_fan_speed ?? 30),
      fanCoolingSpeed: Number(row.fan_cooling_speed ?? 100),
      maxOnDurationSeconds: Number(row.mist_max_on_duration_sec ?? 60),
      cooldownSeconds: Number(row.mist_cooldown_sec ?? row.mist_off ?? 120),
      updatedAt:
        row.updated_at instanceof Date
          ? row.updated_at.toISOString()
          : new Date(row.updated_at).toISOString(),
      syncStatus: status,
      activeVersion: activeVer,
      acknowledgedVersion: ackVer,
      syncErrorReason: error,
    };
  }
}
