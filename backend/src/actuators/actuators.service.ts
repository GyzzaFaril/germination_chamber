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
import {
  type ChamberRuntimeTelemetryState,
  MqttService,
} from '../mqtt/mqtt.service.js';
import type {
  ActuatorCommandState,
  ActuatorFeedbackState,
  CommandAckDto,
  CommandAuditActionType,
  CommandAuditLogRecord,
  CommandStatus,
  GetActuatorsResponseDto,
  ModeAckDto,
  ModeMqttPayload,
  ModeSyncStatus,
  PostActuatorResponseDto,
  UpdateActuatorDto,
} from './dto/actuator.dto.js';

interface QueryExecutor {
  query: DatabaseService['query'];
}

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
  led_heater_mode?: 'auto' | 'manual';
  fan_mode?: 'auto' | 'manual';
  mist_maker_command: number;
  led_heater_command?: number;
  fan_speed?: number;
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
  last_command_id?: string | null;
  last_command_status?: CommandStatus | null;
  last_command_error?: string | null;
  last_command_requested_at?: Date | string | null;
  updated_at: Date | string;
}

interface FeedbackDbRow extends RowDataPacket {
  slave_key: string;
  mist_maker_state: number;
  led_heater_state?: number;
  blower_state: number;
  intake_fan_speed: number;
  exhaust_fan_speed: number;
  fan_speed?: number;
  lampu1_state: number;
  lampu2_state: number;
  lampu3_state: number;
  lampu4_state: number;
  lampu5_state: number;
  controller_mode?: string | null;
  controller_state?: string | null;
  safety_override?: number;
  physical_outputs_enabled?: number | null;
  requested_led_heater?: number | null;
  requested_mist_maker?: number | null;
  requested_fan_speed?: number | null;
  mist_cooldown_remaining_sec?: number | null;
  mist_on_elapsed_sec?: number | null;
  mist_maker_mode?: string | null;
  led_heater_mode?: string | null;
  fan_mode?: string | null;
  last_reported: Date | string;
}

interface CommandAuditDbRow extends RowDataPacket {
  id: number;
  slave_key: string;
  command_id: string | null;
  action_type: CommandAuditActionType;
  actuator: string;
  requested_value: string;
  status: CommandStatus;
  error_reason: string | null;
  created_at: Date | string;
  updated_at: Date | string;
}

interface TrackedCommandRecord {
  commandId: string;
  slaveKey: string;
  status: CommandStatus;
  errorReason: string | null;
  requestedAt: number;
}

@Injectable()
export class ActuatorsService implements OnModuleInit {
  private readonly logger = new Logger(ActuatorsService.name);
  private readonly chamberLocks = new Map<string, Promise<void>>();
  private readonly trackedCommands = new Map<string, TrackedCommandRecord>();
  private ackTimeoutMs = 10000; // Default: 10 detik

