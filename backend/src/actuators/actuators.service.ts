import {
  BadRequestException,
  Injectable,
  InternalServerErrorException,
  Logger,
  NotFoundException,
  OnModuleInit,
} from '@nestjs/common';
import type { ResultSetHeader, RowDataPacket } from 'mysql2/promise';
import { DatabaseService } from '../database/database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import type {
  ActuatorCommandState,
  ActuatorFeedbackState,
  GetActuatorsResponseDto,
  ModeAckDto,
  ModeMqttPayload,
  ModeSyncStatus,
  PostActuatorResponseDto,
  UpdateActuatorDto,
} from './dto/actuator.dto.js';

interface ChamberDbRow extends RowDataPacket {
  slave_key: string;
  display_name: string;
  is_active: number;
}

interface CommandDbRow extends RowDataPacket {
  slave_key: string;
  operating_mode: 'auto' | 'manual';
  mode_version?: number;
  mode_ack_version?: number;
  mode_sync_status?: ModeSyncStatus;
  mode_sync_error?: string | null;
  mode_sync_requested_at?: Date | string | null;
  mist_maker_mode: 'auto' | 'manual';
  mist_maker_command: number;
  blower_mode: 'auto' | 'manual';
  blower_command: number;
  intake_fan_mode: 'auto' | 'manual';
  intake_fan_speed: number;
  exhaust_fan_mode: 'auto' | 'manual';
  exhaust_fan_speed: number;
  lampu1_command: number;
  lampu2_command: number;
  lampu3_command: number;
  lampu4_command: number;
  lampu5_command: number;
  updated_at: Date | string;
}

interface FeedbackDbRow extends RowDataPacket {
  slave_key: string;
  mist_maker_state: number;
  blower_state: number;
  intake_fan_speed: number;
  exhaust_fan_speed: number;
  lampu1_state: number;
  lampu2_state: number;
  lampu3_state: number;
  lampu4_state: number;
  lampu5_state: number;
  last_reported: Date | string;
}

@Injectable()
export class ActuatorsService implements OnModuleInit {
  private readonly logger = new Logger(ActuatorsService.name);
  private readonly chamberLocks = new Map<string, Promise<void>>();
  private ackTimeoutMs = 10000; // Default: 10 detik

  private readonly allowedKeys = new Set([
    'actuator',
    'value',
    'mode',
    'operatingMode',
    'operating_mode',
    'mistMakerMode',
    'mist_maker_mode',
    'mistMakerCommand',
    'mist_maker_command',
    'mistMaker',
    'mist_maker',
    'blowerMode',
    'blower_mode',
    'blowerCommand',
    'blower_command',
    'blower',
    'intakeFanMode',
    'intake_fan_mode',
    'intakeFanSpeed',
    'intake_fan_speed',
    'intakefan',
    'intakeFan',
    'exhaustFanMode',
    'exhaust_fan_mode',
    'exhaustFanSpeed',
    'exhaust_fan_speed',
    'exhaustfan',
    'exhaustFan',
    'lampuCommand',
    'lampCommand',
    'lamp',
    'lampu',
    'lampu1Command',
    'lampu1_command',
    'lampu1',
    'lampu2Command',
    'lampu2_command',
    'lampu2',
    'lampu3Command',
    'lampu3_command',
    'lampu3',
    'lampu4Command',
    'lampu4_command',
    'lampu4',
    'lampu5Command',
    'lampu5_command',
    'lampu5',
  ]);

  constructor(
    private readonly databaseService: DatabaseService,
    private readonly mqttService: MqttService,
  ) {}

