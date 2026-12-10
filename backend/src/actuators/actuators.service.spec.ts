import { describe, it, expect, beforeEach, vi } from 'vitest';
import { BadRequestException, InternalServerErrorException, NotFoundException } from '@nestjs/common';
import { ActuatorsService } from './actuators.service.js';
import { DatabaseService } from '../database/database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';

describe('ActuatorsService', () => {
  let service: ActuatorsService;
  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
    withTransaction: ReturnType<typeof vi.fn>;
  };
  let mockMqttService: {
    publish: ReturnType<typeof vi.fn>;
    isConnected: ReturnType<typeof vi.fn>;
  };

  const mockActiveChamber = {
    slave_key: 'slave1',
    display_name: 'Chamber 1',
    is_active: 1,
  };

  const mockCommandsRow = {
    slave_key: 'slave1',
    operating_mode: 'auto',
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
    updated_at: new Date('2026-10-17T12:00:00.000Z'),
  };

  const mockFeedbackRow = {
    slave_key: 'slave1',
    mist_maker_state: 1,
    blower_state: 0,
    intake_fan_speed: 70,
    exhaust_fan_speed: 55,
    lampu1_state: 1,
    lampu2_state: 0,
    lampu3_state: 0,
    lampu4_state: 0,
    lampu5_state: 0,
    last_reported: new Date('2026-10-17T12:01:00.000Z'),
  };

  beforeEach(() => {
    mockDatabaseService = {
      query: vi.fn(),
      withTransaction: vi.fn(async (fn: any) => fn(mockDatabaseService)),
    };

    mockMqttService = {
      publish: vi.fn().mockResolvedValue(true),
      isConnected: vi.fn().mockReturnValue(true),
    };

    service = new ActuatorsService(
      mockDatabaseService as unknown as DatabaseService,
      mockMqttService as unknown as MqttService,
    );
  });

  describe('Validasi slaveKey', () => {
    it('harus menolak slaveKey kosong atau format tidak sesuai', async () => {
      await expect(service.getActuators('')).rejects.toThrow(BadRequestException);
      await expect(service.getActuators('chamber1')).rejects.toThrow(BadRequestException);
      await expect(service.getActuators('slave0')).rejects.toThrow(BadRequestException);
    });
  });

  describe('getActuators', () => {
    it('harus melempar NotFoundException jika chamber tidak ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]); // Chamber not found

      await expect(service.getActuators('slave1')).rejects.toThrow(NotFoundException);
    });

    it('harus mengembalikan target commands dan feedback ketika keduanya ada di database', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]]) // findChamber
        .mockResolvedValueOnce([[mockCommandsRow]]) // get commands
        .mockResolvedValueOnce([[mockFeedbackRow]]); // get feedback

      const result = await service.getActuators('slave1');

      expect(result.slaveKey).toBe('slave1');
      expect(result.commands.operatingMode).toBe('auto');
      expect(result.commands.intakeFanSpeed).toBe(60);
      expect(result.feedback.mistMakerState).toBe(true);
      expect(result.feedback.intakeFanSpeed).toBe(70);
      expect(result.feedback.lastReported).toBe('2026-10-17T12:01:00.000Z');
    });

    it('harus menginisialisasi default commands jika row commands belum ada', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // get commands (empty)
        .mockResolvedValueOnce([{}]) // insert default commands
        .mockResolvedValueOnce([[mockCommandsRow]]) // get newly created commands
        .mockResolvedValueOnce([[]]); // get feedback (empty)

      const result = await service.getActuators('slave1');

      expect(result.slaveKey).toBe('slave1');
      expect(result.commands).toBeDefined();
      expect(result.feedback.lastReported).toBeNull();
    });
  });

  describe('updateActuators - Validasi Input & Chamber State', () => {
    it('harus melempar NotFoundException jika chamber tidak terdaftar', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      await expect(
        service.updateActuators('slave1', { actuator: 'mist_maker', value: true }),
      ).rejects.toThrow(NotFoundException);
    });

    it('harus melempar BadRequestException jika chamber berstatus non-aktif', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ ...mockActiveChamber, is_active: 0 }],
      ]);

      await expect(
        service.updateActuators('slave1', { actuator: 'mist_maker', value: true }),
      ).rejects.toThrow(BadRequestException);
    });

    it('harus menolak payload kosong', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(service.updateActuators('slave1', {})).rejects.toThrow(
        BadRequestException,
      );
    });

    it('harus menolak field tidak dikenal', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', { unknownField: 123 } as any),
      ).rejects.toThrow(/tidak dikenal/);
    });

    it('harus menolak nama aktuator yang tidak sah', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', { actuator: 'laser_cannon', value: true }),
      ).rejects.toThrow(/tidak valid/);
    });

    it('harus menolak nilai non-boolean pada mist_maker dan blower', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', { actuator: 'mist_maker', value: 'ON' as any }),
      ).rejects.toThrow(/boolean/);
    });

    it('harus menolak kecepatan fan yang di luar rentang 0-100 atau bukan integer', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', { actuator: 'intake_fan', value: 120 }),
      ).rejects.toThrow(/integer antara 0 dan 100/);

      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', { actuator: 'exhaust_fan', value: -5 }),
      ).rejects.toThrow(/integer antara 0 dan 100/);

      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', { actuator: 'intake_fan', value: 50.5 }),
      ).rejects.toThrow(/integer antara 0 dan 100/);
    });

    it('harus menolak mode lampu auto', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', {
          actuator: 'lampu',
          value: true,
          mode: 'auto',
        }),
      ).rejects.toThrow(/manual/);
    });
  });

  describe('updateActuators - Eksekusi Berhasil & Integrasi MQTT', () => {
    it('harus memperbarui mist_maker di DB dan mempublikasikan payload v2 dengan command_id ke MQTT topic kontrol', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]]) // findChamber
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // update commands
        .mockResolvedValueOnce([{ insertId: 1, affectedRows: 1 }]) // insert audit log PENDING
        .mockResolvedValueOnce([[
          { ...mockCommandsRow, mist_maker_command: 1, mist_maker_mode: 'manual' },
        ]]); // get latest commands

      mockMqttService.publish.mockResolvedValueOnce(true);

      const result = await service.updateActuators('slave1', {
        actuator: 'mist_maker',
        value: true,
        mode: 'manual',
      });

      expect(result.success).toBe(true);
      expect(result.published).toBe(true);
      expect(result.commandId).toMatch(/^cmd-/);
      expect(result.commandStatus).toBe('PENDING');
      expect(result.mqttPayload).toEqual({
        command_id: result.commandId,
        actuator: 'mist_maker',
        value: true,
      });
      expect(mockMqttService.publish).toHaveBeenCalledWith(
        'GerminationChamber/slave1/control',
        JSON.stringify({
          command_id: result.commandId,
          actuator: 'mist_maker',
          value: true,
        }),
      );

      // Pastikan query update dipanggil dengan parameter yang benar
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        expect.stringContaining('UPDATE chamber_actuator_commands SET'),
        expect.arrayContaining(['manual', 1, result.commandId, 'PENDING', 'slave1']),
      );
    });

    it('[DEF-02] harus menolak perintah manual mist_maker/led_heater/fan saat chamber dalam mode AUTO', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[{ operating_mode: 'auto' }]]) // mode guard check
        .mockResolvedValueOnce([{ insertId: 2, affectedRows: 1 }]); // insert REJECTED audit log

      await expect(
        service.updateActuators('slave1', {
          command_id: 'cmd-auto-blocked-1',
          actuator: 'mist_maker',
          value: true,
        }),
      ).rejects.toThrow(/Chamber dalam mode AUTO/);
      expect(mockMqttService.publish).not.toHaveBeenCalled();
    });

    it('[DEF-02] harus menolak duplicate command_id pada perintah manual', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[{ operating_mode: 'manual' }]]); // mode guard check
      mockDatabaseService.query
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // update commands
        .mockResolvedValueOnce([{ insertId: 3, affectedRows: 1 }]) // insert audit PENDING
        .mockResolvedValueOnce([[
          { ...mockCommandsRow, operating_mode: 'manual', mist_maker_command: 1 },
        ]]);

      const first = await service.updateActuators('slave1', {
        command_id: 'cmd-dup-001',
        actuator: 'mist_maker',
        value: true,
      });
      expect(first.success).toBe(true);

      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          command_id: 'cmd-dup-001',
          actuator: 'mist_maker',
          value: false,
        }),
      ).rejects.toThrow(/Duplicate command_id/);
    });

    it('harus menangani kontrol kecepatan intake_fan dan exhaust_fan dengan benar', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 4, affectedRows: 1 }])
        .mockResolvedValueOnce([[
          { ...mockCommandsRow, intake_fan_speed: 85, intake_fan_mode: 'manual' },
        ]]);

      const result = await service.updateActuators('slave1', {
        actuator: 'intake_fan',
        value: 85,
        mode: 'manual',
      });

      expect(result.success).toBe(true);
      expect(result.mqttPayload).toEqual({ intakefan: 85 });
      expect(mockMqttService.publish).toHaveBeenCalledWith(
        'GerminationChamber/slave1/control',
        JSON.stringify({ intakefan: 85 }),
      );
    });

    it('harus menyalakan seluruh lampu 1-5 saat actuator lampu dikirim', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 5, affectedRows: 1 }])
        .mockResolvedValueOnce([[
          {
            ...mockCommandsRow,
            lampu1_command: 1,
            lampu2_command: 1,
            lampu3_command: 1,
            lampu4_command: 1,
            lampu5_command: 1,
          },
        ]]);

      const result = await service.updateActuators('slave1', {
        actuator: 'lampu',
        value: true,
      });

      expect(result.success).toBe(true);
      expect(result.mqttPayload).toEqual({
        lampu1: true,
        lampu2: true,
        lampu3: true,
        lampu4: true,
        lampu5: true,
      });
    });

    it('harus mendukung batch field payload (misal: intakeFanSpeed dan blowerCommand)', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 6, affectedRows: 1 }])
        .mockResolvedValueOnce([[
          {
            ...mockCommandsRow,
            blower_command: 1,
            intake_fan_speed: 75,
          },
        ]]);

      const result = await service.updateActuators('slave1', {
        blowerCommand: true,
        intakeFanSpeed: 75,
      });

      expect(result.success).toBe(true);
      expect(result.mqttPayload).toEqual({
        blower: true,
        intakefan: 75,
      });
    });
  });

  describe('updateActuators - Penanganan Kegagalan MQTT dan Database', () => {
    it('harus menandai published: false dengan pesan yang jelas jika publish MQTT gagal', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual' }]]) // DEF-02 mode guard check
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // update commands
        .mockResolvedValueOnce([{ insertId: 7, affectedRows: 1 }]) // insert audit PENDING
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // update commands FAILED
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // update audit FAILED
        .mockResolvedValueOnce([[mockCommandsRow]]);

      mockMqttService.publish.mockResolvedValueOnce(false); // Broker offline / timeout

      const result = await service.updateActuators('slave1', {
        actuator: 'mist_maker',
        value: false,
      });

      expect(result.success).toBe(true);
      expect(result.published).toBe(false);
      expect(result.commandStatus).toBe('FAILED');
      expect(result.message).toMatch(/pengiriman ke broker MQTT gagal/);
    });

    it('harus melempar InternalServerErrorException dan TIDAK mempublish ke MQTT jika DB gagal', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockRejectedValueOnce(new Error('MySQL Deadlock or Timeout'));

      await expect(
        service.updateActuators('slave1', { actuator: 'blower', value: true }),
      ).rejects.toThrow(InternalServerErrorException);

      expect(mockMqttService.publish).not.toHaveBeenCalled();
    });

    it('harus menolak request batch jika salah satu field tidak dikenal atau tidak valid dan TIDAK mengubah DB maupun mempublish MQTT (atomic protection)', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', {
          blowerCommand: true,
          intakeFanSpeed: 999, // tidak valid (out of bounds)
        }),
      ).rejects.toThrow(BadRequestException);

      // Verifikasi bahwa tidak ada operasi UPDATE database yang dijalankan
      expect(mockDatabaseService.query).not.toHaveBeenCalledWith(
        expect.stringContaining('UPDATE chamber_actuator_commands'),
        expect.anything(),
      );
      // Verifikasi bahwa tidak ada publish MQTT yang dijalankan
      expect(mockMqttService.publish).not.toHaveBeenCalled();
    });

    it('harus menolak request batch jika mengandung field tidak dikenal dan TIDAK mengubah DB', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);

      await expect(
        service.updateActuators('slave1', {
          mistMakerCommand: true,
          unsupportedField: 'random_val',
        } as any),
      ).rejects.toThrow(/tidak dikenal/);

      expect(mockDatabaseService.query).not.toHaveBeenCalledWith(
        expect.stringContaining('UPDATE chamber_actuator_commands'),
        expect.anything(),
      );
      expect(mockMqttService.publish).not.toHaveBeenCalled();
    });

    it('harus memastikan perintah parsial hanya mengupdate kolom yang ditentukan dan mempertahankan field lain', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 8, affectedRows: 1 }])
        .mockResolvedValueOnce([[
          { ...mockCommandsRow, blower_command: 1 },
        ]]);

      await service.updateActuators('slave1', {
        actuator: 'blower',
        value: true,
      });

      // Periksa query UPDATE yang dieksekusi: hanya blower_command yang di-set
      const updateCall = mockDatabaseService.query.mock.calls.find(call =>
        typeof call[0] === 'string' && call[0].includes('UPDATE chamber_actuator_commands SET blower_command = ?'),
      );
      expect(updateCall).toBeDefined();
      expect(updateCall![0]).not.toContain('mist_maker_command = ?');
      expect(updateCall![0]).not.toContain('intake_fan_speed = ?');
    });

    it('harus menerima nilai fan tepat pada batas sah 0% dan 100%', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 9, affectedRows: 1 }])
        .mockResolvedValueOnce([[mockCommandsRow]])
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 10, affectedRows: 1 }])
        .mockResolvedValueOnce([[mockCommandsRow]]);

      const resMin = await service.updateActuators('slave1', {
        actuator: 'intake_fan',
        value: 0,
      });
      expect(resMin.success).toBe(true);
      expect(resMin.mqttPayload).toEqual({ intakefan: 0 });

      const resMax = await service.updateActuators('slave1', {
        actuator: 'exhaust_fan',
        value: 100,
      });
      expect(resMax.success).toBe(true);
      expect(resMax.mqttPayload).toEqual({ exhaustfan: 100 });
    });

    it('harus menolak nilai fan jika bertipe boolean atau string', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          actuator: 'intake_fan',
          value: true as any,
        }),
      ).rejects.toThrow(BadRequestException);

      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          actuator: 'exhaust_fan',
          value: '50' as any,
        }),
      ).rejects.toThrow(BadRequestException);
    });
  });

  describe('Command Audit Persistence & Extended Feedback Read-Back (Migration 006)', () => {
    it('harus membaca extended feedback dari SQL saat runtime cache kosong (misal setelah restart)', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[mockCommandsRow]])
        .mockResolvedValueOnce([[
          {
            ...mockFeedbackRow,
            led_heater_state: 0,
            fan_speed: 0,
            controller_mode: 'MIXED',
            controller_state: 'COOLDOWN',
            safety_override: 1,
            physical_outputs_enabled: 0,
            requested_led_heater: 1,
            requested_mist_maker: 0,
            requested_fan_speed: 30,
            mist_cooldown_remaining_sec: 85,
            mist_on_elapsed_sec: 0,
            mist_maker_mode: 'AUTO',
            led_heater_mode: 'MANUAL',
            fan_mode: 'AUTO',
          },
        ]]);

      const res = await service.getActuators('slave1');
      expect(res.feedback.physicalOutputsEnabled).toBe(false);
      expect(res.feedback.ledHeaterState).toBe(false);
      expect(res.feedback.fanSpeed).toBe(0);
      expect(res.feedback.requestedActuators).toEqual({
        ledHeater: true,
        mistMaker: false,
        fanSpeed: 30,
      });
      expect(res.feedback.mistCooldownRemainingSec).toBe(85);
      expect(res.feedback.mistOnElapsedSec).toBe(0);
      expect(res.feedback.actuatorModes).toEqual({
        mistMaker: 'AUTO',
        ledHeater: 'MANUAL',
        fan: 'AUTO',
      });
    });

    it('harus menolak duplicate command_id dari tabel audit SQL setelah restart tanpa insert baris baru', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[
          {
            id: 42,
            slave_key: 'slave1',
            command_id: 'cmd-persisted-dup',
            action_type: 'MANUAL_COMMAND',
            actuator: 'fan',
            requested_value: '50',
            status: 'APPLIED',
            error_reason: null,
            created_at: new Date(),
            updated_at: new Date(),
          },
        ]]);

      await expect(
        service.updateActuators('slave1', {
          command_id: 'cmd-persisted-dup',
          actuator: 'fan',
          value: 50,
        }),
      ).rejects.toThrow(/Duplicate command_id/);

      const insertAuditCalls = mockDatabaseService.query.mock.calls.filter(
        (c) => typeof c[0] === 'string' && c[0].includes('INSERT INTO chamber_command_audit_logs'),
      );
      expect(insertAuditCalls.length).toBe(0);
    });

    it('harus menangani delayed ACK tanpa mengorupsi perintah baru dan menangani kegagalan SQL pada ACK tanpa crash', async () => {
      // Kirim cmd-old lalu cmd-new
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual', fan_mode: 'manual' }]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 50, affectedRows: 1 }])
        .mockResolvedValueOnce([[{ ...mockCommandsRow, operating_mode: 'manual', last_command_id: 'cmd-old', last_command_status: 'PENDING' }]]);
      await service.updateActuators('slave1', {
        command_id: 'cmd-old',
        actuator: 'fan',
        value: 20,
      });

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual', fan_mode: 'manual' }]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 51, affectedRows: 1 }])
        .mockResolvedValueOnce([[{ ...mockCommandsRow, operating_mode: 'manual', last_command_id: 'cmd-new', last_command_status: 'PENDING' }]]);
      await service.updateActuators('slave1', {
        command_id: 'cmd-new',
        actuator: 'fan',
        value: 80,
      });

      // Delayed ACK untuk cmd-old hanya menargetkan last_command_id = 'cmd-old' & audit command_id = 'cmd-old'
      mockDatabaseService.query
        .mockResolvedValueOnce([{ affectedRows: 0 }]) // commands row sudah cmd-new -> 0 row terpengaruh
        .mockResolvedValueOnce([{ affectedRows: 1 }]); // audit row cmd-old -> APPLIED
      await service.handleCommandAck('slave1', {
        slaveKey: 'slave1',
        command_id: 'cmd-old',
        accepted: true,
      });

      expect(service.getCommandStatus('slave1', 'cmd-new')?.status).toBe('PENDING');
      expect(service.getCommandStatus('slave1', 'cmd-old')?.status).toBe('APPLIED');

      // Simulasi SQL failure saat memproses COMMAND_ACK cmd-new -> tidak throw unhandled exception & tidak klaim APPLIED
      mockDatabaseService.withTransaction.mockRejectedValueOnce(new Error('SQL Connection Lost'));
      await expect(
        service.handleCommandAck('slave1', {
          slaveKey: 'slave1',
          command_id: 'cmd-new',
          accepted: true,
        }),
      ).resolves.toBeUndefined();
      expect(service.getCommandStatus('slave1', 'cmd-new')?.status).toBe('PENDING');
    });

    it('harus melakukan rollback transaksi dan tidak mempublish MQTT jika penulisan audit log gagal', async () => {
      const txConn = {
        query: vi
          .fn()
          .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE chamber_actuator_commands sukses
          .mockRejectedValueOnce(new Error('FK or Audit Insert Failed')), // INSERT chamber_command_audit_logs gagal
      };
      let rolledBack = false;
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb: any) => {
        try {
          return await cb(txConn);
        } catch (err) {
          rolledBack = true;
          throw err;
        }
      });

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual', fan_mode: 'manual' }]]);

      await expect(
        service.updateActuators('slave1', {
          command_id: 'cmd-tx-fail',
          actuator: 'fan',
          value: 40,
        }),
      ).rejects.toThrow(InternalServerErrorException);

      expect(rolledBack).toBe(true);
      expect(mockMqttService.publish).not.toHaveBeenCalled();
    });

    it('menegakkan kontrak panjang command_id 1..39 karakter tanpa pemotongan (min=1, max=39, >39 ditolak)', async () => {
      const cid1 = 'x';
      const cid39 = 'cmd-12345678901234567890123456789012345';
      const cid40 = 'cmd-123456789012345678901234567890123456';
      expect(cid1).toHaveLength(1);
      expect(cid39).toHaveLength(39);
      expect(cid40).toHaveLength(40);

      // 1. Panjang 0 / whitespace & 40 karakter wajib ditolak BadRequestException tanpa mutasi DB/MQTT
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          command_id: '   ',
          actuator: 'fan',
          value: 50,
        }),
      ).rejects.toThrow(BadRequestException);

      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          command_id: cid40,
          actuator: 'fan',
          value: 50,
        }),
      ).rejects.toThrow(BadRequestException);
      expect(mockMqttService.publish).not.toHaveBeenCalled();

      // 2. Panjang minimum 1 karakter diterima utuh
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual', fan_mode: 'manual' }]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 61, affectedRows: 1 }])
        .mockResolvedValueOnce([[{ ...mockCommandsRow, operating_mode: 'manual', last_command_id: cid1, last_command_status: 'PENDING' }]]);

      const res1 = await service.updateActuators('slave1', {
        command_id: cid1,
        actuator: 'fan',
        value: 25,
      });
      expect(res1.commandId).toBe(cid1);
      expect(res1.mqttPayload?.command_id).toBe(cid1);

      // 3. Panjang maksimum 39 karakter diterima utuh, round-trip COMMAND_ACK berhasil, dan duplikat ditolak
      mockDatabaseService.query
        .mockResolvedValueOnce([[mockActiveChamber]])
        .mockResolvedValueOnce([[]])
        .mockResolvedValueOnce([[{ operating_mode: 'manual', fan_mode: 'manual' }]])
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ insertId: 62, affectedRows: 1 }])
        .mockResolvedValueOnce([[{ ...mockCommandsRow, operating_mode: 'manual', last_command_id: cid39, last_command_status: 'PENDING' }]]);

      const res39 = await service.updateActuators('slave1', {
        command_id: cid39,
        actuator: 'fan',
        value: 75,
      });
      expect(res39.commandId).toBe(cid39);
      expect(res39.mqttPayload?.command_id).toBe(cid39);

      mockDatabaseService.query
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ affectedRows: 1 }]);
      await service.handleCommandAck('slave1', {
        slaveKey: 'slave1',
        command_id: cid39,
        accepted: true,
      });
      expect(service.getCommandStatus('slave1', cid39)?.status).toBe('APPLIED');

      // Duplikat 39-char ditolak
      mockDatabaseService.query.mockResolvedValueOnce([[mockActiveChamber]]);
      await expect(
        service.updateActuators('slave1', {
          command_id: cid39,
          actuator: 'fan',
          value: 75,
        }),
      ).rejects.toThrow(BadRequestException);
    });
  });
});
