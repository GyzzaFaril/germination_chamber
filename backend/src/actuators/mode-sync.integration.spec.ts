import { describe, it, expect, beforeEach, vi } from 'vitest';
import { ActuatorsService } from './actuators.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import { DatabaseService } from '../database/database.service.js';
import type { ModeAckDto, ModeMqttPayload, UpdateActuatorDto } from './dto/actuator.dto.js';

/**
 * Mock simulator firmware ESP32 yang merefleksikan logika esp32script.ino dan chamber_config.h
 */
class MockEsp32Device {
  public slaveKey: string;
  public status: 'DEFAULT_UNCONFIRMED' | 'CONFIRMED' = 'DEFAULT_UNCONFIRMED';
  public operatingMode: 'auto' | 'manual' = 'manual';
  public modeVersion = 0;
  public nvsStorage: any = null;
  public simulateNvsFailure = false;
  public nvsWriteCount = 0;

  constructor(slaveKey: string) {
    this.slaveKey = slaveKey;
  }

  /**
   * Menangani pesan mode yang diterima dari topik MQTT (simulasi mqttCallback ESP32)
   */
  handleIncomingMode(payload: ModeMqttPayload): ModeAckDto {
    // 1. Validasi slaveKey
    if (payload.slaveKey !== this.slaveKey) {
      return {
        slaveKey: this.slaveKey,
        type: 'MODE_ACK',
        mode: payload.mode,
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `slaveKey mismatch: expected ${this.slaveKey}, got ${payload.slaveKey}`,
      };
    }

    // 2. Validasi mode sah ('auto' atau 'manual')
    if (payload.mode !== 'auto' && payload.mode !== 'manual') {
      return {
        slaveKey: this.slaveKey,
        type: 'MODE_ACK',
        mode: payload.mode,
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `Mode '${payload.mode}' tidak dikenal. Hanya 'auto' atau 'manual' yang didukung`,
      };
    }

    // 3. Proteksi versi monotonik (menolak jika versi lebih rendah dari yang sudah CONFIRMED)
    if (this.status === 'CONFIRMED' && payload.version < this.modeVersion) {
      return {
        slaveKey: this.slaveKey,
        type: 'MODE_ACK',
        mode: payload.mode,
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `Versi lama ditolak (incoming v${payload.version} < active v${this.modeVersion})`,
      };
    }

    // 4. Hardening: Cek jika versi sama persis
    if (this.status === 'CONFIRMED' && payload.version === this.modeVersion) {
      if (payload.mode !== this.operatingMode) {
        return {
          slaveKey: this.slaveKey,
          type: 'MODE_ACK',
          mode: payload.mode,
          version: payload.version,
          accepted: false,
          persistedNvs: false,
          errorReason: `Konflik versi: v${payload.version} sudah aktif dengan mode '${this.operatingMode}'`,
        };
      } else {
        // Idempoten: mode identik, skip penulisan NVS
        return {
          slaveKey: this.slaveKey,
          type: 'MODE_ACK',
          mode: payload.mode,
          version: payload.version,
          accepted: true,
          persistedNvs: true,
          errorReason: '',
        };
      }
    }

    // 5. Simulasi kegagalan penulisan flash NVS
    if (this.simulateNvsFailure) {
      return {
        slaveKey: this.slaveKey,
        type: 'MODE_ACK',
        mode: payload.mode,
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: 'Gagal menulis atau memverifikasi ke flash NVS',
      };
    }

    // 6. Simpan ke NVS dan update konfigurasi aktif RAM
    this.nvsWriteCount++;
    this.nvsStorage = {
      operatingMode: payload.mode,
      modeVersion: payload.version,
      status: 'CONFIRMED',
    };
    this.operatingMode = payload.mode;
    this.modeVersion = payload.version;
    this.status = 'CONFIRMED';

    return {
      slaveKey: this.slaveKey,
      type: 'MODE_ACK',
      mode: payload.mode,
      version: payload.version,
      accepted: true,
      persistedNvs: true,
      errorReason: '',
    };
  }

  /**
   * Simulasi reboot perangkat dan memulihkan konfigurasi dari flash NVS
   */
  reboot(): void {
    if (this.nvsStorage) {
      this.operatingMode = this.nvsStorage.operatingMode;
      this.modeVersion = this.nvsStorage.modeVersion;
      this.status = this.nvsStorage.status;
    } else {
      this.operatingMode = 'manual';
      this.modeVersion = 0;
      this.status = 'DEFAULT_UNCONFIRMED';
    }
  }
}