  onModuleInit(): void {
    this.mqttService.registerAckHandler(
      'MODE_ACK',
      async (slaveKey: string, ack: ModeAckDto) => {
        await this.handleModeAck(slaveKey, ack);
      },
    );
    this.logger.log('Mode ACK handler terdaftar pada MqttService.');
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
   * Antrian kunci serial per chamber untuk mencegah race condition pada permintaan bersamaan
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
   * Menangani ACK mode operasi yang dikirim oleh ESP32
   */
  async handleModeAck(slaveKey: string, ack: ModeAckDto): Promise<void> {
    if (!ack || typeof ack !== 'object') return;

    if (ack.slaveKey && ack.slaveKey !== slaveKey) {
      this.logger.warn(
        `[${slaveKey}] Mismatch slaveKey pada MODE_ACK: topik=${slaveKey}, payload=${ack.slaveKey}`,
      );
      return;
    }

    // Ambil data aktif dari database untuk memeriksa versi persisten
    let activeVersion = 0;
    try {
      const [rows] = await this.databaseService.query<CommandDbRow[]>(
        'SELECT mode_version, mode_ack_version, mode_sync_status FROM chamber_actuator_commands WHERE slave_key = ?',
        [slaveKey],
      );
      if (rows && rows.length > 0) {
        activeVersion = Number(rows[0].mode_version || 0);
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`Gagal membaca versi database untuk MODE_ACK: ${msg}`);
    }

    // Idempotensi: jika ACK versi lebih rendah dari versi target aktif, abaikan (stale ACK)
    if (activeVersion > 0 && ack.version < activeVersion) {
      this.logger.warn(
        `[${slaveKey}] Mengabaikan stale MODE_ACK v${ack.version} (activeVersion: v${activeVersion})`,
      );
      return;
    }

    const nextStatus: ModeSyncStatus = ack.accepted ? 'IN_SYNC' : 'REJECTED';
    const errorReason = ack.accepted ? null : (ack.errorReason || 'ESP32 menolak mode');

    try {
      await this.databaseService.query(
        'UPDATE chamber_actuator_commands SET mode_sync_status = ?, mode_ack_version = ?, mode_sync_error = ? WHERE slave_key = ?',
        [nextStatus, ack.version, errorReason, slaveKey],
      );
      this.logger.log(
        `[${slaveKey}] MODE_ACK v${ack.version} berhasil diproses: status=${nextStatus}`,
      );
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`Gagal memperbarui status MODE_ACK ke database: ${msg}`);
    }
  }

  /**
   * Mengambil target perintah tersimpan dan feedback terakhir aktuator untuk slaveKey tertentu.
   */
  async getActuators(slaveKey: string): Promise<GetActuatorsResponseDto> {
    this.validateSlaveKey(slaveKey);

    // 1. Pastikan chamber ada
    const chamber = await this.findChamber(slaveKey);
    if (!chamber) {
      throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
    }

    // 2. Ambil target perintah tersimpan
    const [commandRows] = await this.databaseService.query<CommandDbRow[]>(
      'SELECT * FROM chamber_actuator_commands WHERE slave_key = ?',
      [slaveKey],
    );

    let commands: ActuatorCommandState;
    if (!commandRows || commandRows.length === 0) {
      // Inisialisasi baris default jika belum ada
      commands = await this.createDefaultCommands(slaveKey);
    } else {
      const row = commandRows[0];
      // Evaluasi timeout ACK mode jika masih PENDING
      if (row.mode_sync_status === 'PENDING' && row.mode_sync_requested_at) {
        const requestedAtMs = new Date(row.mode_sync_requested_at).getTime();
        if (Date.now() - requestedAtMs > this.ackTimeoutMs) {
          await this.databaseService.query(
            "UPDATE chamber_actuator_commands SET mode_sync_status = 'TIMEOUT', mode_sync_error = 'ESP32 tidak merespons ACK dalam batas waktu' WHERE slave_key = ?",
            [slaveKey],
          );
          row.mode_sync_status = 'TIMEOUT';
          row.mode_sync_error = 'ESP32 tidak merespons ACK dalam batas waktu';
        }
      }
      commands = this.mapCommandRow(row);
    }

    // 3. Ambil feedback kondisi aktual terakhir jika tersedia
    const [feedbackRows] = await this.databaseService.query<FeedbackDbRow[]>(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      [slaveKey],
    );

    let feedback: ActuatorFeedbackState;
    if (feedbackRows && feedbackRows.length > 0) {
      feedback = this.mapFeedbackRow(feedbackRows[0]);
    } else {
      feedback = {
        mistMakerState: false,
        blowerState: false,
        intakeFanSpeed: 0,
        exhaustFanSpeed: 0,
        lampu1State: false,
        lampu2State: false,
        lampu3State: false,
        lampu4State: false,
        lampu5State: false,
        lastReported: null,
      };
    }

    return {
      slaveKey,
      commands,
      feedback,
    };
  }

