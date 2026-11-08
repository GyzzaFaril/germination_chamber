import { describe, it, expect, beforeEach, vi } from 'vitest';
import { SetpointsService } from './setpoints.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import { DatabaseService } from '../database/database.service.js';
import type { SetpointAckDto, SetpointMqttPayload, UpdateSetpointDto } from './dto/setpoint.dto.js';

/**
 * Mock simulator firmware ESP32 yang merefleksikan logika esp32script.ino dan chamber_config.h
 */
class MockEsp32Device {
  public slaveKey: string;
  public status: 'DEFAULT_UNCONFIRMED' | 'CONFIRMED' = 'DEFAULT_UNCONFIRMED';
  public configVersion = 0;
  public nvsStorage: any = null;
  public simulateNvsFailure = false;
  public nvsWriteCount = 0;

  // Setpoint internal
  public currentSetpoints = {
    tempSetpoint: 28.0,
    tempLower: 26.0,
    tempUpper: 30.0,
    humiditySetpoint: 85.0,
    humidityLower: 80.0,
    humidityUpper: 90.0,
    lightSetpoint: 7000,
    lightLower: 6000,
    lightUpper: 8000,
    intakeFanSpeed: 60,
    exhaustFanSpeed: 50,
    blowerDelay: 60,
    mistOff: 50,
  };

  constructor(slaveKey: string) {
    this.slaveKey = slaveKey;
  }

  /**
   * Menangani pesan setpoint yang diterima dari topik MQTT (simulasi mqttCallback ESP32)
   */
  handleIncomingSetpoint(payload: SetpointMqttPayload): SetpointAckDto {
    // 1. Validasi slaveKey
    if (payload.slaveKey !== this.slaveKey) {
      return {
        slaveKey: this.slaveKey,
        type: 'SETPOINT_ACK',
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `slaveKey mismatch: expected ${this.slaveKey}, got ${payload.slaveKey}`,
      };
    }

    // 2. Proteksi versi monotonik (menolak jika versi lebih rendah dari yang sudah CONFIRMED)
    if (this.status === 'CONFIRMED' && payload.version < this.configVersion) {
      return {
        slaveKey: this.slaveKey,
        type: 'SETPOINT_ACK',
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `Versi kedaluwarsa (incoming v${payload.version} < active v${this.configVersion})`,
      };
    }

    // 3. Validasi batas relasional mikroklimat (lower <= target <= upper)
    if (payload.temp.lower > payload.temp.target || payload.temp.target > payload.temp.upper) {
      return {
        slaveKey: this.slaveKey,
        type: 'SETPOINT_ACK',
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: `Batas suhu tidak konsisten (${payload.temp.lower} > ${payload.temp.target} atau > ${payload.temp.upper})`,
      };
    }

    // 4. Hardening: Cek jika versi sama persis
    if (this.status === 'CONFIRMED' && payload.version === this.configVersion) {
      const isIdentical =
        payload.temp.target === this.currentSetpoints.tempSetpoint &&
        payload.humidity.target === this.currentSetpoints.humiditySetpoint;

      if (!isIdentical) {
        return {
          slaveKey: this.slaveKey,
          type: 'SETPOINT_ACK',
          version: payload.version,
          accepted: false,
          persistedNvs: false,
          errorReason: `Konflik versi: v${payload.version} sudah aktif dengan parameter berbeda`,
        };
      } else {
        // Idempoten: konfigurasi identik, skip penulisan NVS
        return {
          slaveKey: this.slaveKey,
          type: 'SETPOINT_ACK',
          version: payload.version,
          accepted: true,
          persistedNvs: true,
        };
      }
    }

    // 5. Simulasi kegagalan penyimpanan flash NVS
    if (this.simulateNvsFailure) {
      return {
        slaveKey: this.slaveKey,
        type: 'SETPOINT_ACK',
        version: payload.version,
        accepted: false,
        persistedNvs: false,
        errorReason: 'Gagal menulis atau memverifikasi ke flash NVS',
      };
    }

    // 6. Simpan sukses ke NVS dan update RAM
    this.nvsWriteCount++;
    this.nvsStorage = { ...payload };
    this.status = 'CONFIRMED';
    this.configVersion = payload.version;
    this.currentSetpoints.tempSetpoint = payload.temp.target;
    this.currentSetpoints.tempLower = payload.temp.lower;
    this.currentSetpoints.tempUpper = payload.temp.upper;
    this.currentSetpoints.humiditySetpoint = payload.humidity.target;

    return {
      slaveKey: this.slaveKey,
      type: 'SETPOINT_ACK',
      version: payload.version,
      accepted: true,
      persistedNvs: true,
    };
  }
}