  private readonly allowedKeys = new Set([
    'command_id',
    'commandId',
    'actuator',
    'value',
    'mode',
    'led_heater',
    'ledHeater',
    'fan',
    'fan_speed',
    'fanSpeed',
    'operatingMode',
    'operating_mode',
    'mistMakerMode',
    'mist_maker_mode',
    'ledHeaterMode',
    'led_heater_mode',
    'fanMode',
    'fan_mode',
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
  ) { }

  onModuleInit(): void {
    this.mqttService.registerAckHandler(
      'MODE_ACK',
      async (slaveKey: string, ack: ModeAckDto) => {
        await this.handleModeAck(slaveKey, ack);
      },
    );
    this.mqttService.registerAckHandler(
      'COMMAND_ACK',
      async (slaveKey: string, ack: CommandAckDto) => {
        await this.handleCommandAck(slaveKey, ack);
      },
    );
    this.logger.log('Mode ACK & Command ACK handlers terdaftar pada MqttService.');
  }

  /**
   * Menangani COMMAND_ACK dari ESP32 berdasarkan command_id
   */
  async handleCommandAck(slaveKey: string, ack: CommandAckDto): Promise<void> {
    if (!ack || typeof ack !== 'object' || !ack.command_id) {
      this.logger.warn(`[${slaveKey}] COMMAND_ACK tidak valid (command_id hilang).`);
      return;
    }

    if (ack.slaveKey && ack.slaveKey !== slaveKey) {
      this.logger.warn(
        `[${slaveKey}] Mismatch slaveKey pada COMMAND_ACK: topik=${slaveKey}, payload=${ack.slaveKey}`,
      );
      return;
    }

    const commandId = String(ack.command_id).trim();
    const key = `${slaveKey}:${commandId}`;
    let existing = this.trackedCommands.get(key);

    // Fallback ke database jika command dikirim sebelum backend restart
    if (!existing) {
      try {
        const [auditRows] = await this.databaseService.query<CommandAuditDbRow[]>(
          `SELECT id, slave_key, command_id, action_type, actuator, requested_value, status, error_reason, created_at, updated_at
           FROM chamber_command_audit_logs
           WHERE slave_key = ? AND command_id = ?
           ORDER BY id DESC
           LIMIT 1`,
          [slaveKey, commandId],
        );
        if (auditRows && auditRows.length > 0) {
          const row = auditRows[0];
          const createdMs =
            row.created_at instanceof Date
              ? row.created_at.getTime()
              : new Date(String(row.created_at)).getTime();
          existing = {
            commandId,
            slaveKey,
            status: row.status,
            errorReason: row.error_reason ?? null,
            requestedAt: Number.isFinite(createdMs) ? createdMs : Date.now(),
          };
          this.trackedCommands.set(key, existing);
        }
      } catch (err: unknown) {
        const msg = err instanceof Error ? err.message : String(err);
        this.logger.error(
          `[${slaveKey}] Gagal memeriksa histori COMMAND_ACK '${commandId}' di database: ${msg}`,
        );
        return;
      }
    }

    if (!existing) {
      this.logger.warn(
        `[${slaveKey}] COMMAND_ACK diterima untuk command_id tidak dikenal '${commandId}'. Diabaikan secara aman.`,
      );
      return;
    }

    // Duplicate / final-state ACK protection: APPLIED, REJECTED, FAILED, atau TIMEOUT diabaikan secara idempoten
    if (
      existing.status === 'APPLIED' ||
      existing.status === 'REJECTED' ||
      existing.status === 'FAILED' ||
      existing.status === 'TIMEOUT'
    ) {
      this.logger.debug(
        `[${slaveKey}] Duplicate atau terlambat COMMAND_ACK untuk '${commandId}' (status=${existing.status}). Diabaikan.`,
      );
      return;
    }

    // Delayed ACK melewati batas timeout -> transisikan ke TIMEOUT tanpa mengorupsi perintah baru
    const nowMs = Date.now();
    if (existing.status === 'PENDING' && nowMs - existing.requestedAt > this.ackTimeoutMs) {
      const timeoutReason = 'Batas waktu respons COMMAND_ACK dari ESP32 tercapai';
      try {
        await this.databaseService.withTransaction(async (conn) => {
          await conn.query(
            `UPDATE chamber_actuator_commands
             SET last_command_status = 'TIMEOUT', last_command_error = ?
             WHERE slave_key = ? AND last_command_id = ? AND last_command_status = 'PENDING'`,
            [timeoutReason, slaveKey, commandId],
          );
          await conn.query(
            `UPDATE chamber_command_audit_logs
             SET status = 'TIMEOUT', error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
             WHERE slave_key = ? AND command_id = ? AND status = 'PENDING'`,
            [timeoutReason, slaveKey, commandId],
          );
        });
        existing.status = 'TIMEOUT';
        existing.errorReason = timeoutReason;
        this.trackedCommands.set(key, existing);
      } catch (err: unknown) {
        const msg = err instanceof Error ? err.message : String(err);
        this.logger.error(
          `[${slaveKey}] Gagal menyimpan status TIMEOUT COMMAND_ACK '${commandId}': ${msg}`,
        );
      }
      this.logger.warn(
        `[${slaveKey}] Mengabaikan delayed COMMAND_ACK untuk '${commandId}' karena sudah melewati batas waktu (${this.ackTimeoutMs} ms).`,
      );
      return;
    }

    const nextStatus: CommandStatus = ack.accepted ? 'APPLIED' : 'REJECTED';
    const errorReason = ack.accepted
      ? null
      : String(ack.errorReason || 'ESP32 menolak perintah aktuator').slice(0, 255);

    try {
      await this.databaseService.withTransaction(async (conn) => {
        await conn.query(
          `UPDATE chamber_actuator_commands
           SET last_command_status = ?, last_command_error = ?
           WHERE slave_key = ? AND last_command_id = ? AND (last_command_status IS NULL OR last_command_status = 'PENDING')`,
          [nextStatus, errorReason, slaveKey, commandId],
        );
        await conn.query(
          `UPDATE chamber_command_audit_logs
           SET status = ?, error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
           WHERE slave_key = ? AND command_id = ? AND status = 'PENDING'`,
          [nextStatus, errorReason, slaveKey, commandId],
        );
      });

      existing.status = nextStatus;
      existing.errorReason = errorReason;
      this.trackedCommands.set(key, existing);
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(
        `[${slaveKey}] Gagal memperbarui status COMMAND_ACK '${commandId}' ke database: ${msg}`,
      );
      return;
    }

    if (ack.accepted) {
      this.logger.log(`[${slaveKey}] COMMAND_ACK '${commandId}' APPLIED oleh ESP32.`);
    } else {
      this.logger.warn(`[${slaveKey}] COMMAND_ACK '${commandId}' REJECTED: ${errorReason}`);
    }
  }

  /**
   * Mengambil status terkini dari sebuah command_id (termasuk evaluasi timeout)
   */
  getCommandStatus(slaveKey: string, commandId: string, now = Date.now()): TrackedCommandRecord | null {
    const key = `${slaveKey}:${commandId}`;
    const rec = this.trackedCommands.get(key);
    if (!rec) return null;
    if (rec.status === 'PENDING' && now - rec.requestedAt > this.ackTimeoutMs) {
      rec.status = 'TIMEOUT';
      rec.errorReason = 'Batas waktu respons COMMAND_ACK dari ESP32 tercapai';
    }
    return { ...rec };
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
    let releaseLock: () => void = () => { };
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
    let activeSyncStatus: ModeSyncStatus | undefined;
    let activeAckVersion = 0;
    try {
      const [rows] = await this.databaseService.query<CommandDbRow[]>(
        'SELECT mode_version, mode_ack_version, mode_sync_status FROM chamber_actuator_commands WHERE slave_key = ?',
        [slaveKey],
      );
      if (rows && rows.length > 0) {
        activeVersion = Number(rows[0].mode_version || 0);
        activeAckVersion = Number(rows[0].mode_ack_version || 0);
        activeSyncStatus = rows[0].mode_sync_status;
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`Gagal membaca versi database untuk MODE_ACK: ${msg}`);
      return;
    }

    // Idempotensi & Delayed ACK protection: jika ACK versi lebih rendah dari versi target aktif, abaikan (stale ACK)
    if (activeVersion > 0 && ack.version < activeVersion) {
      this.logger.warn(
        `[${slaveKey}] Mengabaikan stale MODE_ACK v${ack.version} (activeVersion: v${activeVersion})`,
      );
      return;
    }

    const ackCommandId =
      typeof ack.command_id === 'string' && ack.command_id.trim().length > 0
        ? ack.command_id.trim()
        : undefined;

    if (ackCommandId) {
      const tracked = this.trackedCommands.get(`${slaveKey}:${ackCommandId}`);
      if (
        tracked &&
        (tracked.status === 'APPLIED' ||
          tracked.status === 'REJECTED' ||
          tracked.status === 'FAILED' ||
          tracked.status === 'TIMEOUT')
      ) {
        this.logger.debug(
          `[${slaveKey}] Duplicate atau sudah selesai MODE_ACK untuk command_id '${ackCommandId}' (status=${tracked.status}). Diabaikan.`,
        );
        return;
      }
    } else if (
      activeSyncStatus === 'TIMEOUT' ||
      (activeAckVersion === ack.version &&
        ((ack.accepted && activeSyncStatus === 'IN_SYNC') ||
          (!ack.accepted && activeSyncStatus === 'REJECTED')))
    ) {
      this.logger.debug(
        `[${slaveKey}] Duplicate atau expired MODE_ACK v${ack.version} (status=${activeSyncStatus}). Diabaikan.`,
      );
      return;
    }

    const nextStatus: ModeSyncStatus = ack.accepted ? 'IN_SYNC' : 'REJECTED';
    const nextAuditStatus: CommandStatus = ack.accepted ? 'APPLIED' : 'REJECTED';
    const errorReason = ack.accepted
      ? null
      : String(ack.errorReason || 'ESP32 menolak mode').slice(0, 255);

    try {
      await this.databaseService.withTransaction(async (conn) => {
        await conn.query(
          'UPDATE chamber_actuator_commands SET mode_sync_status = ?, mode_ack_version = ?, mode_sync_error = ? WHERE slave_key = ?',
          [nextStatus, ack.version, errorReason, slaveKey],
        );

        if (ackCommandId) {
          await conn.query(
            `UPDATE chamber_actuator_commands
             SET last_command_status = ?, last_command_error = ?
             WHERE slave_key = ? AND last_command_id = ? AND (last_command_status IS NULL OR last_command_status = 'PENDING')`,
            [nextAuditStatus, errorReason, slaveKey, ackCommandId],
          );
          await conn.query(
            `UPDATE chamber_command_audit_logs
             SET status = ?, error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
             WHERE slave_key = ? AND command_id = ? AND status = 'PENDING'`,
            [nextAuditStatus, errorReason, slaveKey, ackCommandId],
          );
        } else {
          await conn.query(
            `UPDATE chamber_command_audit_logs
             SET status = ?, error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
             WHERE slave_key = ? AND action_type = 'MODE_CHANGE' AND actuator = 'all' AND status = 'PENDING'
             ORDER BY id DESC
             LIMIT 1`,
            [nextAuditStatus, errorReason, slaveKey],
          );
        }
      });

      if (ackCommandId) {
        const tracked = this.trackedCommands.get(`${slaveKey}:${ackCommandId}`);
        if (tracked) {
          tracked.status = nextAuditStatus;
          tracked.errorReason = errorReason;
        }
      }

      this.logger.log(
        `[${slaveKey}] MODE_ACK v${ack.version} berhasil diproses: status=${nextStatus}`,
      );
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal memperbarui status MODE_ACK ke database: ${msg}`);
    }
  }

  /**
   * Mengevaluasi dan mempersistensikan perintah PENDING yang telah melewati batas waktu ACK
   */
  async reconcileCommandTimeouts(slaveKey: string, now = Date.now()): Promise<void> {
    this.validateSlaveKey(slaveKey);
    const cutoffDate = new Date(now - this.ackTimeoutMs);
    const timeoutMsg = 'ESP32 tidak merespons ACK dalam batas waktu';

    try {
      await this.databaseService.withTransaction(async (conn) => {
        await conn.query(
          `UPDATE chamber_actuator_commands
           SET mode_sync_status = 'TIMEOUT', mode_sync_error = ?
           WHERE slave_key = ? AND mode_sync_status = 'PENDING' AND mode_sync_requested_at IS NOT NULL AND mode_sync_requested_at <= ?`,
          [timeoutMsg, slaveKey, cutoffDate],
        );
        await conn.query(
          `UPDATE chamber_actuator_commands
           SET last_command_status = 'TIMEOUT', last_command_error = ?
           WHERE slave_key = ? AND last_command_status = 'PENDING' AND last_command_requested_at IS NOT NULL AND last_command_requested_at <= ?`,
          [timeoutMsg, slaveKey, cutoffDate],
        );
        await conn.query(
          `UPDATE chamber_command_audit_logs
           SET status = 'TIMEOUT', error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
           WHERE slave_key = ? AND status = 'PENDING' AND created_at <= ?`,
          [timeoutMsg, slaveKey, cutoffDate],
        );
      });

      for (const [key, rec] of this.trackedCommands.entries()) {
        if (
          rec.slaveKey === slaveKey &&
          rec.status === 'PENDING' &&
          now - rec.requestedAt > this.ackTimeoutMs
        ) {
          rec.status = 'TIMEOUT';
          rec.errorReason = timeoutMsg;
          this.trackedCommands.set(key, rec);
        }
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`[${slaveKey}] Gagal merekonsiliasi timeout perintah di database: ${msg}`);
    }
  }

  /**
   * Membaca riwayat audit perintah dari tabel chamber_command_audit_logs
   */
  async getCommandAuditLogs(
    slaveKey: string,
    limit = 50,
  ): Promise<CommandAuditLogRecord[]> {
    this.validateSlaveKey(slaveKey);
    const safeLimit = Math.max(1, Math.min(200, Math.trunc(limit)));
    await this.reconcileCommandTimeouts(slaveKey);

    const [rows] = await this.databaseService.query<CommandAuditDbRow[]>(
      `SELECT id, slave_key, command_id, action_type, actuator, requested_value, status, error_reason, created_at, updated_at
       FROM chamber_command_audit_logs
       WHERE slave_key = ?
       ORDER BY id DESC
       LIMIT ?`,
      [slaveKey, safeLimit],
    );

    return (rows || []).map((r) => ({
      id: Number(r.id),
      slaveKey: r.slave_key,
      commandId: r.command_id ?? null,
      actionType: r.action_type,
      actuator: r.actuator,
      requestedValue: r.requested_value,
      status: r.status,
      errorReason: r.error_reason ?? null,
      createdAt:
        r.created_at instanceof Date ? r.created_at.toISOString() : String(r.created_at),
      updatedAt:
        r.updated_at instanceof Date ? r.updated_at.toISOString() : String(r.updated_at),
    }));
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
      const nowMs = Date.now();
      const modeTimedOut =
        row.mode_sync_status === 'PENDING' &&
        Boolean(row.mode_sync_requested_at) &&
        nowMs - new Date(row.mode_sync_requested_at!).getTime() > this.ackTimeoutMs;
      const cmdTimedOut =
        row.last_command_status === 'PENDING' &&
        Boolean(row.last_command_requested_at) &&
        nowMs - new Date(row.last_command_requested_at!).getTime() > this.ackTimeoutMs;
      const trackedTimedOut = this.hasExpiredTrackedCommand(slaveKey, nowMs);

      if (modeTimedOut || cmdTimedOut || trackedTimedOut) {
        await this.reconcileCommandTimeouts(slaveKey, nowMs);
        const timeoutMsg = 'ESP32 tidak merespons ACK dalam batas waktu';
        if (modeTimedOut) {
          row.mode_sync_status = 'TIMEOUT';
          row.mode_sync_error = timeoutMsg;
        }
        if (cmdTimedOut) {
          row.last_command_status = 'TIMEOUT';
          row.last_command_error = timeoutMsg;
        }
      }
      commands = this.mapCommandRow(row);
    }

    // 3. Ambil feedback kondisi aktual terakhir jika tersedia
    const [feedbackRows] = await this.databaseService.query<FeedbackDbRow[]>(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      [slaveKey],
    );

    const runtime = this.mqttService.getLatestRuntimeState?.(slaveKey) ?? null;

    let feedback: ActuatorFeedbackState;
    if (feedbackRows && feedbackRows.length > 0) {
      feedback = this.mapFeedbackRow(feedbackRows[0], runtime);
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
        ...(runtime
          ? {
            physicalOutputsEnabled: runtime.physicalOutputsEnabled,
            requestedActuators: runtime.actuatorRequested,
            mistCooldownRemainingSec: runtime.mistCooldownRemainingSec,
            mistOnElapsedSec: runtime.mistOnElapsedSec,
            actuatorModes: runtime.actuatorModes,
          }
          : {}),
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
      const {
        updates,
        mqttPayload,
        commandId,
        explicitCommandId,
        modeTarget,
        isLegacyPayload,
      } = this.parseAndValidatePayload(dto);

      const auditDesc = this.deriveAuditDescriptor(
        dto,
        updates,
        mqttPayload,
        modeTarget,
      );

      // DEF-02: Validasi duplikasi command_id (memori & SQL) sebelum menulis audit baru atau mempublikasikan
      if (commandId) {
        const existingCmd = this.trackedCommands.get(`${slaveKey}:${commandId}`);
        if (existingCmd) {
          throw new BadRequestException(
            `Duplicate command_id '${commandId}' sudah pernah dikirim (status=${existingCmd.status})`,
          );
        }

        if (explicitCommandId) {
          const [dupRows] = await this.databaseService.query<CommandAuditDbRow[]>(
            `SELECT id, slave_key, command_id, action_type, actuator, requested_value, status, error_reason, created_at, updated_at
             FROM chamber_command_audit_logs
             WHERE slave_key = ? AND command_id = ?
             ORDER BY id DESC
             LIMIT 1`,
            [slaveKey, explicitCommandId],
          );
          if (dupRows && dupRows.length > 0) {
            const dup = dupRows[0];
            this.trackedCommands.set(`${slaveKey}:${explicitCommandId}`, {
              commandId: explicitCommandId,
              slaveKey,
              status: dup.status,
              errorReason: dup.error_reason ?? null,
              requestedAt:
                dup.created_at instanceof Date
                  ? dup.created_at.getTime()
                  : Date.now(),
            });
            throw new BadRequestException(
              `Duplicate command_id '${explicitCommandId}' sudah pernah dikirim (status=${dup.status})`,
            );
          }
        }
      }

      // AUD-06: Tolak payload legacy (blower, intakefan, exhaustfan, lampu2..5) pada chamber Firmware v2 aktif
      if (isLegacyPayload && this.mqttService.isV2ActiveChamber?.(slaveKey)) {
        const legacyErr =
          'Payload aktuator legacy (blower/intakefan/exhaustfan/lampu2..5) tidak didukung pada chamber Firmware v2.';
        await this.recordPrePublishRejection(
          slaveKey,
          explicitCommandId ?? null,
          auditDesc,
          legacyErr,
        );
        throw new BadRequestException(legacyErr);
      }

      // DEF-02 + Independent Mode Guard: tolak perintah manual aktuator v2 saat aktuator target dalam mode AUTO
      const isV2ManualActuatorCmd =
        updates['operating_mode'] === undefined &&
        modeTarget === undefined &&
        typeof mqttPayload['actuator'] === 'string' &&
        dto.mode !== 'manual';

      if (isV2ManualActuatorCmd) {
        const targetAct = String(mqttPayload['actuator']);
        const [modeRows] = await this.databaseService.query<CommandDbRow[]>(
          'SELECT operating_mode, mode_sync_status, mist_maker_mode, led_heater_mode, fan_mode FROM chamber_actuator_commands WHERE slave_key = ?',
          [slaveKey],
        );
        if (modeRows && modeRows.length > 0) {
          const row = modeRows[0];
          let targetMode: 'auto' | 'manual' = row.operating_mode;
          if (targetAct === 'mist_maker') {
            targetMode = row.mist_maker_mode ?? row.operating_mode;
          } else if (targetAct === 'led_heater') {
            targetMode = row.led_heater_mode ?? row.operating_mode;
          } else if (targetAct === 'fan') {
            targetMode = row.fan_mode ?? row.operating_mode;
          }
          if (row.mode_sync_status === 'DEFAULT_UNCONFIRMED') {
            const runtimeModes =
              this.mqttService.getLatestRuntimeState?.(slaveKey)?.actuatorModes;
            const reportedRaw =
              targetAct === 'mist_maker'
                ? runtimeModes?.mistMaker
                : targetAct === 'led_heater'
                  ? runtimeModes?.ledHeater
                  : targetAct === 'fan'
                    ? runtimeModes?.fan
                    : null;
            if (reportedRaw === 'MANUAL') {
              targetMode = 'manual';
            } else if (reportedRaw === 'AUTO') {
              targetMode = 'auto';
            }
          }
          if (targetMode === 'auto') {
            const autoRejectMsg = `Perintah manual ditolak: Aktuator '${targetAct}' / Chamber dalam mode AUTO. Ubah ke mode MANUAL terlebih dahulu.`;
            await this.recordPrePublishRejection(
              slaveKey,
              commandId ?? null,
              auditDesc,
              autoRejectMsg,
            );
            throw new BadRequestException(autoRejectMsg);
          }
        }
      }

      let modePublished = false;
      let isModeUpdated = false;
      let auditLogId = 0;
      const mqttKeys = Object.keys(mqttPayload);

      // 3. Jika operating_mode global ATAU mode individual aktuator diperbarui, hitung versi monotonik dan siapkan sync
      if (updates['operating_mode'] !== undefined || modeTarget !== undefined) {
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

        // Simpan ke database secara transaksional (chamber_actuator_commands + chamber_command_audit_logs)
        try {
          auditLogId = await this.databaseService.withTransaction(async (conn) => {
            await this.saveCommandUpdates(slaveKey, updates, conn);
            const [ins] = await conn.query<ResultSetHeader>(
              `INSERT INTO chamber_command_audit_logs (
                slave_key, command_id, action_type, actuator, requested_value, status, error_reason
              ) VALUES (?, ?, ?, ?, ?, 'PENDING', NULL)`,
              [
                slaveKey,
                commandId ?? null,
                auditDesc.actionType,
                auditDesc.actuator,
                auditDesc.requestedValue,
              ],
            );
            return Number(ins?.insertId || 0);
          });
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(
            `Gagal menyimpan perintah mode [${slaveKey}] (actuator=${auditDesc.actuator}, cmd=${commandId ?? '-'}): ${msg}`,
          );
          throw new InternalServerErrorException(
            `Gagal menyimpan perintah aktuator ke database: ${msg}`,
          );
        }

        // Publikasikan ke MQTT topik GerminationChamber/{slaveKey}/mode
        const modeTopic = `GerminationChamber/${slaveKey}/mode`;
        const isPerActuatorMode = modeTarget !== undefined;
        const modePayload: ModeMqttPayload = isPerActuatorMode
          ? {
            ...(commandId ? { command_id: commandId } : {}),
            slaveKey,
            actuator: modeTarget.actuator,
            mode: modeTarget.mode.toUpperCase() as 'AUTO' | 'MANUAL',
            version: nextModeVersion,
            timestamp: nowSec,
          }
          : {
            ...(commandId ? { command_id: commandId } : {}),
            slaveKey,
            mode: updates['operating_mode'] as 'auto' | 'manual',
            version: nextModeVersion,
            timestamp: nowSec,
          };

        if (isPerActuatorMode && commandId) {
          this.trackedCommands.set(`${slaveKey}:${commandId}`, {
            commandId,
            slaveKey,
            status: 'PENDING',
            errorReason: null,
            requestedAt: Date.now(),
          });
        }

        let modeFailReason: string | null = null;
        try {
          modePublished = await this.mqttService.publish(
            modeTopic,
            JSON.stringify(modePayload),
            1,
            5000,
            !isPerActuatorMode,
          );
          if (!modePublished) {
            modeFailReason = 'Gagal mempublikasikan payload mode ke broker MQTT';
          }
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Kesalahan publikasi MQTT mode pada [${modeTopic}]: ${msg}`);
          modePublished = false;
          modeFailReason = `Kesalahan publikasi MQTT mode: ${msg}`.slice(0, 255);
        }

        if (!modePublished && modeFailReason) {
          if (isPerActuatorMode && commandId) {
            this.trackedCommands.set(`${slaveKey}:${commandId}`, {
              commandId,
              slaveKey,
              status: 'FAILED',
              errorReason: modeFailReason,
              requestedAt: Date.now(),
            });
          }
          try {
            await this.databaseService.withTransaction(async (conn) => {
              if (isPerActuatorMode && commandId) {
                await conn.query(
                  "UPDATE chamber_actuator_commands SET mode_sync_status = 'FAILED', mode_sync_error = ?, last_command_status = 'FAILED', last_command_error = ? WHERE slave_key = ?",
                  [modeFailReason, modeFailReason, slaveKey],
                );
              } else {
                await conn.query(
                  "UPDATE chamber_actuator_commands SET mode_sync_status = 'FAILED', mode_sync_error = ? WHERE slave_key = ?",
                  [modeFailReason, slaveKey],
                );
              }
              await this.markAuditRowFailed(
                conn,
                auditLogId,
                slaveKey,
                commandId ?? null,
                modeFailReason!,
              );
            });
          } catch (dbErr: unknown) {
            const m = dbErr instanceof Error ? dbErr.message : String(dbErr);
            this.logger.error(
              `[${slaveKey}] Gagal menyimpan status FAILED mode ke database: ${m}`,
            );
          }
        }
      } else {
        // Mode tidak diperbarui, simpan perubahan fisik/aktuator + audit log ke DB secara transaksional
        const initialStatus: CommandStatus = mqttKeys.length > 0 ? 'PENDING' : 'APPLIED';
        try {
          auditLogId = await this.databaseService.withTransaction(async (conn) => {
            await this.saveCommandUpdates(slaveKey, updates, conn);
            const [ins] = await conn.query<ResultSetHeader>(
              `INSERT INTO chamber_command_audit_logs (
                slave_key, command_id, action_type, actuator, requested_value, status, error_reason
              ) VALUES (?, ?, ?, ?, ?, ?, NULL)`,
              [
                slaveKey,
                commandId ?? null,
                auditDesc.actionType,
                auditDesc.actuator,
                auditDesc.requestedValue,
                initialStatus,
              ],
            );
            return Number(ins?.insertId || 0);
          });
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(
            `Gagal menyimpan perintah aktuator [${slaveKey}] (actuator=${auditDesc.actuator}, cmd=${commandId ?? '-'}): ${msg}`,
          );
          throw new InternalServerErrorException(
            `Gagal menyimpan perintah aktuator ke database: ${msg}`,
          );
        }
      }