  /**
   * Memperbarui target perintah aktuator, menyimpan ke basis data, dan mempublikasikan ke MQTT broker.
   */
  async updateActuators(
    slaveKey: string,
    dto: UpdateActuatorDto,
  ): Promise<PostActuatorResponseDto> {
    this.validateSlaveKey(slaveKey);

    return await this.withChamberLock(slaveKey, async () => {
      // 1. Cek chamber ada dan aktif
      const chamber = await this.findChamber(slaveKey);
      if (!chamber) {
        throw new NotFoundException(`Kabinet dengan key '${slaveKey}' tidak ditemukan`);
      }
      if (chamber.is_active !== 1) {
        throw new BadRequestException(`Kabinet '${slaveKey}' dalam status non-aktif`);
      }

      // 2. Validasi DTO ketat
      const { updates, mqttPayload } = this.parseAndValidatePayload(dto);

      let modePublished = false;
      let isModeUpdated = false;

      // 3. Jika operating_mode diperbarui, hitung versi monotonik dan siapkan sync
      if (updates['operating_mode'] !== undefined) {
        isModeUpdated = true;
        const [existingCmdRows] = await this.databaseService.query<CommandDbRow[]>(
          'SELECT mode_version FROM chamber_actuator_commands WHERE slave_key = ?',
          [slaveKey],
        );
        const currentModeVersion =
          existingCmdRows && existingCmdRows.length > 0
            ? Number(existingCmdRows[0].mode_version || 0)
            : 0;

        const nowSec = Math.floor(Date.now() / 1000);
        const nextModeVersion = Math.max(nowSec, currentModeVersion + 1);

        updates['mode_version'] = nextModeVersion;
        updates['mode_sync_status'] = 'PENDING';
        updates['mode_sync_error'] = null;
        updates['mode_sync_requested_at'] = new Date();

        // Simpan ke database terlebih dahulu
        try {
          await this.saveCommandUpdates(slaveKey, updates);
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Gagal menyimpan perintah mode [${slaveKey}]: ${msg}`);
          throw new InternalServerErrorException(
            `Gagal menyimpan perintah aktuator ke database: ${msg}`,
          );
        }

        // Publikasikan ke MQTT topik GerminationChamber/{slaveKey}/mode
        const modeTopic = `GerminationChamber/${slaveKey}/mode`;
        const modePayload: ModeMqttPayload = {
          slaveKey,
          mode: updates['operating_mode'] as 'auto' | 'manual',
          version: nextModeVersion,
          timestamp: nowSec,
        };

        try {
          modePublished = await this.mqttService.publish(
            modeTopic,
            JSON.stringify(modePayload),
            1,
            5000,
            true, // Retain flag true agar ESP32 menerima mode saat startup/reconnect
          );

          if (!modePublished) {
            await this.databaseService.query(
              "UPDATE chamber_actuator_commands SET mode_sync_status = 'FAILED', mode_sync_error = ? WHERE slave_key = ?",
              ['Gagal mempublikasikan payload mode ke broker MQTT', slaveKey],
            );
          }
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Kesalahan publikasi MQTT mode pada [${modeTopic}]: ${msg}`);
          modePublished = false;
          await this.databaseService.query(
            "UPDATE chamber_actuator_commands SET mode_sync_status = 'FAILED', mode_sync_error = ? WHERE slave_key = ?",
            [`Kesalahan publikasi MQTT mode: ${msg}`, slaveKey],
          );
        }
      } else {
        // Mode tidak diperbarui, hanya simpan perubahan fisik/aktuator ke DB
        try {
          await this.saveCommandUpdates(slaveKey, updates);
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Gagal menyimpan perintah aktuator [${slaveKey}]: ${msg}`);
          throw new InternalServerErrorException(
            `Gagal menyimpan perintah aktuator ke database: ${msg}`,
          );
        }
      }

      // 4. Publikasikan perintah aktuator fisik ke MQTT jika ada
      let physicalPublished = false;
      const mqttKeys = Object.keys(mqttPayload);

      if (mqttKeys.length > 0) {
        const topic = `GerminationChamber/${slaveKey}/control`;
        const jsonPayload = JSON.stringify(mqttPayload);

        try {
          physicalPublished = await this.mqttService.publish(topic, jsonPayload);
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Kesalahan publikasi MQTT fisik pada [${topic}]: ${msg}`);
          physicalPublished = false;
        }
      }

      // Tentukan status publikasi dan pesan balasan
      let published = false;
      let message = '';

      if (isModeUpdated && mqttKeys.length > 0) {
        published = modePublished && physicalPublished;
        message = published
          ? 'Perintah aktuator dan mode operasi berhasil disimpan dan dipublikasikan ke broker MQTT.'
          : 'Perintah berhasil disimpan di database, namun sebagian pengiriman ke broker MQTT gagal.';
      } else if (isModeUpdated) {
        published = modePublished;
        message = modePublished
          ? 'Mode operasi berhasil disimpan dan dipublikasikan ke broker MQTT.'
          : 'Mode operasi berhasil disimpan di database, namun pengiriman ke broker MQTT gagal.';
      } else if (mqttKeys.length > 0) {
        published = physicalPublished;
        message = physicalPublished
          ? 'Perintah aktuator berhasil disimpan dan dipublikasikan ke broker MQTT.'
          : 'Perintah aktuator berhasil disimpan di database, namun pengiriman ke broker MQTT gagal atau waktu tunggu habis.';
      } else {
        published = true;
        message = 'Konfigurasi mode aktuator berhasil diperbarui di database.';
      }

      // 5. Baca state terbaru dari database
      const [latestRows] = await this.databaseService.query<CommandDbRow[]>(
        'SELECT * FROM chamber_actuator_commands WHERE slave_key = ?',
        [slaveKey],
      );

      const latestCommands =
        latestRows && latestRows.length > 0
          ? this.mapCommandRow(latestRows[0])
          : await this.createDefaultCommands(slaveKey);

      return {
        success: true,
        slaveKey,
        published,
        message,
        mqttPayload: mqttKeys.length > 0 ? mqttPayload : null,
        commands: latestCommands,
      };
    });
  }

  // ===========================================================================
  // PRIVATE HELPER METHODS
  // ===========================================================================

  private validateSlaveKey(slaveKey: string): void {
    if (!slaveKey || typeof slaveKey !== 'string') {
      throw new BadRequestException('Parameter slaveKey harus berupa string yang valid');
    }
    const pattern = /^slave[1-9]\d*$/;
    if (!pattern.test(slaveKey.trim())) {
      throw new BadRequestException(
        `Format slaveKey '${slaveKey}' tidak valid. Harus mengikuti format 'slave1', 'slave2', dst.`,
      );
    }
  }

  private async findChamber(slaveKey: string): Promise<ChamberDbRow | null> {
    const [rows] = await this.databaseService.query<ChamberDbRow[]>(
      'SELECT slave_key, display_name, is_active FROM chambers WHERE slave_key = ?',
      [slaveKey],
    );
    if (!rows || rows.length === 0) {
      return null;
    }
    return rows[0];
  }

  private async createDefaultCommands(slaveKey: string): Promise<ActuatorCommandState> {
    await this.databaseService.query(
      `INSERT INTO chamber_actuator_commands (
        slave_key, operating_mode, mode_version, mode_ack_version, mode_sync_status,
        mist_maker_mode, mist_maker_command,
        blower_mode, blower_command,
        intake_fan_mode, intake_fan_speed,
        exhaust_fan_mode, exhaust_fan_speed,
        lampu1_command, lampu2_command, lampu3_command, lampu4_command, lampu5_command
      ) VALUES (?, 'auto', 0, 0, 'DEFAULT_UNCONFIRMED', 'auto', 0, 'auto', 0, 'auto', 60, 'auto', 50, 0, 0, 0, 0, 0)
      ON DUPLICATE KEY UPDATE updated_at = CURRENT_TIMESTAMP(3)`,
      [slaveKey],
    );

    const [rows] = await this.databaseService.query<CommandDbRow[]>(
      'SELECT * FROM chamber_actuator_commands WHERE slave_key = ?',
      [slaveKey],
    );
    return this.mapCommandRow(rows[0]);
  }

  private async saveCommandUpdates(
    slaveKey: string,
    updates: Record<string, unknown>,
  ): Promise<void> {
    // Pastikan baris sudah ada atau lakukan upsert
    const setClauses: string[] = [];
    const setParams: unknown[] = [];

    for (const [col, val] of Object.entries(updates)) {
      setClauses.push(`${col} = ?`);
      setParams.push(val);
    }
    setClauses.push('updated_at = CURRENT_TIMESTAMP(3)');
    setParams.push(slaveKey);

    const [updateResult] = await this.databaseService.query<ResultSetHeader>(
      `UPDATE chamber_actuator_commands SET ${setClauses.join(', ')} WHERE slave_key = ?`,
      setParams,
    );

    if (updateResult.affectedRows === 0) {
      // Baris belum ada, insert baru
      await this.createDefaultCommands(slaveKey);
      await this.databaseService.query(
        `UPDATE chamber_actuator_commands SET ${setClauses.join(', ')} WHERE slave_key = ?`,
        setParams,
      );
    }
  }

  private parseAndValidatePayload(dto: UpdateActuatorDto): {
    updates: Record<string, unknown>;
    mqttPayload: Record<string, unknown>;
  } {
    if (!dto || typeof dto !== 'object' || Array.isArray(dto)) {
      throw new BadRequestException('Payload harus berupa objek JSON');
    }

    const keys = Object.keys(dto);
    if (keys.length === 0) {
      throw new BadRequestException('Payload perintah tidak boleh kosong');
    }

    for (const key of keys) {
      if (!this.allowedKeys.has(key)) {
        throw new BadRequestException(`Field '${key}' tidak dikenal atau tidak didukung`);
      }
    }

    const updates: Record<string, unknown> = {};
    const mqttPayload: Record<string, unknown> = {};

    // -------------------------------------------------------------------------
    // Format 1: Target-based via field `actuator`
    // -------------------------------------------------------------------------
    if (dto.actuator !== undefined) {
      if (typeof dto.actuator !== 'string') {
        throw new BadRequestException("Field 'actuator' harus berupa string");
      }

      const act = dto.actuator.trim().toLowerCase();
      const rawMode = dto.mode;
      if (rawMode !== undefined) {
        if (rawMode !== 'auto' && rawMode !== 'manual') {
          throw new BadRequestException("Mode harus bernilai 'auto' atau 'manual'");
        }
      }

      switch (act) {
        case 'operating_mode':
        case 'operatingmode': {
          const modeVal = (dto.mode ?? dto.value) as unknown;
          if (modeVal !== 'auto' && modeVal !== 'manual') {
            throw new BadRequestException(
              "Nilai untuk 'operating_mode' harus 'auto' atau 'manual'",
            );
          }
          updates['operating_mode'] = modeVal;
          updates['mist_maker_mode'] = modeVal;
          updates['blower_mode'] = modeVal;
          updates['intake_fan_mode'] = modeVal;
          updates['exhaust_fan_mode'] = modeVal;
          break;
        }

        case 'mist_maker':
        case 'mistmaker': {
          if (rawMode !== undefined) {
            updates['mist_maker_mode'] = rawMode;
          }
          if (dto.value !== undefined) {
            if (typeof dto.value !== 'boolean') {
              throw new BadRequestException("Nilai 'mist_maker' harus boolean (true/false)");
            }
            updates['mist_maker_command'] = dto.value ? 1 : 0;
            mqttPayload['mist_maker'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'mist_maker' membutuhkan 'value' atau 'mode'");
          }
          break;
        }

        case 'blower': {
          if (rawMode !== undefined) {
            updates['blower_mode'] = rawMode;
          }
          if (dto.value !== undefined) {
            if (typeof dto.value !== 'boolean') {
              throw new BadRequestException("Nilai 'blower' harus boolean (true/false)");
            }
            updates['blower_command'] = dto.value ? 1 : 0;
            mqttPayload['blower'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'blower' membutuhkan 'value' atau 'mode'");
          }
          break;
        }

        case 'intake_fan':
        case 'intakefan': {
          if (rawMode !== undefined) {
            updates['intake_fan_mode'] = rawMode;
          }
          if (dto.value !== undefined) {
            this.validateFanSpeed(dto.value, 'intake_fan');
            updates['intake_fan_speed'] = dto.value;
            mqttPayload['intakefan'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'intake_fan' membutuhkan 'value' atau 'mode'");
          }
          break;
        }

        case 'exhaust_fan':
        case 'exhaustfan': {
          if (rawMode !== undefined) {
            updates['exhaust_fan_mode'] = rawMode;
          }
          if (dto.value !== undefined) {
            this.validateFanSpeed(dto.value, 'exhaust_fan');
            updates['exhaust_fan_speed'] = dto.value;
            mqttPayload['exhaustfan'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'exhaust_fan' membutuhkan 'value' atau 'mode'");
          }
          break;
        }

        case 'lamp':
        case 'lampu': {
          if (rawMode !== undefined && rawMode !== 'manual') {
            throw new BadRequestException("Lampu hanya mendukung mode 'manual'");
          }
          if (dto.value === undefined || typeof dto.value !== 'boolean') {
            throw new BadRequestException("Nilai 'lampu' harus boolean (true/false)");
          }
          const bVal = dto.value;
          for (let i = 1; i <= 5; i++) {
            updates[`lampu${i}_command`] = bVal ? 1 : 0;
            mqttPayload[`lampu${i}`] = bVal;
          }
          break;
        }

        case 'lampu1':
        case 'lampu2':
        case 'lampu3':
        case 'lampu4':
        case 'lampu5': {
          const num = act.slice(5);
          if (rawMode !== undefined && rawMode !== 'manual') {
            throw new BadRequestException("Lampu hanya mendukung mode 'manual'");
          }
          if (dto.value === undefined || typeof dto.value !== 'boolean') {
            throw new BadRequestException(`Nilai '${act}' harus boolean (true/false)`);
          }
          updates[`lampu${num}_command`] = dto.value ? 1 : 0;
          mqttPayload[`lampu${num}`] = dto.value;
          break;
        }

        default:
          throw new BadRequestException(
            `Nama aktuator '${dto.actuator}' tidak valid. Pilihan sah: mist_maker, blower, intake_fan, exhaust_fan, lampu, lampu1..lampu5, operating_mode`,
          );
      }
    }

    // -------------------------------------------------------------------------
    // Format 2: Direct / Batch field properties
    // -------------------------------------------------------------------------
    const opMode = dto.operatingMode ?? dto.operating_mode;
    if (opMode !== undefined) {
      if (opMode !== 'auto' && opMode !== 'manual') {
        throw new BadRequestException("operatingMode harus 'auto' atau 'manual'");
      }
      updates['operating_mode'] = opMode;
      updates['mist_maker_mode'] = opMode;
      updates['blower_mode'] = opMode;
      updates['intake_fan_mode'] = opMode;
      updates['exhaust_fan_mode'] = opMode;
    }

    const mmMode = dto.mistMakerMode ?? dto.mist_maker_mode;
    if (mmMode !== undefined) {
      if (mmMode !== 'auto' && mmMode !== 'manual') {
        throw new BadRequestException("mistMakerMode harus 'auto' atau 'manual'");
      }
      updates['mist_maker_mode'] = mmMode;
    }

    const mmCmd =
      dto.mistMakerCommand ?? dto.mist_maker_command ?? dto.mistMaker ?? dto.mist_maker;
    if (mmCmd !== undefined) {
      if (typeof mmCmd !== 'boolean') {
        throw new BadRequestException('mistMakerCommand harus boolean');
      }
      updates['mist_maker_command'] = mmCmd ? 1 : 0;
      mqttPayload['mist_maker'] = mmCmd;
    }

    const blwMode = dto.blowerMode ?? dto.blower_mode;
    if (blwMode !== undefined) {
      if (blwMode !== 'auto' && blwMode !== 'manual') {
        throw new BadRequestException("blowerMode harus 'auto' atau 'manual'");
      }
      updates['blower_mode'] = blwMode;
    }

    const blwCmd = dto.blowerCommand ?? dto.blower_command ?? dto.blower;
    if (blwCmd !== undefined) {
      if (typeof blwCmd !== 'boolean') {
        throw new BadRequestException('blowerCommand harus boolean');
      }
      updates['blower_command'] = blwCmd ? 1 : 0;
      mqttPayload['blower'] = blwCmd;
    }

    const ifMode = dto.intakeFanMode ?? dto.intake_fan_mode;
    if (ifMode !== undefined) {
      if (ifMode !== 'auto' && ifMode !== 'manual') {
        throw new BadRequestException("intakeFanMode harus 'auto' atau 'manual'");
      }
      updates['intake_fan_mode'] = ifMode;
    }

    const ifSpeed =
      dto.intakeFanSpeed ?? dto.intake_fan_speed ?? dto.intakefan ?? dto.intakeFan;
    if (ifSpeed !== undefined) {
      this.validateFanSpeed(ifSpeed, 'intakeFanSpeed');
      updates['intake_fan_speed'] = ifSpeed;
      mqttPayload['intakefan'] = ifSpeed;
    }

    const efMode = dto.exhaustFanMode ?? dto.exhaust_fan_mode;
    if (efMode !== undefined) {
      if (efMode !== 'auto' && efMode !== 'manual') {
        throw new BadRequestException("exhaustFanMode harus 'auto' atau 'manual'");
      }
      updates['exhaust_fan_mode'] = efMode;
    }

    const efSpeed =
      dto.exhaustFanSpeed ?? dto.exhaust_fan_speed ?? dto.exhaustfan ?? dto.exhaustFan;
    if (efSpeed !== undefined) {
      this.validateFanSpeed(efSpeed, 'exhaustFanSpeed');
      updates['exhaust_fan_speed'] = efSpeed;
      mqttPayload['exhaustfan'] = efSpeed;
    }

    const lampAll = dto.lampuCommand ?? dto.lampCommand ?? dto.lamp ?? dto.lampu;
    if (lampAll !== undefined) {
      if (typeof lampAll !== 'boolean') {
        throw new BadRequestException('lampuCommand harus boolean');
      }
      for (let i = 1; i <= 5; i++) {
        updates[`lampu${i}_command`] = lampAll ? 1 : 0;
        mqttPayload[`lampu${i}`] = lampAll;
      }
    }

    for (let i = 1; i <= 5; i++) {
      const lCmd =
        (dto as Record<string, unknown>)[`lampu${i}Command`] ??
        (dto as Record<string, unknown>)[`lampu${i}_command`] ??
        (dto as Record<string, unknown>)[`lampu${i}`];
      if (lCmd !== undefined) {
        if (typeof lCmd !== 'boolean') {
          throw new BadRequestException(`lampu${i}Command harus boolean`);
        }
        updates[`lampu${i}_command`] = lCmd ? 1 : 0;
        mqttPayload[`lampu${i}`] = lCmd;
      }
    }

    if (Object.keys(updates).length === 0) {
      throw new BadRequestException('Tidak ada data perintah yang valid untuk diperbarui');
    }

    return { updates, mqttPayload };
  }

  private validateFanSpeed(val: unknown, fieldName: string): void {
    if (
      typeof val !== 'number' ||
      !Number.isInteger(val) ||
      val < 0 ||
      val > 100
    ) {
      throw new BadRequestException(`Nilai '${fieldName}' harus berupa integer antara 0 dan 100`);
    }
  }

  private mapCommandRow(row: CommandDbRow): ActuatorCommandState {
    return {
      operatingMode: row.operating_mode,
      modeVersion: Number(row.mode_version || 0),
      modeAckVersion: Number(row.mode_ack_version || 0),
      modeSyncStatus: (row.mode_sync_status as ModeSyncStatus) || 'DEFAULT_UNCONFIRMED',
      modeSyncError: row.mode_sync_error ?? null,
      modeSyncRequestedAt: row.mode_sync_requested_at
        ? (row.mode_sync_requested_at instanceof Date
            ? row.mode_sync_requested_at.toISOString()
            : String(row.mode_sync_requested_at))
        : null,
      mistMakerMode: row.mist_maker_mode,
      mistMakerCommand: Boolean(row.mist_maker_command),
      blowerMode: row.blower_mode,
      blowerCommand: Boolean(row.blower_command),
      intakeFanMode: row.intake_fan_mode,
      intakeFanSpeed: Number(row.intake_fan_speed),
      exhaustFanMode: row.exhaust_fan_mode,
      exhaustFanSpeed: Number(row.exhaust_fan_speed),
      lampu1Command: Boolean(row.lampu1_command),
      lampu2Command: Boolean(row.lampu2_command),
      lampu3Command: Boolean(row.lampu3_command),
      lampu4Command: Boolean(row.lampu4_command),
      lampu5Command: Boolean(row.lampu5_command),
      updatedAt:
        row.updated_at instanceof Date
          ? row.updated_at.toISOString()
          : String(row.updated_at),
    };
  }

  private mapFeedbackRow(row: FeedbackDbRow): ActuatorFeedbackState {
    return {
      mistMakerState: Boolean(row.mist_maker_state),
      blowerState: Boolean(row.blower_state),
      intakeFanSpeed: Number(row.intake_fan_speed),
      exhaustFanSpeed: Number(row.exhaust_fan_speed),
      lampu1State: Boolean(row.lampu1_state),
      lampu2State: Boolean(row.lampu2_state),
      lampu3State: Boolean(row.lampu3_state),
      lampu4State: Boolean(row.lampu4_state),
      lampu5State: Boolean(row.lampu5_state),
      lastReported:
        row.last_reported instanceof Date
          ? row.last_reported.toISOString()
          : String(row.last_reported),
    };
  }
}
