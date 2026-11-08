import { describe, it, expect, beforeEach, vi } from 'vitest';
import { BadRequestException, NotFoundException, InternalServerErrorException } from '@nestjs/common';
import { SetpointsService } from './setpoints.service.js';
import { DatabaseService } from '../database/database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import type { SetpointAckDto, SetpointMqttPayload } from './dto/setpoint.dto.js';

describe('SetpointsService (Tahap 3.1 Hardened)', () => {
  let service: SetpointsService;
  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
  };
  let mockMqttService: {
    publish: ReturnType<typeof vi.fn>;
    registerAckHandler: ReturnType<typeof vi.fn>;
  };

  const mockChamber = {
    slave_key: 'slave1',
    display_name: 'Chamber 1',
    is_active: 1,
  };

  const mockSetpointRow = {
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

  beforeEach(() => {
    mockDatabaseService = {
      query: vi.fn(),
    };
    mockMqttService = {
      publish: vi.fn().mockResolvedValue(true),
      registerAckHandler: vi.fn(),
    };
    service = new SetpointsService(
      mockDatabaseService as unknown as DatabaseService,
      mockMqttService as unknown as MqttService,
    );
  });

  describe('onModuleInit', () => {
    it('harus mendaftarkan SETPOINT_ACK handler ke MqttService', () => {
      service.onModuleInit();
      expect(mockMqttService.registerAckHandler).toHaveBeenCalledWith(
        'SETPOINT_ACK',
        expect.any(Function),
      );
    });
  });

  describe('getSetpoints & State Recovery (Skenario 5 & Skenario 4)', () => {
    it('harus membaca setpoint awal dengan status DEFAULT_UNCONFIRMED', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []]) // Cek chamber
        .mockResolvedValueOnce([[mockSetpointRow], []]); // Cek setpoints

      const result = await service.getSetpoints('slave1');

      expect(result).toBeDefined();
      expect(result.slaveKey).toBe('slave1');
      expect(result.tempSetpoint).toBe(28.0);
      expect(result.syncStatus).toBe('DEFAULT_UNCONFIRMED');
    });

    it('Skenario 5: harus memulihkan status PENDING dan versi persisten dari database setelah backend restart', async () => {
      const persistedPendingRow = {
        ...mockSetpointRow,
        config_version: 1792900000,
        sync_status: 'PENDING',
        sync_requested_at: new Date(Date.now() - 2000), // Baru diminta 2 detik lalu
      };

      // Buat instance service baru (simulasi server restart total)
      const freshRestartedService = new SetpointsService(
        mockDatabaseService as unknown as DatabaseService,
        mockMqttService as unknown as MqttService,
      );

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[persistedPendingRow], []]);

      const result = await freshRestartedService.getSetpoints('slave1');

      // Status tidak boleh hilang atau memberikan informasi palsu DEFAULT_UNCONFIRMED
      expect(result.syncStatus).toBe('PENDING');
      expect(result.activeVersion).toBe(1792900000);
    });

    it('Skenario 4: harus mengubah status PENDING menjadi TIMEOUT jika waktu tunggu ACK terlewati', async () => {
      const pastRequestedAt = new Date(Date.now() - 15000); // 15 detik lalu
      const pendingRow = {
        ...mockSetpointRow,
        config_version: 1792900000,
        sync_status: 'PENDING',
        sync_requested_at: pastRequestedAt,
      };

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[pendingRow], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]); // UPDATE TIMEOUT ke DB

      service.setAckTimeoutMs(10000); // Timeout 10 detik

      const result = await service.getSetpoints('slave1');

      expect(result.syncStatus).toBe('TIMEOUT');
      expect(result.syncErrorReason).toContain('timeout');
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        'UPDATE chamber_setpoints SET sync_status = ?, sync_error = ? WHERE slave_key = ? AND sync_status = ?',
        ['TIMEOUT', expect.any(String), 'slave1', 'PENDING'],
      );
    });

    it('harus melempar NotFoundException jika kabinet tidak ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[], []]);

      await expect(service.getSetpoints('slave99')).rejects.toThrow(NotFoundException);
    });
  });

  describe('updateSetpoints (Skenario 1, 3, 6 & Validasi Non-Finite)', () => {
    it('Skenario 1: harus memperbarui database dan mempublikasikan payload konfigurasi lengkap (QoS 1, retain: true)', async () => {
      const updatedRow = {
        ...mockSetpointRow,
        temp_target: '28.5',
        humidity_target: 87,
        config_version: 1792901234,
        sync_status: 'PENDING',
        updated_at: new Date('2026-10-17T06:10:00.000Z'),
      };

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []]) // Cek chamber
        .mockResolvedValueOnce([[mockSetpointRow], []]) // Cek current setpoint
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]) // UPDATE database
        .mockResolvedValueOnce([[mockChamber], []]) // getSetpoints: Cek chamber
        .mockResolvedValueOnce([[updatedRow], []]); // getSetpoints: Cek setpoint

      const result = await service.updateSetpoints('slave1', {
        tempSetpoint: 28.5,
        humiditySetpoint: 87,
      });

      expect(result.tempSetpoint).toBe(28.5);
      expect(result.humiditySetpoint).toBe(87);
      expect(result.syncStatus).toBe('PENDING');

      // Verifikasi panggilan MQTT publish
      expect(mockMqttService.publish).toHaveBeenCalledTimes(1);
      const [topic, payloadStr, qos, timeout, retain] = mockMqttService.publish.mock.calls[0];
      expect(topic).toBe('GerminationChamber/slave1/setpoint');
      expect(qos).toBe(1);
      expect(retain).toBe(true);

      const parsed: SetpointMqttPayload = JSON.parse(payloadStr);
      expect(parsed.slaveKey).toBe('slave1');
      expect(parsed.version).toBeGreaterThan(0);
      expect(parsed.temp.target).toBe(28.5);
      expect(parsed.temp.lower).toBe(26.0); // Field un-modified tetap ada lengkap
      expect(parsed.temp.upper).toBe(30.0);
      expect(parsed.ventilation.intakeFanSpeed).toBe(60);
      expect(parsed.timing.blowerDelay).toBe(60);
    });

    it('Skenario 3: harus menangani kegagalan publish MQTT dengan status FAILED persisten di database', async () => {
      mockMqttService.publish.mockResolvedValueOnce(false);

      const updatedRow = {
        ...mockSetpointRow,
        temp_target: '27.5',
        config_version: 1792901235,
        sync_status: 'FAILED',
        sync_error: 'Gagal mempublikasikan payload ke MQTT broker',
      };

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[mockSetpointRow], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]) // UPDATE awal
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]) // UPDATE FAILED status
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[updatedRow], []]);

      const result = await service.updateSetpoints('slave1', { tempSetpoint: 27.5 });

      expect(result.syncStatus).toBe('FAILED');
      expect(result.syncErrorReason).toBe('Gagal mempublikasikan payload ke MQTT broker');
    });

    it('Skenario 6: dua permintaan PATCH bersamaan harus diserialisasi sehingga versi selalu monotonik dan tidak duplikat', async () => {
      let currentVersionInDb = 100;
      const getDynamicRow = () => ({
        ...mockSetpointRow,
        config_version: currentVersionInDb,
      });

      mockDatabaseService.query.mockImplementation(async (sql: string) => {
        if (sql.includes('FROM chambers')) {
          return [[mockChamber], []];
        }
        if (sql.includes('SELECT * FROM chamber_setpoints')) {
          return [[getDynamicRow()], []];
        }
        if (sql.includes('UPDATE chamber_setpoints')) {
          currentVersionInDb += 1;
          return [{ affectedRows: 1 }, []];
        }
        return [[], []];
      });

      // Jalankan dua permintaan secara paralel
      const [res1, res2] = await Promise.all([
        service.updateSetpoints('slave1', { tempSetpoint: 28.1 }),
        service.updateSetpoints('slave1', { tempSetpoint: 28.2 }),
      ]);

      expect(res1.activeVersion).toBeDefined();
      expect(res2.activeVersion).toBeDefined();
      expect(res2.activeVersion!).toBeGreaterThan(res1.activeVersion!);
      expect(mockMqttService.publish).toHaveBeenCalledTimes(2);
    });

    it('harus menolak nilai non-finite (Infinity dan -Infinity)', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[mockSetpointRow], []]);

      await expect(
        service.updateSetpoints('slave1', { tempSetpoint: Infinity }),
      ).rejects.toThrow(BadRequestException);

      await expect(
        service.updateSetpoints('slave1', { humiditySetpoint: -Infinity }),
      ).rejects.toThrow(BadRequestException);
    });

    it('harus menolak batas bawah lebih tinggi dari target (tempLower > tempSetpoint)', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamber], []])
        .mockResolvedValueOnce([[mockSetpointRow], []]);

      await expect(
        service.updateSetpoints('slave1', { tempLower: 29.5 }), // current target 28.0
      ).rejects.toThrow(BadRequestException);
    });
  });

  describe('handleSetpointAck (Skenario 1, 2, 7 & Idempotensi)', () => {
    it('Skenario 1: harus mengubah status menjadi IN_SYNC dan menyimpan ack_version ke database', async () => {
      const activeVer = 1792905000;
      mockDatabaseService.query
        .mockResolvedValueOnce([[{ config_version: activeVer, ack_version: 0, sync_status: 'PENDING' }], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]); // UPDATE IN_SYNC

      const ackPayload: SetpointAckDto = {
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: activeVer,
        accepted: true,
        persistedNvs: true,
      };

      await service.handleSetpointAck('slave1', ackPayload);

      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        'UPDATE chamber_setpoints SET sync_status = ?, ack_version = ?, sync_error = ? WHERE slave_key = ?',
        ['IN_SYNC', activeVer, null, 'slave1'],
      );
    });

    it('Skenario 2 & 9: harus mengubah status menjadi REJECTED ketika ESP32 menolak konfigurasi / NVS gagal', async () => {
      const activeVer = 1792905000;
      mockDatabaseService.query
        .mockResolvedValueOnce([[{ config_version: activeVer, ack_version: 0, sync_status: 'PENDING' }], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]);

      const ackPayload: SetpointAckDto = {
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: activeVer,
        accepted: false,
        persistedNvs: false,
        errorReason: 'Gagal menulis atau memverifikasi ke flash NVS',
      };

      await service.handleSetpointAck('slave1', ackPayload);

      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        'UPDATE chamber_setpoints SET sync_status = ?, ack_version = ?, sync_error = ? WHERE slave_key = ?',
        ['REJECTED', activeVer, 'Gagal menulis atau memverifikasi ke flash NVS', 'slave1'],
      );
    });

    it('Skenario 7: harus mengabaikan stale ACK dengan versi lebih rendah dari versi aktif di database', async () => {
      const activeVer = 1792905000;
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ config_version: activeVer, ack_version: 0, sync_status: 'PENDING' }],
        [],
      ]);

      const staleAck: SetpointAckDto = {
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: activeVer - 50, // Versi lama
        accepted: true,
        persistedNvs: true,
      };

      await service.handleSetpointAck('slave1', staleAck);

      // Pastikan tidak ada query UPDATE ke database untuk stale ACK
      expect(mockDatabaseService.query).toHaveBeenCalledTimes(1); // Hanya SELECT
    });

    it('harus mengabaikan ACK jika slaveKey dalam payload tidak cocok dengan slaveKey topik', async () => {
      const ackMismatch: SetpointAckDto = {
        slaveKey: 'slave2',
        type: 'SETPOINT_ACK',
        version: 1792905000,
        accepted: true,
        persistedNvs: true,
      };

      await service.handleSetpointAck('slave1', ackMismatch);

      expect(mockDatabaseService.query).not.toHaveBeenCalled();
    });

    it('Skenario 10: harus menangani ACK duplikat secara aman dan idempoten', async () => {
      const activeVer = 1792905000;
      mockDatabaseService.query
        .mockResolvedValueOnce([[{ config_version: activeVer, ack_version: 0, sync_status: 'PENDING' }], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []])
        .mockResolvedValueOnce([[{ config_version: activeVer, ack_version: activeVer, sync_status: 'IN_SYNC' }], []])
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]);

      const ack: SetpointAckDto = {
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: activeVer,
        accepted: true,
        persistedNvs: true,
      };

      await service.handleSetpointAck('slave1', ack);
      await service.handleSetpointAck('slave1', ack);

      expect(mockDatabaseService.query).toHaveBeenCalledTimes(4);
    });
  });
});