describe('Tahap 4 — Sinkronisasi Mode AUTO/MANUAL Integration Tests', () => {
  let actuatorsService: ActuatorsService;
  let mockDatabaseService: any;
  let mockMqttService: any;
  let esp32Device: MockEsp32Device;

  // In-memory mock database state
  let dbCommands: Record<string, any>;
  let dbChambers: Record<string, any>;
  let dbAuditLogs: any[];
  let nextAuditId = 1;
  let registeredAckHandlers: Map<string, (slaveKey: string, payload: any) => Promise<void> | void>;

  beforeEach(() => {
    esp32Device = new MockEsp32Device('slave1');
    registeredAckHandlers = new Map();
    dbAuditLogs = [];
    nextAuditId = 1;

    dbChambers = {
      slave1: { slave_key: 'slave1', display_name: 'Chamber 1', is_active: 1 },
      slave2: { slave_key: 'slave2', display_name: 'Chamber 2', is_active: 1 },
    };

    dbCommands = {
      slave1: {
        slave_key: 'slave1',
        operating_mode: 'manual',
        mode_version: 0,
        mode_ack_version: 0,
        mode_sync_status: 'DEFAULT_UNCONFIRMED',
        mode_sync_error: null,
        mode_sync_requested_at: null,
        mist_maker_mode: 'manual',
        mist_maker_command: 0,
        blower_mode: 'manual',
        blower_command: 0,
        intake_fan_mode: 'manual',
        intake_fan_speed: 60,
        exhaust_fan_mode: 'manual',
        exhaust_fan_speed: 50,
        lampu1_command: 0,
        lampu2_command: 0,
        lampu3_command: 0,
        lampu4_command: 0,
        lampu5_command: 0,
        updated_at: new Date(),
      },
    };

    mockDatabaseService = {
      query: vi.fn(async (sql: string, params: any[] = []) => {
        const s = sql.trim();

        // 1. SELECT chambers
        if (s.startsWith('SELECT slave_key, display_name, is_active FROM chambers')) {
          const key = params[0];
          return [dbChambers[key] ? [dbChambers[key]] : []];
        }

        // 2. SELECT * FROM chamber_actuator_commands
        if (s.startsWith('SELECT * FROM chamber_actuator_commands')) {
          const key = params[0];
          return [dbCommands[key] ? [dbCommands[key]] : []];
        }

        // 3. SELECT mode_version FROM chamber_actuator_commands
        if (s.includes('mode_version') && s.startsWith('SELECT')) {
          const key = params[0];
          return [dbCommands[key] ? [dbCommands[key]] : []];
        }

        // 4. SELECT * FROM chamber_actuator_feedback
        if (s.startsWith('SELECT * FROM chamber_actuator_feedback')) {
          return [[]];
        }

        // 5. UPDATE chamber_actuator_commands SET mode_sync_status = ?, mode_ack_version = ?
        if (s.startsWith('UPDATE chamber_actuator_commands SET mode_sync_status = ?, mode_ack_version = ?')) {
          const [status, ackVer, error, key] = params;
          if (dbCommands[key]) {
            dbCommands[key].mode_sync_status = status;
            dbCommands[key].mode_ack_version = ackVer;
            dbCommands[key].mode_sync_error = error;
          }
          return [{ affectedRows: 1 }];
        }

        // 6. UPDATE chamber_actuator_commands SET mode_sync_status = 'TIMEOUT' / 'FAILED'
        if (s.includes("SET mode_sync_status = 'TIMEOUT'") || s.includes("SET mode_sync_status = 'FAILED'")) {
          const status = s.includes("'TIMEOUT'") ? 'TIMEOUT' : 'FAILED';
          const error = params[0];
          const key = params[1];
          if (dbCommands[key]) {
            if (status === 'FAILED' || dbCommands[key].mode_sync_status === 'PENDING') {
              dbCommands[key].mode_sync_status = status;
              dbCommands[key].mode_sync_error = error;
            }
          }
          return [{ affectedRows: 1 }];
        }

        // 6b. SELECT / INSERT / UPDATE chamber_command_audit_logs
        if (s.includes('FROM chamber_command_audit_logs')) {
          const [key, cid] = params;
          if (cid !== undefined && typeof cid === 'string') {
            const matches = dbAuditLogs.filter((r) => r.slave_key === key && r.command_id === cid);
            return [matches.slice(-1)];
          }
          const matches = dbAuditLogs.filter((r) => r.slave_key === key).reverse();
          return [matches];
        }

        if (s.startsWith('INSERT INTO chamber_command_audit_logs')) {
          const [slave_key, command_id, action_type, actuator, requested_value, statusOrErr, maybeErr] = params;
          const status = s.includes("'PENDING'")
            ? 'PENDING'
            : s.includes("'REJECTED'")
              ? 'REJECTED'
              : statusOrErr;
          const error_reason = s.includes("'REJECTED'") ? statusOrErr : (maybeErr ?? null);
          const id = nextAuditId++;
          dbAuditLogs.push({
            id,
            slave_key,
            command_id,
            action_type,
            actuator,
            requested_value,
            status,
            error_reason,
            created_at: new Date(),
            updated_at: new Date(),
          });
          return [{ insertId: id, affectedRows: 1 }];
        }

        if (s.startsWith('UPDATE chamber_command_audit_logs')) {
          if (s.includes("SET status = 'FAILED'")) {
            const [errReason, idOrKey] = params;
            const target =
              typeof idOrKey === 'number'
                ? dbAuditLogs.find((r) => r.id === idOrKey)
                : [...dbAuditLogs].reverse().find((r) => r.slave_key === idOrKey && r.status === 'PENDING');
            if (target) {
              target.status = 'FAILED';
              target.error_reason = errReason;
              target.updated_at = new Date();
            }
            return [{ affectedRows: target ? 1 : 0 }];
          }
          if (s.includes("SET status = 'TIMEOUT'")) {
            const [errReason, key, cutoff] = params;
            for (const row of dbAuditLogs) {
              if (row.slave_key === key && row.status === 'PENDING' && row.created_at <= cutoff) {
                row.status = 'TIMEOUT';
                row.error_reason = errReason;
                row.updated_at = new Date();
              }
            }
            return [{ affectedRows: 1 }];
          }
          const [nextSt, errReason, key, maybeCmdId] = params;
          const target = maybeCmdId
            ? dbAuditLogs.find((r) => r.slave_key === key && r.command_id === maybeCmdId && r.status === 'PENDING')
            : [...dbAuditLogs].reverse().find((r) => r.slave_key === key && r.action_type === 'MODE_CHANGE' && r.status === 'PENDING');
          if (target) {
            target.status = nextSt;
            target.error_reason = errReason;
            target.updated_at = new Date();
          }
          return [{ affectedRows: target ? 1 : 0 }];
        }

        // 7. Generic UPDATE chamber_actuator_commands
        if (s.startsWith('UPDATE chamber_actuator_commands SET')) {
          const key = params[params.length - 1];
          if (dbCommands[key]) {
            // Parse set clauses
            const assignments = s.replace('UPDATE chamber_actuator_commands SET ', '')
                                 .split(' WHERE ')[0]
                                 .split(', ');
            let paramIdx = 0;
            for (const assign of assignments) {
              const col = assign.split(' = ')[0].trim();
              if (col === 'updated_at') {
                dbCommands[key].updated_at = new Date();
              } else {
                dbCommands[key][col] = params[paramIdx++];
              }
            }
          }
          return [{ affectedRows: 1 }];
        }

        // 8. INSERT INTO chamber_actuator_commands
        if (s.startsWith('INSERT INTO chamber_actuator_commands')) {
          const key = params[0];
          dbCommands[key] = {
            slave_key: key,
            operating_mode: 'auto',
            mode_version: 0,
            mode_ack_version: 0,
            mode_sync_status: 'DEFAULT_UNCONFIRMED',
            mode_sync_error: null,
            mode_sync_requested_at: null,
            mist_maker_mode: 'auto',
            mist_maker_command: 0,
            blower_mode: 'auto',
            blower_command: 0,
            intake_fan_mode: 'auto',
            intake_fan_speed: 60,
            exhaust_fan_mode: 'auto',
            exhaust_fan_speed: 50,
            lampu1_command: 0,
            lampu2_command: 0,
            lampu3_command: 0,
            lampu4_command: 0,
            lampu5_command: 0,
            updated_at: new Date(),
          };
          return [{ insertId: 1, affectedRows: 1 }];
        }

        return [{ affectedRows: 1 }];
      }),
      withTransaction: vi.fn(async (fn: any) => fn(mockDatabaseService)),
    };

    mockMqttService = {
      registerAckHandler: vi.fn((type: string, handler: any) => {
        registeredAckHandlers.set(type, handler);
      }),
      publish: vi.fn(async (topic: string, payloadStr: string, _qos = 1, _timeout = 5000, _retain = false) => {
        if (topic.endsWith('/mode')) {
          const payload: ModeMqttPayload = JSON.parse(payloadStr);
          const ack = esp32Device.handleIncomingMode(payload);
          const handler = registeredAckHandlers.get('MODE_ACK');
          if (handler) {
            Promise.resolve().then(() => handler(payload.slaveKey, ack));
          }
          return true;
        }
        return true;
      }),
    };

    actuatorsService = new ActuatorsService(mockDatabaseService as any, mockMqttService as any);
    actuatorsService.onModuleInit();
  });

  // 1. Perubahan MANUAL ke AUTO
  it('Skenario 1: Perubahan MANUAL ke AUTO berhasil disinkronkan ke ESP32 (IN_SYNC)', async () => {
    expect(esp32Device.operatingMode).toBe('manual');

    const res = await actuatorsService.updateActuators('slave1', {
      operatingMode: 'auto',
    });

    expect(res.success).toBe(true);
    expect(res.published).toBe(true);
    expect(res.commands.operatingMode).toBe('auto');

    // Tunggu pemrosesan ACK asynchronous
    await new Promise((r) => setTimeout(r, 20));

    const latest = await actuatorsService.getActuators('slave1');
    expect(latest.commands.modeSyncStatus).toBe('IN_SYNC');
    expect(latest.commands.operatingMode).toBe('auto');
    expect(esp32Device.operatingMode).toBe('auto');
    expect(esp32Device.modeVersion).toBe(latest.commands.modeVersion);
  });

  // 2. Perubahan AUTO ke MANUAL
  it('Skenario 2: Perubahan AUTO ke MANUAL berhasil disinkronkan ke ESP32 (IN_SYNC)', async () => {
    // Siapkan kondisi awal: aktif AUTO
    esp32Device.status = 'CONFIRMED';
    esp32Device.operatingMode = 'auto';
    esp32Device.modeVersion = 100;
    dbCommands['slave1'].operating_mode = 'auto';
    dbCommands['slave1'].mode_version = 100;
    dbCommands['slave1'].mode_ack_version = 100;
    dbCommands['slave1'].mode_sync_status = 'IN_SYNC';

    const res = await actuatorsService.updateActuators('slave1', {
      actuator: 'operating_mode',
      mode: 'manual',
    });

    expect(res.success).toBe(true);
    expect(res.published).toBe(true);
    expect(res.commands.operatingMode).toBe('manual');
    expect(res.commands.modeVersion).toBeGreaterThan(100);

    await new Promise((r) => setTimeout(r, 20));

    const latest = await actuatorsService.getActuators('slave1');
    expect(latest.commands.modeSyncStatus).toBe('IN_SYNC');
    expect(latest.commands.operatingMode).toBe('manual');
    expect(esp32Device.operatingMode).toBe('manual');
  });

  // 3. Payload mode tidak valid
  it('Skenario 3: Payload mode tidak valid ditolak pada layer API', async () => {
    await expect(
      actuatorsService.updateActuators('slave1', {
        actuator: 'operating_mode',
        mode: 'invalid_mode',
      }),
    ).rejects.toThrow("Mode harus bernilai 'auto' atau 'manual'");

    await expect(
      actuatorsService.updateActuators('slave1', {
        operatingMode: 'semi-auto',
      }),
    ).rejects.toThrow("operatingMode harus 'auto' atau 'manual'");
  });

  // 4. Versi lama (stale version)
  it('Skenario 4: Pesan dengan versi lebih lama ditolak oleh ESP32', async () => {
    esp32Device.status = 'CONFIRMED';
    esp32Device.operatingMode = 'auto';
    esp32Device.modeVersion = 200;

    const staleAck = esp32Device.handleIncomingMode({
      slaveKey: 'slave1',
      mode: 'manual',
      version: 199,
      timestamp: 1792900000,
    });

    expect(staleAck.accepted).toBe(false);
    expect(staleAck.persistedNvs).toBe(false);
    expect(staleAck.errorReason).toContain('Versi lama ditolak');
    expect(esp32Device.operatingMode).toBe('auto'); // RAM terlindungi
  });

  // 5. Versi sama dengan payload identik (Idempoten)
  it('Skenario 5: Versi sama dengan payload identik ditangani secara idempoten tanpa duplikasi NVS', async () => {
    esp32Device.status = 'CONFIRMED';
    esp32Device.operatingMode = 'auto';
    esp32Device.modeVersion = 150;
    esp32Device.nvsWriteCount = 1;

    const idempAck = esp32Device.handleIncomingMode({
      slaveKey: 'slave1',
      mode: 'auto',
      version: 150,
      timestamp: 1792900000,
    });

    expect(idempAck.accepted).toBe(true);
    expect(idempAck.persistedNvs).toBe(true);
    expect(esp32Device.nvsWriteCount).toBe(1); // Tidak menulis NVS ulang
  });

  // 6. Versi sama dengan mode berbeda (Konflik)
  it('Skenario 6: Versi sama dengan mode berbeda ditolak (konflik versi)', async () => {
    esp32Device.status = 'CONFIRMED';
    esp32Device.operatingMode = 'auto';
    esp32Device.modeVersion = 150;

    const conflictAck = esp32Device.handleIncomingMode({
      slaveKey: 'slave1',
      mode: 'manual', // Berbeda dari yang aktif
      version: 150,
      timestamp: 1792900000,
    });

    expect(conflictAck.accepted).toBe(false);
    expect(conflictAck.persistedNvs).toBe(false);
    expect(conflictAck.errorReason).toContain('Konflik versi');
    expect(esp32Device.operatingMode).toBe('auto');
  });

  // 7. ACK salah chamber
  it('Skenario 7: ACK dengan slaveKey salah diabaikan oleh backend', async () => {
    dbCommands['slave1'].mode_sync_status = 'PENDING';
    dbCommands['slave1'].mode_version = 250;

    const handler = registeredAckHandlers.get('MODE_ACK')!;
    await handler('slave1', {
      slaveKey: 'slave2', // Salah chamber
      type: 'MODE_ACK',
      mode: 'auto',
      version: 250,
      accepted: true,
      persistedNvs: true,
    });

    // DB slave1 tetap PENDING (tidak ditandai IN_SYNC dari ACK chamber lain)
    expect(dbCommands['slave1'].mode_sync_status).toBe('PENDING');
  });

  // 8. ACK lama setelah permintaan baru (stale ACK)
  it('Skenario 8: ACK lama diabaikan dan tidak menimpa status versi yang lebih baru', async () => {
    dbCommands['slave1'].mode_sync_status = 'PENDING';
    dbCommands['slave1'].mode_version = 300;

    const handler = registeredAckHandlers.get('MODE_ACK')!;
    await handler('slave1', {
      slaveKey: 'slave1',
      type: 'MODE_ACK',
      mode: 'manual',
      version: 290, // ACK lama untuk permintaan sebelumnya
      accepted: true,
      persistedNvs: true,
    });

    expect(dbCommands['slave1'].mode_sync_status).toBe('PENDING');
    expect(dbCommands['slave1'].mode_version).toBe(300);
  });

  // 9. Broker gagal publish
  it('Skenario 9: Broker gagal publish menandai mode_sync_status sebagai FAILED', async () => {
    mockMqttService.publish = vi.fn().mockResolvedValue(false);

    const res = await actuatorsService.updateActuators('slave1', {
      operatingMode: 'auto',
    });

    expect(res.published).toBe(false);
    expect(dbCommands['slave1'].mode_sync_status).toBe('FAILED');
    expect(dbCommands['slave1'].mode_sync_error).toContain('Gagal mempublikasikan');
  });

  // 10. ESP32 tidak mengirim ACK hingga timeout
  it('Skenario 10: ESP32 tidak merespons ACK hingga melewati timeout terdeteksi sebagai TIMEOUT', async () => {
    actuatorsService.setAckTimeoutMs(50); // Set timeout 50ms untuk test

    // Jangan trigger ACK saat publish
    mockMqttService.publish = vi.fn().mockResolvedValue(true);

    await actuatorsService.updateActuators('slave1', {
      operatingMode: 'auto',
    });

    expect(dbCommands['slave1'].mode_sync_status).toBe('PENDING');

    // Tunggutimeout: sesuaikan created_at audit log juga untuk simulasi 50ms
    await new Promise((r) => setTimeout(r, 60));

    const latest = await actuatorsService.getActuators('slave1');
    expect(latest.commands.modeSyncStatus).toBe('TIMEOUT');
    expect(latest.commands.modeSyncError).toContain('tidak merespons ACK dalam batas waktu');
    expect(dbAuditLogs[0]?.status).toBe('TIMEOUT');
  });

  // 11. Backend restart
  it('Skenario 11: Pemulihan status mode yang konsisten setelah backend restart', async () => {
    // Siapkan record di DB yang telah IN_SYNC
    dbCommands['slave1'].operating_mode = 'auto';
    dbCommands['slave1'].mode_version = 500;
    dbCommands['slave1'].mode_ack_version = 500;
    dbCommands['slave1'].mode_sync_status = 'IN_SYNC';

    // Buat instance service baru (mensimulasikan restart backend)
    const newService = new ActuatorsService(mockDatabaseService as any, mockMqttService as any);
    newService.onModuleInit();

    const data = await newService.getActuators('slave1');
    expect(data.commands.operatingMode).toBe('auto');
    expect(data.commands.modeVersion).toBe(500);
    expect(data.commands.modeAckVersion).toBe(500);
    expect(data.commands.modeSyncStatus).toBe('IN_SYNC');

    // Permintaan PATCH berikutnya harus memiliki versi monotonik > 500
    const patchRes = await newService.updateActuators('slave1', {
      operatingMode: 'manual',
    });
    expect(patchRes.commands.modeVersion).toBeGreaterThan(500);
  });

  // 12. ESP32 reboot dan memulihkan mode tersimpan
  it('Skenario 12: ESP32 reboot dan memulihkan mode tersimpan dari NVS', () => {
    // Terapkan mode AUTO dan simpan ke NVS
    esp32Device.handleIncomingMode({
      slaveKey: 'slave1',
      mode: 'auto',
      version: 400,
      timestamp: 1792900000,
    });
    expect(esp32Device.operatingMode).toBe('auto');
    expect(esp32Device.status).toBe('CONFIRMED');

    // Simulasikan power loss / reboot
    esp32Device.reboot();

    expect(esp32Device.operatingMode).toBe('auto');
    expect(esp32Device.modeVersion).toBe(400);
    expect(esp32Device.status).toBe('CONFIRMED');
  });

  // 13. Kegagalan penyimpanan persisten
  it('Skenario 13: Kegagalan penyimpanan persisten dilaporkan dalam ACK dan status diubah ke REJECTED', async () => {
    esp32Device.simulateNvsFailure = true;

    await actuatorsService.updateActuators('slave1', {
      operatingMode: 'auto',
    });

    await new Promise((r) => setTimeout(r, 20));

    const latest = await actuatorsService.getActuators('slave1');
    expect(latest.commands.modeSyncStatus).toBe('REJECTED');
    expect(latest.commands.modeSyncError).toContain('Gagal menulis atau memverifikasi ke flash NVS');
  });

  // 14. Reconnect MQTT dan penerimaan mode terbaru
  it('Skenario 14: Publikasi mode menggunakan retain=true dan QoS=1 untuk pemulihan saat reconnect', async () => {
    let capturedTopic = '';
    let capturedQos = 0;
    let capturedRetain = false;

    mockMqttService.publish = vi.fn(async (topic: string, _payload: string, qos: number, _timeout: number, retain: boolean) => {
      capturedTopic = topic;
      capturedQos = qos;
      capturedRetain = retain;
      return true;
    });

    await actuatorsService.updateActuators('slave1', {
      operatingMode: 'auto',
    });

    expect(capturedTopic).toBe('GerminationChamber/slave1/mode');
    expect(capturedQos).toBe(1);
    expect(capturedRetain).toBe(true);
  });
});