describe('Integrasi Lokal Sinkronisasi Setpoint (Tahap 3.1 — 10 Skenario Uji)', () => {
  let service: SetpointsService;
  let esp32Mock: MockEsp32Device;

  // Mock Database State
  let dbRow: any;
  const mockChamber = { slave_key: 'slave1', display_name: 'Chamber 1', is_active: 1 };

  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
  };
  let mockMqttService: {
    publish: ReturnType<typeof vi.fn>;
    registerAckHandler: ReturnType<typeof vi.fn>;
    handleIncomingAck: ReturnType<typeof vi.fn>;
  };

  let registeredAckHandler: (slaveKey: string, payload: any) => Promise<void> | void;

  beforeEach(() => {
    esp32Mock = new MockEsp32Device('slave1');

    dbRow = {
      id: 1,
      slave_key: 'slave1',
      temp_target: '28.0',
      temp_lower: '26.0',
      temp_upper: '30.0',
      humidity_target: 85,
      humidity_lower: 80,
      humidity_upper: 90,
      light_target: 7000,
      light_lower: 6000,
      light_upper: 8000,
      intake_fan_speed: 60,
      exhaust_fan_speed: 50,
      blower_delay: 60,
      mist_off: 50,
      config_version: 0,
      ack_version: 0,
      sync_status: 'DEFAULT_UNCONFIRMED',
      sync_error: null,
      sync_requested_at: null,
      updated_at: new Date('2026-10-17T06:00:00.000Z'),
    };

    mockDatabaseService = {
      query: vi.fn(async (sql: string, params?: any[]) => {
        if (sql.includes('FROM chambers')) {
          return [[mockChamber], []];
        }
        if (sql.includes('SELECT config_version, ack_version, sync_status FROM chamber_setpoints')) {
          return [[{ config_version: dbRow.config_version, ack_version: dbRow.ack_version, sync_status: dbRow.sync_status }], []];
        }
        if (sql.includes('SELECT * FROM chamber_setpoints')) {
          return [[{ ...dbRow }], []];
        }
        if (sql.includes('UPDATE chamber_setpoints SET sync_status = ?') && sql.includes('TIMEOUT')) {
          dbRow.sync_status = params![0];
          dbRow.sync_error = params![1];
          return [{ affectedRows: 1 }, []];
        }
        if (sql.includes('UPDATE chamber_setpoints SET sync_status = ?, ack_version = ?')) {
          dbRow.sync_status = params![0];
          dbRow.ack_version = params![1];
          dbRow.sync_error = params![2];
          return [{ affectedRows: 1 }, []];
        }
        if (sql.includes('UPDATE chamber_setpoints SET sync_status = ?, sync_error = ?')) {
          dbRow.sync_status = params![0];
          dbRow.sync_error = params![1];
          return [{ affectedRows: 1 }, []];
        }
        if (sql.includes('UPDATE chamber_setpoints SET')) {
          // Dynamic update setpoints
          if (params) {
            // Find config_version, sync_status, temp_target, etc.
            const slaveKey = params[params.length - 1];
            dbRow.config_version = dbRow.config_version ? dbRow.config_version + 1 : 1792900001;
            dbRow.sync_status = 'PENDING';
            dbRow.sync_requested_at = new Date();
          }
          return [{ affectedRows: 1 }, []];
        }
        return [[], []];
      }),
    };

    mockMqttService = {
      publish: vi.fn().mockResolvedValue(true),
      registerAckHandler: vi.fn((type: string, handler: any) => {
        if (type === 'SETPOINT_ACK') {
          registeredAckHandler = handler;
        }
      }),
      handleIncomingAck: vi.fn(),
    };

    service = new SetpointsService(
      mockDatabaseService as unknown as DatabaseService,
      mockMqttService as unknown as MqttService,
    );
    service.onModuleInit();
  });

  // Skenario 1: Sukses Penuh (PATCH -> DB -> MQTT -> ESP32 -> NVS -> ACK -> IN_SYNC)
  it('Skenario 1: Alur lengkap sukses menghasilkan status IN_SYNC dan versi persisten', async () => {
    const patchDto: UpdateSetpointDto = { tempSetpoint: 27.5, humiditySetpoint: 88 };
    const res = await service.updateSetpoints('slave1', patchDto);

    expect(res.syncStatus).toBe('PENDING');
    expect(mockMqttService.publish).toHaveBeenCalledTimes(1);

    // Ambil payload yang dipublikasikan backend
    const [topic, payloadStr] = mockMqttService.publish.mock.calls[0];
    expect(topic).toBe('GerminationChamber/slave1/setpoint');
    const mqttPayload: SetpointMqttPayload = JSON.parse(payloadStr);

    // Simulasi ESP32 menerima payload dan merespons ACK
    const ack = esp32Mock.handleIncomingSetpoint(mqttPayload);
    expect(ack.accepted).toBe(true);
    expect(esp32Mock.status).toBe('CONFIRMED');

    // Kirim ACK kembali ke backend via handler
    await registeredAckHandler('slave1', ack);

    const statusAfter = await service.getSetpoints('slave1');
    expect(statusAfter.syncStatus).toBe('IN_SYNC');
    expect(statusAfter.acknowledgedVersion).toBe(mqttPayload.version);
  });

  // Skenario 2: ESP32 Menolak Konfigurasi (Batas Inverted)
  it('Skenario 2: ESP32 menolak konfigurasi batas tidak valid menghasilkan status REJECTED', async () => {
    // Simulasi payload salah yang terkirim ke MQTT
    const badPayload: SetpointMqttPayload = {
      version: 1792900002,
      timestamp: 1792900002,
      slaveKey: 'slave1',
      temp: { target: 25.0, lower: 29.0, upper: 30.0 }, // lower > target
      humidity: { target: 85, lower: 80, upper: 90 },
      light: { target: 7000, lower: 6000, upper: 8000 },
      ventilation: { intakeFanSpeed: 60, exhaustFanSpeed: 50 },
      timing: { blowerDelay: 60, mistOff: 50 },
    };

    const ack = esp32Mock.handleIncomingSetpoint(badPayload);
    expect(ack.accepted).toBe(false);
    expect(ack.errorReason).toContain('Batas suhu tidak konsisten');

    dbRow.config_version = badPayload.version;
    dbRow.sync_status = 'PENDING';

    await registeredAckHandler('slave1', ack);

    const statusAfter = await service.getSetpoints('slave1');
    expect(statusAfter.syncStatus).toBe('REJECTED');
    expect(statusAfter.syncErrorReason).toContain('Batas suhu tidak konsisten');
  });

  // Skenario 3: Broker Gagal Publish
  it('Skenario 3: Broker gagal publish menghasilkan status FAILED persisten', async () => {
    mockMqttService.publish.mockResolvedValueOnce(false);

    const res = await service.updateSetpoints('slave1', { tempSetpoint: 27.0 });

    expect(res.syncStatus).toBe('FAILED');
    expect(res.syncErrorReason).toBe('Gagal mempublikasikan payload ke MQTT broker');
    expect(dbRow.sync_status).toBe('FAILED');
  });

  // Skenario 4: ESP32 Tidak Mengirim ACK Sampai Timeout
  it('Skenario 4: ESP32 offline/tidak merespons hingga timeout menghasilkan status TIMEOUT', async () => {
    service.setAckTimeoutMs(5000); // 5 detik timeout

    // Permintaan 6 detik lalu
    dbRow.sync_status = 'PENDING';
    dbRow.config_version = 1792900005;
    dbRow.sync_requested_at = new Date(Date.now() - 6000);

    const status = await service.getSetpoints('slave1');

    expect(status.syncStatus).toBe('TIMEOUT');
    expect(status.syncErrorReason).toContain('timeout');
    expect(dbRow.sync_status).toBe('TIMEOUT');
  });

  // Skenario 5: Backend Restart Ketika Status PENDING
  it('Skenario 5: Backend restart ketika status PENDING berhasil memulihkan state dari database', async () => {
    dbRow.sync_status = 'PENDING';
    dbRow.config_version = 1792900010;
    dbRow.sync_requested_at = new Date(Date.now() - 1000); // 1 detik lalu, belum timeout

    // Instance service baru (simulasi server restart total)
    const restartedService = new SetpointsService(
      mockDatabaseService as unknown as DatabaseService,
      mockMqttService as unknown as MqttService,
    );

    const status = await restartedService.getSetpoints('slave1');

    expect(status.syncStatus).toBe('PENDING');
    expect(status.activeVersion).toBe(1792900010);
  });

  // Skenario 6: Dua PATCH Hampir Bersamaan
  it('Skenario 6: Dua PATCH paralel diserialisasi dan menghasilkan versi monotonik berbeda', async () => {
    let mockVersionCounter = 1792900000;
    mockDatabaseService.query.mockImplementation(async (sql: string) => {
      if (sql.includes('FROM chambers')) return [[mockChamber], []];
      if (sql.includes('SELECT * FROM chamber_setpoints')) {
        return [[{ ...dbRow, config_version: mockVersionCounter }], []];
      }
      if (sql.includes('UPDATE chamber_setpoints SET')) {
        mockVersionCounter++;
        return [{ affectedRows: 1 }, []];
      }
      return [[], []];
    });

    const [patch1, patch2] = await Promise.all([
      service.updateSetpoints('slave1', { tempSetpoint: 27.1 }),
      service.updateSetpoints('slave1', { tempSetpoint: 27.2 }),
    ]);

    expect(patch1.activeVersion).toBeDefined();
    expect(patch2.activeVersion).toBeDefined();
    expect(patch2.activeVersion!).toBeGreaterThan(patch1.activeVersion!);
  });

  // Skenario 7: ACK Lama Tiba Setelah Konfigurasi Baru Dikirim
  it('Skenario 7: ACK lama (stale) diabaikan dan tidak mengubah status konfigurasi aktif baru', async () => {
    dbRow.config_version = 1792900050; // Konfigurasi aktif saat ini v50
    dbRow.sync_status = 'PENDING';

    const staleAck: SetpointAckDto = {
      slaveKey: 'slave1',
      type: 'SETPOINT_ACK',
      version: 1792900040, // ACK dari request lama v40
      accepted: true,
      persistedNvs: true,
    };

    await registeredAckHandler('slave1', staleAck);

    // Status harus tetap PENDING untuk v50
    expect(dbRow.sync_status).toBe('PENDING');
    expect(dbRow.ack_version).not.toBe(staleAck.version);
  });

  // Skenario 8: Payload Retained Lama Diterima ESP32 yang Baru Boot
  it('Skenario 8: ESP32 yang baru boot menolak payload retained lama dari broker', () => {
    // ESP32 sebelumnya sudah menyimpan konfigurasi v200 di NVS
    esp32Mock.status = 'CONFIRMED';
    esp32Mock.configVersion = 200;

    // Broker mengirim pesan retained lama v150
    const oldRetainedPayload: SetpointMqttPayload = {
      version: 150,
      timestamp: 150,
      slaveKey: 'slave1',
      temp: { target: 28.0, lower: 26.0, upper: 30.0 },
      humidity: { target: 85, lower: 80, upper: 90 },
      light: { target: 7000, lower: 6000, upper: 8000 },
      ventilation: { intakeFanSpeed: 60, exhaustFanSpeed: 50 },
      timing: { blowerDelay: 60, mistOff: 50 },
    };

    const ack = esp32Mock.handleIncomingSetpoint(oldRetainedPayload);

    expect(ack.accepted).toBe(false);
    expect(ack.errorReason).toContain('Versi kedaluwarsa');
    expect(esp32Mock.configVersion).toBe(200); // RAM & NVS tidak terpengaruh
  });

  // Skenario 9: Penyimpanan NVS Gagal
  it('Skenario 9: Kegagalan penyimpanan NVS di ESP32 menghasilkan status REJECTED di backend', async () => {
    esp32Mock.simulateNvsFailure = true;

    const payload: SetpointMqttPayload = {
      version: 1792900060,
      timestamp: 1792900060,
      slaveKey: 'slave1',
      temp: { target: 28.0, lower: 26.0, upper: 30.0 },
      humidity: { target: 85, lower: 80, upper: 90 },
      light: { target: 7000, lower: 6000, upper: 8000 },
      ventilation: { intakeFanSpeed: 60, exhaustFanSpeed: 50 },
      timing: { blowerDelay: 60, mistOff: 50 },
    };

    const ack = esp32Mock.handleIncomingSetpoint(payload);
    expect(ack.accepted).toBe(false);
    expect(ack.persistedNvs).toBe(false);

    dbRow.config_version = payload.version;
    dbRow.sync_status = 'PENDING';

    await registeredAckHandler('slave1', ack);

    expect(dbRow.sync_status).toBe('REJECTED');
    expect(dbRow.sync_error).toContain('flash NVS');
  });

  // Skenario 10: Setpoint Identik Dikirim Ulang (Idempoten & Flash Wear-Leveling)
  it('Skenario 10: Setpoint identik dengan versi sama diproses secara idempoten tanpa menulis ulang NVS', () => {
    const payload: SetpointMqttPayload = {
      version: 1792900070,
      timestamp: 1792900070,
      slaveKey: 'slave1',
      temp: { target: 28.0, lower: 26.0, upper: 30.0 },
      humidity: { target: 85, lower: 80, upper: 90 },
      light: { target: 7000, lower: 6000, upper: 8000 },
      ventilation: { intakeFanSpeed: 60, exhaustFanSpeed: 50 },
      timing: { blowerDelay: 60, mistOff: 50 },
    };

    // Pengiriman pertama
    const ack1 = esp32Mock.handleIncomingSetpoint(payload);
    expect(ack1.accepted).toBe(true);
    expect(esp32Mock.nvsWriteCount).toBe(1);

    // Pengiriman ulang identik (misal retained message broker atau redelivery)
    const ack2 = esp32Mock.handleIncomingSetpoint(payload);
    expect(ack2.accepted).toBe(true);
    // Wear-leveling: nvsWriteCount TIDAK bertambah
    expect(esp32Mock.nvsWriteCount).toBe(1);
  });
});
