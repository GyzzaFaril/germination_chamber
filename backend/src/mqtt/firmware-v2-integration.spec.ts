import { describe, it, expect, beforeEach, vi } from 'vitest';
import { BadRequestException, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { ApiKeyGuard } from '../common/api-key.guard.js';
import { validateTelemetryPayload } from './dto/telemetry-payload.dto.js';
import { MqttService } from './mqtt.service.js';
import { SetpointsService } from '../setpoints/setpoints.service.js';
import { ActuatorsService } from '../actuators/actuators.service.js';
import type { DatabaseService } from '../database/database.service.js';

describe('Backend Integration — ESP32 Firmware v2 Contract', () => {
  describe('1. Telemetry Schema v2 DTO Validation', () => {
    it('harus mem-parse payload telemetry schema_version 2 lengkap dengan light_lux presisi & soil_moisture_percent null', () => {
      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 1796000000,
        sensor: {
          temperature: 28.3,
          humidity: 76.3,
          light_lux: 1.67,
          soil_moisture_raw: 2506,
          soil_moisture_percent: null,
        },
        sensor_valid: {
          aht20: true,
          bh1750: true,
          soil_moisture: true,
        },
        actuator: {
          led_heater: false,
          mist_maker: true,
          fan_speed: 45,
        },
        controller: {
          mode: 'AUTO',
          state: 'HUMIDIFYING',
          safety_override: false,
        },
      });

      const res = validateTelemetryPayload(payload, 'slave1');
      expect(res.schemaVersion).toBe(2);
      expect(res.slaveKey).toBe('slave1');
      expect(res.sensor.suhu1).toBe(28.3);
      expect(res.sensor.suhuAvg).toBe(28.3);
      expect(res.sensor.kelembaban1).toBe(76.3);
      expect(res.sensor.lightLux).toBe(1.67);
      expect(res.sensor.soilMoistureRaw).toBe(2506);
      expect(res.sensor.soilMoisturePercent).toBeNull();
      expect(res.sensorValid).toEqual({ aht20: true, bh1750: true, soilMoisture: true });
      expect(res.actuator?.ledHeaterState).toBe(false);
      expect(res.actuator?.mistMakerState).toBe(true);
      expect(res.actuator?.fanSpeed).toBe(45);
      expect(res.controller).toEqual({
        mode: 'AUTO',
        state: 'HUMIDIFYING',
        safetyOverride: false,
      });
    });

    it('harus mem-parse dry-run telemetry (actuator_requested, physical_outputs_enabled=false, mist safety timers)', () => {
      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 1796000010,
        sensor: {
          temperature: 27.5,
          humidity: 68.0,
          light_lux: 12.5,
          soil_moisture_raw: 2400,
          soil_moisture_percent: null,
        },
        sensor_valid: { aht20: true, bh1750: true, soil_moisture: true },
        actuator: { led_heater: false, mist_maker: false, fan_speed: 0 },
        actuator_requested: { led_heater: true, mist_maker: false, fan_speed: 40 },
        controller: {
          mode: 'AUTO',
          state: 'COOLDOWN',
          safety_override: false,
          physical_outputs_enabled: false,
          mist_cooldown_remaining_sec: 95,
          mist_on_elapsed_sec: 0,
        },
      });

      const res = validateTelemetryPayload(payload, 'slave1');
      expect(res.actuator?.ledHeaterState).toBe(false);
      expect(res.actuator?.mistMakerState).toBe(false);
      expect(res.actuator?.fanSpeed).toBe(0);
      expect(res.actuatorRequested).toEqual({
        ledHeater: true,
        mistMaker: false,
        fanSpeed: 40,
      });
      expect(res.controller).toEqual({
        mode: 'AUTO',
        state: 'COOLDOWN',
        safetyOverride: false,
        physicalOutputsEnabled: false,
        mistCooldownRemainingSec: 95,
        mistOnElapsedSec: 0,
      });
    });

    it('harus menyimpan null (bukan 0) ketika sensor AHT20 atau BH1750 ditandai invalid', () => {
      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        sensor: {
          temperature: null,
          humidity: null,
          light_lux: null,
          soil_moisture_raw: 2100,
          soil_moisture_percent: null,
        },
        sensor_valid: {
          aht20: false,
          bh1750: false,
          soil_moisture: true,
        },
        actuator: {
          led_heater: false,
          mist_maker: false,
          fan_speed: 30,
        },
        controller: {
          mode: 'AUTO',
          state: 'FAILSAFE',
          safety_override: true,
        },
      });

      const res = validateTelemetryPayload(payload, 'slave1');
      expect(res.sensor.suhuAvg).toBeNull();
      expect(res.sensor.kelembabanAvg).toBeNull();
      expect(res.sensor.lightLux).toBeNull();
      expect(res.sensorValid?.aht20).toBe(false);
      expect(res.controller?.safetyOverride).toBe(true);
    });

    it('harus menolak fan_speed > 100 atau soil_moisture_raw > 4095 atau slaveKey mismatch', () => {
      expect(() =>
        validateTelemetryPayload(
          JSON.stringify({
            schema_version: 2,
            slaveKey: 'slave2',
            sensor: { temperature: 28, humidity: 80, light_lux: 10, soil_moisture_raw: 2000, soil_moisture_percent: null },
          }),
          'slave1',
        ),
      ).toThrow(/mismatch/i);

      expect(() =>
        validateTelemetryPayload(
          JSON.stringify({
            schema_version: 2,
            slaveKey: 'slave1',
            sensor: { temperature: 28, humidity: 80, light_lux: 10, soil_moisture_raw: 5000, soil_moisture_percent: null },
          }),
          'slave1',
        ),
      ).toThrow(/4095/);

      expect(() =>
        validateTelemetryPayload(
          JSON.stringify({
            schema_version: 2,
            slaveKey: 'slave1',
            sensor: { temperature: 28, humidity: 80, light_lux: 10, soil_moisture_raw: 2000, soil_moisture_percent: null },
            actuator: { led_heater: false, mist_maker: false, fan_speed: 120 },
          }),
          'slave1',
        ),
      ).toThrow(/fan_speed/);
    });
  });

  describe('2. MqttService Persistence untuk Schema v2', () => {
    let mqttService: MqttService;
    let mockDb: { query: ReturnType<typeof vi.fn>; withTransaction: ReturnType<typeof vi.fn> };
    let mockConn: { query: ReturnType<typeof vi.fn> };

    beforeEach(() => {
      mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDb = {
        query: vi.fn().mockResolvedValue([[{ slave_key: 'slave1', is_active: 1 }]]),
        withTransaction: vi.fn(async (fn: any) => fn(mockConn)),
      };
      const config = new ConfigService({ MQTT_ENABLED: 'false' });
      mqttService = new MqttService(mockDb as unknown as DatabaseService, config);
    });

    it('harus menyimpan telemetry v2 ke chamber_sensor_logs (schema_version=2) dan chamber_actuator_feedback', async () => {
      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 1000,
        sensor: {
          temperature: 27.5,
          humidity: 81.2,
          light_lux: 42.75,
          soil_moisture_raw: 2400,
          soil_moisture_percent: null,
        },
        sensor_valid: { aht20: true, bh1750: true, soil_moisture: true },
        actuator: { led_heater: true, mist_maker: false, fan_speed: 30 },
        controller: { mode: 'AUTO', state: 'HEATING', safety_override: false },
      });

      const ok = await mqttService.handleIncomingMessage('GerminationChamber/slave1/data', payload);
      expect(ok).toBe(true);
      expect(mockConn.query).toHaveBeenCalledTimes(3); // sensor_logs + actuator_feedback + last_seen_at (no spectral_logs)
      expect(mockConn.query.mock.calls[0][0]).toContain('schema_version');
      expect(mockConn.query.mock.calls[0][1]).toContain(42.75);
      expect(mockConn.query.mock.calls[0][1]).toContain(2400);
      expect(mockConn.query.mock.calls[1][0]).toContain('led_heater_state');
      expect(mockConn.query.mock.calls[1][0]).toContain('safety_override');
    });

    it('harus menolak telemetri v2 untuk chamber yang tidak terdaftar atau non-aktif', async () => {
      mockDb.query.mockResolvedValueOnce([[]]); // unknown chamber
      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave99',
        sensor: { temperature: 27, humidity: 80, light_lux: 10, soil_moisture_raw: 2000, soil_moisture_percent: null },
      });
      expect(await mqttService.handleIncomingMessage('GerminationChamber/slave99/data', payload)).toBe(false);

      mockDb.query.mockResolvedValueOnce([[{ slave_key: 'slave1', is_active: 0 }]]); // inactive
      expect(
        await mqttService.handleIncomingMessage(
          'GerminationChamber/slave1/data',
          payload.replace('slave99', 'slave1'),
        ),
      ).toBe(false);
    });
  });

  describe('3. SetpointsService v2 Fields & MQTT Payload', () => {
    let setpointsService: SetpointsService;
    let mockDb: { query: ReturnType<typeof vi.fn> };
    let mockMqtt: { publish: ReturnType<typeof vi.fn>; registerAckHandler: ReturnType<typeof vi.fn> };

    const baseRow = {
      id: 1,
      slave_key: 'slave1',
      temp_target: 28.0,
      temp_lower: 26.0,
      temp_upper: 30.0,
      humidity_target: 85,
      humidity_lower: 80,
      humidity_upper: 90,
      light_target: 7000,
      light_lower: 6000,
      light_upper: 8000,
      intake_fan_speed: 60,
      exhaust_fan_speed: 50,
      fan_ventilation_speed: 30,
      fan_cooling_speed: 100,
      blower_delay: 60,
      mist_off: 50,
      mist_max_on_duration_sec: 60,
      mist_cooldown_sec: 120,
      config_version: 5,
      ack_version: 5,
      sync_status: 'IN_SYNC',
      updated_at: new Date(),
    };

    beforeEach(() => {
      mockDb = {
        query: vi.fn(),
        withTransaction: vi.fn(async (fn: any) => fn(mockDb)),
      };
      mockMqtt = {
        publish: vi.fn().mockResolvedValue(true),
        registerAckHandler: vi.fn(),
      };
      setpointsService = new SetpointsService(
        mockDb as unknown as DatabaseService,
        mockMqtt as unknown as MqttService,
      );
    });

    it('harus menerima partial PATCH untuk field v2 dan menerbitkan payload setpoint v2 ke MQTT', async () => {
      mockDb.query
        .mockResolvedValueOnce([[{ slave_key: 'slave1' }]]) // chamber exists
        .mockResolvedValueOnce([[baseRow]]) // current setpoint
        .mockResolvedValueOnce([{}]) // UPDATE
        .mockResolvedValueOnce([[{ slave_key: 'slave1', is_active: 1 }]]) // getSetpoints chamber
        .mockResolvedValueOnce([[{ ...baseRow, fan_ventilation_speed: 35, mist_max_on_duration_sec: 45, mist_cooldown_sec: 90 }]]); // getSetpoints row

      const res = await setpointsService.updateSetpoints('slave1', {
        fanVentilationSpeed: 35,
        maxOnDurationSeconds: 45,
        cooldownSeconds: 90,
      });

      expect(res.fanVentilationSpeed).toBe(35);
      expect(res.maxOnDurationSeconds).toBe(45);
      expect(res.cooldownSeconds).toBe(90);
      expect(mockMqtt.publish).toHaveBeenCalledTimes(1);
      const publishedJson = JSON.parse(mockMqtt.publish.mock.calls[0][1]);
      expect(publishedJson.ventilation.fan_ventilation_speed).toBe(35);
      expect(publishedJson.mist_maker.max_on_duration_seconds).toBe(45);
      expect(publishedJson.mist_maker.cooldown_seconds).toBe(90);
    });

    it('harus menolak fanCoolingSpeed < fanVentilationSpeed atau maxOnDurationSeconds < 5', async () => {
      await expect(
        setpointsService.updateSetpoints('slave1', { maxOnDurationSeconds: 2 }),
      ).rejects.toThrow(BadRequestException);

      mockDb.query
        .mockResolvedValueOnce([[{ slave_key: 'slave1' }]])
        .mockResolvedValueOnce([[baseRow]]);
      await expect(
        setpointsService.updateSetpoints('slave1', { fanVentilationSpeed: 80, fanCoolingSpeed: 50 }),
      ).rejects.toThrow(BadRequestException);
    });
  });

  describe('4. ActuatorsService v2 (led_heater, fan, command_id, COMMAND_ACK)', () => {
    let actuatorsService: ActuatorsService;
    let mockDb: { query: ReturnType<typeof vi.fn>; withTransaction: ReturnType<typeof vi.fn> };
    let mockMqtt: { publish: ReturnType<typeof vi.fn>; registerAckHandler: ReturnType<typeof vi.fn> };

    const activeChamber = { slave_key: 'slave1', display_name: 'Chamber 1', is_active: 1 };
    const cmdRow = {
      slave_key: 'slave1',
      operating_mode: 'manual',
      mist_maker_mode: 'manual',
      mist_maker_command: 0,
      led_heater_command: 1,
      fan_speed: 50,
      blower_mode: 'manual',
      blower_command: 0,
      intake_fan_mode: 'manual',
      intake_fan_speed: 50,
      exhaust_fan_mode: 'manual',
      exhaust_fan_speed: 50,
      lampu1_command: 1,
      lampu2_command: 0,
      lampu3_command: 0,
      lampu4_command: 0,
      lampu5_command: 0,
      updated_at: new Date(),
    };

    beforeEach(() => {
      mockDb = {
        query: vi.fn(),
        withTransaction: vi.fn(async (fn: any) => fn(mockDb)),
      };
      mockMqtt = {
        publish: vi.fn().mockResolvedValue(true),
        registerAckHandler: vi.fn(),
      };
      actuatorsService = new ActuatorsService(
        mockDb as unknown as DatabaseService,
        mockMqtt as unknown as MqttService,
      );
      actuatorsService.onModuleInit();
    });

    it('harus mendaftarkan MODE_ACK dan COMMAND_ACK handler saat onModuleInit', () => {
      expect(mockMqtt.registerAckHandler).toHaveBeenCalledWith('MODE_ACK', expect.any(Function));
      expect(mockMqtt.registerAckHandler).toHaveBeenCalledWith('COMMAND_ACK', expect.any(Function));
    });

    it('harus menerbitkan command led_heater dan fan dengan command_id lalu memproses COMMAND_ACK APPLIED/REJECTED/Duplicate', async () => {
      mockDb.query
        .mockResolvedValueOnce([[activeChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[{ operating_mode: 'manual' }]]) // DEF-02 mode guard
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE chamber_actuator_commands
        .mockResolvedValueOnce([{ insertId: 101, affectedRows: 1 }]) // INSERT chamber_command_audit_logs
        .mockResolvedValueOnce([[cmdRow]]); // SELECT latest commands

      const res = await actuatorsService.updateActuators('slave1', {
        command_id: 'cmd-001',
        actuator: 'led_heater',
        value: true,
      });

      expect(res.published).toBe(true);
      expect(res.commandId).toBe('cmd-001');
      expect(res.commandStatus).toBe('PENDING');
      expect(res.mqttPayload).toEqual({
        command_id: 'cmd-001',
        actuator: 'led_heater',
        value: true,
      });

      // Terima COMMAND_ACK accepted (UPDATE commands + UPDATE audit log dalam transaksi)
      mockDb.query
        .mockResolvedValueOnce([{ affectedRows: 1 }])
        .mockResolvedValueOnce([{ affectedRows: 1 }]);
      await actuatorsService.handleCommandAck('slave1', {
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: 'cmd-001',
        accepted: true,
      });
      expect(actuatorsService.getCommandStatus('slave1', 'cmd-001')?.status).toBe('APPLIED');

      // Duplicate ACK diabaikan secara idempoten (tidak memanggil DB lagi)
      const callsBefore = mockDb.query.mock.calls.length;
      await actuatorsService.handleCommandAck('slave1', {
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: 'cmd-001',
        accepted: false,
        errorReason: 'Duplicate should not overwrite APPLIED',
      });
      expect(mockDb.query.mock.calls.length).toBe(callsBefore);
      expect(actuatorsService.getCommandStatus('slave1', 'cmd-001')?.status).toBe('APPLIED');

      // Unknown command_id dicek di audit table lalu diabaikan dengan aman jika kosong
      mockDb.query.mockResolvedValueOnce([[]]);
      await actuatorsService.handleCommandAck('slave1', {
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: 'cmd-unknown',
        accepted: true,
      });
      expect(actuatorsService.getCommandStatus('slave1', 'cmd-unknown')).toBeNull();
    });

    it('harus memvalidasi rentang fan 0-100 dan menandai commandStatus FAILED jika MQTT publish gagal', async () => {
      mockDb.query.mockResolvedValueOnce([[activeChamber]]);
      await expect(
        actuatorsService.updateActuators('slave1', { actuator: 'fan', value: 150 }),
      ).rejects.toThrow(BadRequestException);

      mockMqtt.publish.mockResolvedValueOnce(false);
      mockDb.query
        .mockResolvedValueOnce([[activeChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[{ operating_mode: 'manual' }]]) // DEF-02 mode guard
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE commands
        .mockResolvedValueOnce([{ insertId: 102, affectedRows: 1 }]) // INSERT audit PENDING
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE commands FAILED
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE audit FAILED
        .mockResolvedValueOnce([[cmdRow]]); // SELECT latest commands

      const res = await actuatorsService.updateActuators('slave1', {
        command_id: 'cmd-003',
        actuator: 'fan',
        value: 50,
      });
      expect(res.published).toBe(false);
      expect(res.commandStatus).toBe('FAILED');
    });

    it('5. [DRY-RUN] harus memisahkan actuator fisik (OFF/0%) dari actuator_requested dan membaca physical_outputs_enabled=false', () => {
      const dryRunPayload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 700,
        sensor: {
          temperature: 25.3,
          humidity: 90.0,
          light_lux: 3.33,
          soil_moisture_raw: 2387,
          soil_moisture_percent: null,
        },
        sensor_valid: { aht20: true, bh1750: true, soil_moisture: true },
        actuator: { led_heater: false, mist_maker: false, fan_speed: 0 },
        actuator_requested: { led_heater: true, mist_maker: false, fan_speed: 30 },
        controller: {
          mode: 'AUTO',
          state: 'HEATING',
          safety_override: false,
          physical_outputs_enabled: false,
        },
      });

      const parsed = validateTelemetryPayload(dryRunPayload, 'slave1');
      expect(parsed.actuator?.ledHeaterState).toBe(false);
      expect(parsed.actuator?.mistMakerState).toBe(false);
      expect(parsed.actuator?.fanSpeed).toBe(0);
      expect(parsed.actuatorRequested).toEqual({
        ledHeater: true,
        mistMaker: false,
        fanSpeed: 30,
      });
      expect(parsed.controller?.physicalOutputsEnabled).toBe(false);
      expect(parsed.controller?.state).toBe('HEATING');
    });

    it('6. [INDEPENDENT MODES & FAN 0%] harus mengatur mode per aktuator secara independen, mereset Fan AUTO->MANUAL ke 0%, dan menegakkan per-actuator AUTO guard', async () => {
      // Switch ONLY fan to MANUAL -> fan_speed wajib direset ke 0, tanpa mengubah mist_maker_mode / led_heater_mode
      mockDb.query
        .mockResolvedValueOnce([[activeChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[{ mode_version: 10 }]]) // SELECT mode_version
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE commands
        .mockResolvedValueOnce([{ insertId: 103, affectedRows: 1 }]) // INSERT audit PENDING
        .mockResolvedValueOnce([[
          {
            ...cmdRow,
            operating_mode: 'auto',
            mist_maker_mode: 'auto',
            led_heater_mode: 'auto',
            fan_mode: 'manual',
            fan_speed: 0,
            intake_fan_speed: 0,
            exhaust_fan_speed: 0,
          },
        ]]);

      const fanManualRes = await actuatorsService.updateActuators('slave1', {
        command_id: 'cmd-mode-fan-1',
        actuator: 'fan',
        mode: 'manual',
      });

      expect(fanManualRes.published).toBe(true);
      expect(fanManualRes.commands.fanMode).toBe('manual');
      expect(fanManualRes.commands.mistMakerMode).toBe('auto');
      expect(fanManualRes.commands.ledHeaterMode).toBe('auto');
      expect(fanManualRes.commands.fanSpeed).toBe(0);

      // Pastikan retain=false untuk per-actuator mode command
      const modePubCall = mockMqtt.publish.mock.calls.find(
        (c: unknown[]) => c[0] === 'GerminationChamber/slave1/mode',
      );
      expect(modePubCall).toBeDefined();
      expect(modePubCall![4]).toBe(false);
      const publishedModeJson = JSON.parse(modePubCall![1] as string);
      expect(publishedModeJson.actuator).toBe('fan');
      expect(publishedModeJson.mode).toBe('MANUAL');

      // Per-actuator AUTO guard: fan (manual) diizinkan, mist_maker (auto) ditolak!
      mockDb.query
        .mockResolvedValueOnce([[activeChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[
          { operating_mode: 'auto', mist_maker_mode: 'auto', led_heater_mode: 'auto', fan_mode: 'manual' },
        ]])
        .mockResolvedValueOnce([{ affectedRows: 1 }]) // UPDATE commands
        .mockResolvedValueOnce([{ insertId: 104, affectedRows: 1 }]) // INSERT audit PENDING
        .mockResolvedValueOnce([[{ ...cmdRow, fan_mode: 'manual', fan_speed: 65 }]]);

      const fanValRes = await actuatorsService.updateActuators('slave1', {
        command_id: 'cmd-fan-65',
        actuator: 'fan',
        value: 65,
      });
      expect(fanValRes.published).toBe(true);

      mockDb.query
        .mockResolvedValueOnce([[activeChamber]]) // findChamber
        .mockResolvedValueOnce([[]]) // duplicate command_id audit check
        .mockResolvedValueOnce([[
          { operating_mode: 'auto', mist_maker_mode: 'auto', led_heater_mode: 'auto', fan_mode: 'manual' },
        ]])
        .mockResolvedValueOnce([{ insertId: 105, affectedRows: 1 }]); // INSERT audit REJECTED

      await expect(
        actuatorsService.updateActuators('slave1', {
          command_id: 'cmd-mist-blocked',
          actuator: 'mist_maker',
          value: true,
        }),
      ).rejects.toThrow(BadRequestException);
    });

    it('7. [AUD-06 & AUD-07] harus menolak legacy payload pada chamber v2 aktif dan memvalidasi ApiKeyGuard saat API_KEY aktif', async () => {
      const mockV2Mqtt = {
        ...mockMqtt,
        isV2ActiveChamber: vi.fn().mockReturnValue(true),
      };
      const v2ActuatorsSvc = new ActuatorsService(
        mockDb as unknown as DatabaseService,
        mockV2Mqtt as unknown as MqttService,
      );

      mockDb.query
        .mockResolvedValueOnce([[activeChamber]])
        .mockResolvedValueOnce([{ insertId: 106, affectedRows: 1 }]); // INSERT audit REJECTED
      await expect(
        v2ActuatorsSvc.updateActuators('slave1', { actuator: 'blower', value: true }),
      ).rejects.toThrow(/legacy/i);

      // Test ApiKeyGuard
      const guard = new ApiKeyGuard();
      const prevKey = process.env.API_KEY;
      process.env.API_KEY = 'test-secret-guard-key';
      try {
        const makeCtx = (method: string, headerKey?: string) =>
          ({
            switchToHttp: () => ({
              getRequest: () => ({
                method,
                headers: headerKey ? { 'x-api-key': headerKey } : {},
              }),
            }),
          }) as any;

        expect(guard.canActivate(makeCtx('GET'))).toBe(true);
        expect(() => guard.canActivate(makeCtx('POST'))).toThrow(UnauthorizedException);
        expect(() => guard.canActivate(makeCtx('POST', 'wrong'))).toThrow(UnauthorizedException);
        expect(guard.canActivate(makeCtx('POST', 'test-secret-guard-key'))).toBe(true);
      } finally {
        if (prevKey === undefined) delete process.env.API_KEY;
        else process.env.API_KEY = prevKey;
      }
    });
  });
});