      // 4. Publikasikan perintah aktuator fisik ke MQTT jika ada
      let physicalPublished = false;
      let commandStatus: CommandStatus | undefined =
        isModeUpdated && mqttKeys.length === 0 && commandId
          ? modePublished
            ? 'PENDING'
            : 'FAILED'
          : undefined;

      if (mqttKeys.length > 0) {
        const topic = `GerminationChamber/${slaveKey}/control`;
        const jsonPayload = JSON.stringify(mqttPayload);
        let publishErrMsg: string | null = null;

        try {
          physicalPublished = await this.mqttService.publish(topic, jsonPayload);
          if (!physicalPublished) {
            publishErrMsg = 'Gagal mempublikasikan perintah ke broker MQTT';
          }
        } catch (err: unknown) {
          const msg = err instanceof Error ? err.message : String(err);
          this.logger.error(`Kesalahan publikasi MQTT fisik pada [${topic}]: ${msg}`);
          physicalPublished = false;
          publishErrMsg = `Kesalahan publikasi MQTT fisik: ${msg}`.slice(0, 255);
        }

        if (commandId) {
          commandStatus = physicalPublished ? 'PENDING' : 'FAILED';
          this.trackedCommands.set(`${slaveKey}:${commandId}`, {
            commandId,
            slaveKey,
            status: commandStatus,
            errorReason: publishErrMsg,
            requestedAt: Date.now(),
          });
        }

        if (!physicalPublished && publishErrMsg) {
          try {
            await this.databaseService.withTransaction(async (conn) => {
              if (commandId) {
                await conn.query(
                  "UPDATE chamber_actuator_commands SET last_command_status = 'FAILED', last_command_error = ? WHERE slave_key = ? AND last_command_id = ?",
                  [publishErrMsg, slaveKey, commandId],
                );
              }
              await this.markAuditRowFailed(
                conn,
                auditLogId,
                slaveKey,
                commandId ?? null,
                publishErrMsg!,
              );
            });
          } catch (dbErr: unknown) {
            const m = dbErr instanceof Error ? dbErr.message : String(dbErr);
            this.logger.error(
              `[${slaveKey}] Gagal memperbarui status FAILED command ke database: ${m}`,
            );
          }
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
        ...(commandId ? { commandId, commandStatus } : {}),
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

  private hasExpiredTrackedCommand(slaveKey: string, nowMs: number): boolean {
    for (const rec of this.trackedCommands.values()) {
      if (
        rec.slaveKey === slaveKey &&
        rec.status === 'PENDING' &&
        nowMs - rec.requestedAt > this.ackTimeoutMs
      ) {
        return true;
      }
    }
    return false;
  }

  private deriveAuditDescriptor(
    dto: UpdateActuatorDto,
    updates: Record<string, unknown>,
    mqttPayload: Record<string, unknown>,
    modeTarget?: { actuator: 'mist_maker' | 'led_heater' | 'fan'; mode: 'auto' | 'manual' },
  ): {
    actionType: CommandAuditActionType;
    actuator: string;
    requestedValue: string;
  } {
    const hasPhysical = Object.keys(mqttPayload).length > 0;
    if (modeTarget !== undefined && !hasPhysical) {
      return {
        actionType: 'MODE_CHANGE',
        actuator: modeTarget.actuator,
        requestedValue: modeTarget.mode.toUpperCase(),
      };
    }

    if (updates['operating_mode'] !== undefined && !hasPhysical) {
      return {
        actionType: 'MODE_CHANGE',
        actuator: 'all',
        requestedValue: String(updates['operating_mode']).toUpperCase(),
      };
    }

    if (typeof mqttPayload['actuator'] === 'string') {
      const actName = String(mqttPayload['actuator']).slice(0, 32);
      const hasInlineMode = typeof dto.mode === 'string' && dto.mode.trim().length > 0;
      const reqVal = hasInlineMode
        ? `mode=${dto.mode!.trim().toUpperCase()},value=${String(mqttPayload['value'])}`
        : String(mqttPayload['value']);
      return {
        actionType: 'MANUAL_COMMAND',
        actuator: actName,
        requestedValue: reqVal.slice(0, 64),
      };
    }

    const legacyAct =
      typeof dto.actuator === 'string' && dto.actuator.trim().length > 0
        ? dto.actuator.trim().toLowerCase().slice(0, 32)
        : 'all';
    const rawVal =
      dto.value !== undefined
        ? String(dto.value)
        : JSON.stringify(hasPhysical ? mqttPayload : updates);
    return {
      actionType: hasPhysical ? 'MANUAL_COMMAND' : 'MODE_CHANGE',
      actuator: legacyAct,
      requestedValue: rawVal.slice(0, 64),
    };
  }

  private async recordPrePublishRejection(
    slaveKey: string,
    commandId: string | null,
    auditDesc: {
      actionType: CommandAuditActionType;
      actuator: string;
      requestedValue: string;
    },
    reason: string,
  ): Promise<void> {
    const safeReason = reason.slice(0, 255);
    if (commandId) {
      this.trackedCommands.set(`${slaveKey}:${commandId}`, {
        commandId,
        slaveKey,
        status: 'REJECTED',
        errorReason: safeReason,
        requestedAt: Date.now(),
      });
    }
    try {
      await this.databaseService.query(
        `INSERT INTO chamber_command_audit_logs (
          slave_key, command_id, action_type, actuator, requested_value, status, error_reason
        ) VALUES (?, ?, ?, ?, ?, 'REJECTED', ?)`,
        [
          slaveKey,
          commandId,
          auditDesc.actionType,
          auditDesc.actuator,
          auditDesc.requestedValue,
          safeReason,
        ],
      );
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(
        `[${slaveKey}] Gagal mencatat audit penolakan pra-publikasi (cmd=${commandId ?? '-'}): ${msg}`,
      );
    }
  }

  private async markAuditRowFailed(
    conn: QueryExecutor,
    auditLogId: number,
    slaveKey: string,
    commandId: string | null,
    errorReason: string,
  ): Promise<void> {
    const safeReason = errorReason.slice(0, 255);
    if (auditLogId > 0) {
      await conn.query(
        `UPDATE chamber_command_audit_logs
         SET status = 'FAILED', error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
         WHERE id = ?`,
        [safeReason, auditLogId],
      );
    } else if (commandId) {
      await conn.query(
        `UPDATE chamber_command_audit_logs
         SET status = 'FAILED', error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
         WHERE slave_key = ? AND command_id = ? AND status = 'PENDING'`,
        [safeReason, slaveKey, commandId],
      );
    } else {
      await conn.query(
        `UPDATE chamber_command_audit_logs
         SET status = 'FAILED', error_reason = ?, updated_at = CURRENT_TIMESTAMP(3)
         WHERE slave_key = ? AND status = 'PENDING'
         ORDER BY id DESC
         LIMIT 1`,
        [safeReason, slaveKey],
      );
    }
  }

  private async createDefaultCommands(
    slaveKey: string,
    executor: QueryExecutor = this.databaseService,
  ): Promise<ActuatorCommandState> {
    await executor.query(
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

    const [rows] = await executor.query<CommandDbRow[]>(
      'SELECT * FROM chamber_actuator_commands WHERE slave_key = ?',
      [slaveKey],
    );
    return this.mapCommandRow(rows[0]);
  }

  private async saveCommandUpdates(
    slaveKey: string,
    updates: Record<string, unknown>,
    executor: QueryExecutor = this.databaseService,
  ): Promise<void> {
    // Pastikan baris sudah ada atau lakukan upsert dalam executor/transaksi yang sama
    const setClauses: string[] = [];
    const setParams: unknown[] = [];

    for (const [col, val] of Object.entries(updates)) {
      setClauses.push(`${col} = ?`);
      setParams.push(val);
    }
    setClauses.push('updated_at = CURRENT_TIMESTAMP(3)');
    setParams.push(slaveKey);

    const [updateResult] = await executor.query<ResultSetHeader>(
      `UPDATE chamber_actuator_commands SET ${setClauses.join(', ')} WHERE slave_key = ?`,
      setParams,
    );

    if (updateResult.affectedRows === 0) {
      await executor.query(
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
      await executor.query(
        `UPDATE chamber_actuator_commands SET ${setClauses.join(', ')} WHERE slave_key = ?`,
        setParams,
      );
    }
  }

  private parseAndValidatePayload(dto: UpdateActuatorDto): {
    updates: Record<string, unknown>;
    mqttPayload: Record<string, unknown>;
    commandId?: string;
    explicitCommandId?: string;
    modeTarget?: { actuator: 'mist_maker' | 'led_heater' | 'fan'; mode: 'auto' | 'manual' };
    isLegacyPayload: boolean;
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
    let modeTarget:
      | { actuator: 'mist_maker' | 'led_heater' | 'fan'; mode: 'auto' | 'manual' }
      | undefined;
    let isLegacyPayload = false;
    const rawCommandId = dto.command_id ?? dto.commandId;
    if (rawCommandId !== undefined && rawCommandId !== null) {
      if (typeof rawCommandId !== 'string') {
        throw new BadRequestException("Field 'command_id' harus berupa string");
      }
      const trimmedCmdId = rawCommandId.trim();
      if (trimmedCmdId.length === 0 || trimmedCmdId.length > 39) {
        throw new BadRequestException(
          "Panjang 'command_id' harus antara 1 hingga 39 karakter",
        );
      }
    }
    const explicitCommandId =
      typeof rawCommandId === 'string' && rawCommandId.trim().length > 0
        ? rawCommandId.trim()
        : undefined;
    let commandId: string | undefined = explicitCommandId;
    const ensureCommandId = (): string => {
      if (!commandId) {
        const suffix = Math.random().toString(16).substring(2, 6).padEnd(4, '0');
        commandId = `cmd-${Date.now()}-${suffix}`;
      }
      return commandId;
    };

    // -------------------------------------------------------------------------
    // Format 1: Target-based via field `actuator`
    // -------------------------------------------------------------------------
    if (dto.actuator !== undefined) {
      if (typeof dto.actuator !== 'string') {
        throw new BadRequestException("Field 'actuator' harus berupa string");
      }

      const act = dto.actuator.trim().toLowerCase();
      const rawMode =
        typeof dto.mode === 'string' ? dto.mode.trim().toLowerCase() : dto.mode;
      if (rawMode !== undefined) {
        if (rawMode !== 'auto' && rawMode !== 'manual') {
          throw new BadRequestException("Mode harus bernilai 'auto' atau 'manual'");
        }
      }

      switch (act) {
        case 'operating_mode':
        case 'operatingmode': {
          const modeValRaw = dto.mode ?? dto.value;
          const modeVal =
            typeof modeValRaw === 'string' ? modeValRaw.trim().toLowerCase() : modeValRaw;
          if (modeVal !== 'auto' && modeVal !== 'manual') {
            throw new BadRequestException(
              "Nilai untuk 'operating_mode' harus 'auto' atau 'manual'",
            );
          }
          updates['operating_mode'] = modeVal;
          updates['mist_maker_mode'] = modeVal;
          updates['led_heater_mode'] = modeVal;
          updates['fan_mode'] = modeVal;
          updates['blower_mode'] = modeVal;
          updates['intake_fan_mode'] = modeVal;
          updates['exhaust_fan_mode'] = modeVal;
          if (modeVal === 'manual') {
            updates['fan_speed'] = 0;
            updates['intake_fan_speed'] = 0;
            updates['exhaust_fan_speed'] = 0;
          }
          break;
        }

        case 'mist_maker':
        case 'mistmaker': {
          if (rawMode !== undefined) {
            updates['mist_maker_mode'] = rawMode;
            updates['mist_maker_command'] = 0;
            if (dto.value === undefined) {
              const cid = ensureCommandId();
              updates['last_command_id'] = cid;
              updates['last_command_status'] = 'PENDING';
              updates['last_command_error'] = null;
              updates['last_command_requested_at'] = new Date();
              modeTarget = { actuator: 'mist_maker', mode: rawMode };
            }
          }
          if (dto.value !== undefined) {
            if (typeof dto.value !== 'boolean') {
              throw new BadRequestException("Nilai 'mist_maker' harus boolean (true/false)");
            }
            const cid = ensureCommandId();
            updates['mist_maker_command'] = dto.value ? 1 : 0;
            updates['last_command_id'] = cid;
            updates['last_command_status'] = 'PENDING';
            updates['last_command_error'] = null;
            updates['last_command_requested_at'] = new Date();
            mqttPayload['command_id'] = cid;
            mqttPayload['actuator'] = 'mist_maker';
            mqttPayload['value'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'mist_maker' membutuhkan 'value' atau 'mode'");
          }
          break;
        }

        case 'led_heater':
        case 'ledheater': {
          if (rawMode !== undefined) {
            updates['led_heater_mode'] = rawMode;
            updates['led_heater_command'] = 0;
            updates['lampu1_command'] = 0;
            if (dto.value === undefined) {
              const cid = ensureCommandId();
              updates['last_command_id'] = cid;
              updates['last_command_status'] = 'PENDING';
              updates['last_command_error'] = null;
              updates['last_command_requested_at'] = new Date();
              modeTarget = { actuator: 'led_heater', mode: rawMode };
            }
          }
          if (dto.value !== undefined) {
            if (typeof dto.value !== 'boolean') {
              throw new BadRequestException("Nilai 'led_heater' harus boolean (true/false)");
            }
            const cid = ensureCommandId();
            updates['led_heater_command'] = dto.value ? 1 : 0;
            updates['lampu1_command'] = dto.value ? 1 : 0;
            updates['last_command_id'] = cid;
            updates['last_command_status'] = 'PENDING';
            updates['last_command_error'] = null;
            updates['last_command_requested_at'] = new Date();
            mqttPayload['command_id'] = cid;
            mqttPayload['actuator'] = 'led_heater';
            mqttPayload['value'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Nilai 'led_heater' harus boolean (true/false)");
          }
          break;
        }

        case 'fan':
        case 'fan_speed':
        case 'fan_group': {
          if (rawMode !== undefined) {
            updates['fan_mode'] = rawMode;
            updates['intake_fan_mode'] = rawMode;
            updates['exhaust_fan_mode'] = rawMode;
            // Kebijakan eksplisit: Fan AUTO -> MANUAL langsung diinisialisasi ke 0%
            if (rawMode === 'manual' && dto.value === undefined) {
              updates['fan_speed'] = 0;
              updates['intake_fan_speed'] = 0;
              updates['exhaust_fan_speed'] = 0;
            }
            if (dto.value === undefined) {
              const cid = ensureCommandId();
              updates['last_command_id'] = cid;
              updates['last_command_status'] = 'PENDING';
              updates['last_command_error'] = null;
              updates['last_command_requested_at'] = new Date();
              modeTarget = { actuator: 'fan', mode: rawMode };
            }
          }
          if (dto.value !== undefined) {
            this.validateFanSpeed(dto.value, 'fan');
            const cid = ensureCommandId();
            updates['fan_speed'] = dto.value;
            updates['intake_fan_speed'] = dto.value;
            updates['exhaust_fan_speed'] = dto.value;
            updates['last_command_id'] = cid;
            updates['last_command_status'] = 'PENDING';
            updates['last_command_error'] = null;
            updates['last_command_requested_at'] = new Date();
            mqttPayload['command_id'] = cid;
            mqttPayload['actuator'] = 'fan';
            mqttPayload['value'] = dto.value;
          }
          if (rawMode === undefined && dto.value === undefined) {
            throw new BadRequestException("Perintah 'fan' membutuhkan 'value' (0-100) atau 'mode'");
          }
          break;
        }

        case 'blower': {
          isLegacyPayload = true;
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
          isLegacyPayload = true;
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
          isLegacyPayload = true;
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
          isLegacyPayload = true;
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
          isLegacyPayload = true;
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
      const cid = ensureCommandId();
      updates['mist_maker_mode'] = mmMode;
      updates['last_command_id'] = cid;
      updates['last_command_status'] = 'PENDING';
      updates['last_command_error'] = null;
      updates['last_command_requested_at'] = new Date();
      modeTarget = { actuator: 'mist_maker', mode: mmMode };
    }

    const lhMode = dto.ledHeaterMode ?? dto.led_heater_mode;
    if (lhMode !== undefined) {
      if (lhMode !== 'auto' && lhMode !== 'manual') {
        throw new BadRequestException("ledHeaterMode harus 'auto' atau 'manual'");
      }
      const cid = ensureCommandId();
      updates['led_heater_mode'] = lhMode;
      updates['last_command_id'] = cid;
      updates['last_command_status'] = 'PENDING';
      updates['last_command_error'] = null;
      updates['last_command_requested_at'] = new Date();
      modeTarget = { actuator: 'led_heater', mode: lhMode };
    }

    const fnMode = dto.fanMode ?? dto.fan_mode;
    if (fnMode !== undefined) {
      if (fnMode !== 'auto' && fnMode !== 'manual') {
        throw new BadRequestException("fanMode harus 'auto' atau 'manual'");
      }
      const cid = ensureCommandId();
      updates['fan_mode'] = fnMode;
      updates['intake_fan_mode'] = fnMode;
      updates['exhaust_fan_mode'] = fnMode;
      if (fnMode === 'manual') {
        updates['fan_speed'] = 0;
        updates['intake_fan_speed'] = 0;
        updates['exhaust_fan_speed'] = 0;
      }
      updates['last_command_id'] = cid;
      updates['last_command_status'] = 'PENDING';
      updates['last_command_error'] = null;
      updates['last_command_requested_at'] = new Date();
      modeTarget = { actuator: 'fan', mode: fnMode };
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

    if (
      dto.blowerMode !== undefined ||
      dto.blower_mode !== undefined ||
      blwCmd !== undefined ||
      ifMode !== undefined ||
      ifSpeed !== undefined ||
      efMode !== undefined ||
      efSpeed !== undefined ||
      lampAll !== undefined ||
      dto.lampu2 !== undefined ||
      dto.lampu2Command !== undefined ||
      dto.lampu2_command !== undefined
    ) {
      isLegacyPayload = true;
    }

    if (Object.keys(updates).length === 0) {
      throw new BadRequestException('Tidak ada data perintah yang valid untuk diperbarui');
    }

    return {
      updates,
      mqttPayload,
      commandId,
      explicitCommandId,
      modeTarget,
      isLegacyPayload,
    };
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
      ledHeaterMode: row.led_heater_mode ?? row.operating_mode,
      fanMode: row.fan_mode ?? row.intake_fan_mode ?? row.operating_mode,
      mistMakerCommand: Boolean(row.mist_maker_command),
      ledHeaterCommand: Boolean(row.led_heater_command ?? row.lampu1_command),
      fanSpeed: Number(row.fan_speed ?? row.intake_fan_speed ?? 0),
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
      lastCommandId: row.last_command_id ?? null,
      lastCommandStatus: row.last_command_status ?? null,
      lastCommandError: row.last_command_error ?? null,
      updatedAt:
        row.updated_at instanceof Date
          ? row.updated_at.toISOString()
          : String(row.updated_at),
    };
  }

  private normalizeReportedActuatorMode(
    raw: string | null | undefined,
  ): 'AUTO' | 'MANUAL' | null {
    if (raw === null || raw === undefined) return null;
    const upper = String(raw).trim().toUpperCase();
    if (upper === 'AUTO' || upper === 'MANUAL') {
      return upper;
    }
    return null;
  }

  private mapFeedbackRow(
    row: FeedbackDbRow,
    runtime?: ChamberRuntimeTelemetryState | null,
  ): ActuatorFeedbackState {
    const hasExtendedDbCols =
      'physical_outputs_enabled' in row ||
      'requested_led_heater' in row ||
      'requested_mist_maker' in row ||
      'requested_fan_speed' in row ||
      'mist_cooldown_remaining_sec' in row ||
      'mist_on_elapsed_sec' in row ||
      'mist_maker_mode' in row ||
      'led_heater_mode' in row ||
      'fan_mode' in row;

    const rowReportedMs =
      row.last_reported instanceof Date
        ? row.last_reported.getTime()
        : new Date(String(row.last_reported)).getTime();
    const runtimeUpdatedMs = runtime ? new Date(runtime.updatedAt).getTime() : NaN;
    const preferRuntime =
      Boolean(runtime) &&
      (!hasExtendedDbCols ||
        !Number.isFinite(rowReportedMs) ||
        (Number.isFinite(runtimeUpdatedMs) && runtimeUpdatedMs >= rowReportedMs));

    let extendedFields: Partial<ActuatorFeedbackState> = {};
    if (preferRuntime && runtime) {
      extendedFields = {
        physicalOutputsEnabled: runtime.physicalOutputsEnabled,
        requestedActuators: runtime.actuatorRequested,
        mistCooldownRemainingSec: runtime.mistCooldownRemainingSec,
        mistOnElapsedSec: runtime.mistOnElapsedSec,
        actuatorModes: runtime.actuatorModes,
      };
    } else if (hasExtendedDbCols) {
      const hasRequested =
        (row.requested_led_heater !== undefined && row.requested_led_heater !== null) ||
        (row.requested_mist_maker !== undefined && row.requested_mist_maker !== null) ||
        (row.requested_fan_speed !== undefined && row.requested_fan_speed !== null);

      const mistMode = this.normalizeReportedActuatorMode(row.mist_maker_mode);
      const ledMode = this.normalizeReportedActuatorMode(row.led_heater_mode);
      const fanMode = this.normalizeReportedActuatorMode(row.fan_mode);
      const hasModes = mistMode !== null || ledMode !== null || fanMode !== null;

      extendedFields = {
        physicalOutputsEnabled:
          row.physical_outputs_enabled !== undefined && row.physical_outputs_enabled !== null
            ? Boolean(row.physical_outputs_enabled)
            : null,
        requestedActuators: hasRequested
          ? {
            ledHeater:
              row.requested_led_heater !== undefined && row.requested_led_heater !== null
                ? Boolean(row.requested_led_heater)
                : null,
            mistMaker:
              row.requested_mist_maker !== undefined && row.requested_mist_maker !== null
                ? Boolean(row.requested_mist_maker)
                : null,
            fanSpeed:
              row.requested_fan_speed !== undefined && row.requested_fan_speed !== null
                ? Number(row.requested_fan_speed)
                : null,
          }
          : null,
        mistCooldownRemainingSec:
          row.mist_cooldown_remaining_sec !== undefined &&
            row.mist_cooldown_remaining_sec !== null
            ? Number(row.mist_cooldown_remaining_sec)
            : null,
        mistOnElapsedSec:
          row.mist_on_elapsed_sec !== undefined && row.mist_on_elapsed_sec !== null
            ? Number(row.mist_on_elapsed_sec)
            : null,
        actuatorModes: hasModes
          ? {
            mistMaker: mistMode,
            ledHeater: ledMode,
            fan: fanMode,
          }
          : null,
      };
    }

    return {
      mistMakerState: Boolean(row.mist_maker_state),
      ledHeaterState: Boolean(row.led_heater_state ?? row.lampu1_state),
      fanSpeed: Number(row.fan_speed ?? row.intake_fan_speed ?? 0),
      blowerState: Boolean(row.blower_state),
      intakeFanSpeed: Number(row.intake_fan_speed),
      exhaustFanSpeed: Number(row.exhaust_fan_speed),
      lampu1State: Boolean(row.lampu1_state),
      lampu2State: Boolean(row.lampu2_state),
      lampu3State: Boolean(row.lampu3_state),
      lampu4State: Boolean(row.lampu4_state),
      lampu5State: Boolean(row.lampu5_state),
      controllerMode: row.controller_mode ?? null,
      controllerState: row.controller_state ?? null,
      safetyOverride: Boolean(row.safety_override ?? 0),
      ...extendedFields,
      lastReported:
        row.last_reported instanceof Date
          ? row.last_reported.toISOString()
          : String(row.last_reported),
    };
  }
}
