import fs from 'node:fs';
import path from 'node:path';
import dotenv from 'dotenv';
import mysql from 'mysql2/promise';
import { ConfigService } from '@nestjs/config';
import { BadRequestException } from '@nestjs/common';
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { DatabaseService } from './database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import { ActuatorsService } from '../actuators/actuators.service.js';
import { MonitoringService } from '../monitoring/monitoring.service.js';

dotenv.config({ path: path.resolve(process.cwd(), '.env') });

const LIVE_DB = process.env.DB_DATABASE || process.env.DB_NAME || 'germination_chamber';
const TEST_DB = 'germination_chamber_test_persistence';

if (TEST_DB === LIVE_DB) {
  throw new Error('SAFETY ABORT: Test database must never match operational database');
}

describe('Isolated MySQL Integration — Extended Feedback & Command Audit Persistence (Migration 006)', () => {
  let dbHost: string;
  let dbPort: number;
  let dbUser: string;
  let dbPassword: string;

  let databaseService: DatabaseService;
  let mqttService: MqttService;
  let actuatorsService: ActuatorsService;
  let monitoringService: MonitoringService;
  let mockPublish: ReturnType<typeof vi.fn>;

  beforeAll(async () => {
    dbHost = process.env.DB_HOST || '127.0.0.1';
    dbPort = Number(process.env.DB_PORT || 3306);
    dbUser =
      process.env.DB_TEST_ADMIN_USERNAME ||
      process.env.DB_USERNAME ||
      process.env.DB_USER ||
      'root';
    dbPassword =
      process.env.DB_TEST_ADMIN_PASSWORD || process.env.DB_PASSWORD || '';

    if (!dbPassword) {
      throw new Error('DB_PASSWORD is required in backend/.env to run isolated MySQL integration tests');
    }

    // 1. Create isolated test database and apply Migrations 001..006 cleanly
    const adminConn = await mysql.createConnection({
      host: dbHost,
      port: dbPort,
      user: dbUser,
      password: dbPassword,
      multipleStatements: true,
    });

    try {
      await adminConn.query(`DROP DATABASE IF EXISTS \`${TEST_DB}\`;`);
      await adminConn.query(
        `CREATE DATABASE \`${TEST_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;`,
      );
    } finally {
      await adminConn.end();
    }

    const setupConn = await mysql.createConnection({
      host: dbHost,
      port: dbPort,
      user: dbUser,
      password: dbPassword,
      database: TEST_DB,
      multipleStatements: true,
    });

    try {
      const migDir = path.resolve(process.cwd(), 'src/database/migrations');
      const migrationFiles = fs
        .readdirSync(migDir)
        .filter((f) => f.endsWith('.sql') && !f.endsWith('.rollback.sql'))
        .sort();

      for (const file of migrationFiles) {
        let sql = fs.readFileSync(path.join(migDir, file), 'utf8');
        sql = sql.replace(/USE\s+`?germination_chamber`?\s*;/gi, `USE \`${TEST_DB}\`;`);
        await setupConn.query(sql);
      }
    } finally {
      await setupConn.end();
    }

    // 2. Initialize real NestJS services against the isolated test database (MQTT offline / mocked publish)
    const testConfig = new ConfigService({
      DB_HOST: dbHost,
      DB_PORT: dbPort,
      DB_USERNAME: dbUser,
      DB_PASSWORD: dbPassword,
      DB_DATABASE: TEST_DB,
      MQTT_ENABLED: 'false',
    });

    databaseService = new DatabaseService(testConfig);
    await databaseService.onModuleInit();

    const health = await databaseService.checkHealth();
    expect(health.connected).toBe(true);
    expect(health.active_database).toBe(TEST_DB);

    mqttService = new MqttService(databaseService, testConfig);
    mockPublish = vi.fn().mockResolvedValue(true);
    vi.spyOn(mqttService, 'publish').mockImplementation(mockPublish);

    actuatorsService = new ActuatorsService(databaseService, mqttService);
    actuatorsService.onModuleInit();

    monitoringService = new MonitoringService(databaseService);
  });

  afterAll(async () => {
    if (databaseService) {
      await databaseService.onModuleDestroy();
    }
  });

  it('1. persists complete Migration 006 extended actuator feedback to MySQL and survives service restart', async () => {
    const dryRunTelemetry = JSON.stringify({
      schema_version: 2,
      slaveKey: 'slave1',
      timestamp: 5000,
      sensor: {
        temperature: 25.6,
        humidity: 79.1,
        light_lux: 318.25,
        soil_moisture_raw: 2410,
        soil_moisture_percent: null,
      },
      sensor_valid: { aht20: true, bh1750: true, soil_moisture: true },
      actuator: { led_heater: false, mist_maker: false, fan_speed: 0 },
      actuator_requested: { led_heater: true, mist_maker: true, fan_speed: 30 },
      controller: {
        mode: 'MIXED',
        state: 'HEATING',
        safety_override: false,
        physical_outputs_enabled: false,
        mist_cooldown_remaining_sec: 75,
        mist_on_elapsed_sec: 14,
        actuator_modes: {
          mist_maker: 'AUTO',
          led_heater: 'AUTO',
          fan: 'MANUAL',
        },
      },
    });

    const persisted = await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/data',
      dryRunTelemetry,
    );
    expect(persisted).toBe(true);

    // Direct SQL read-back verification
    const [fbRows] = await databaseService.query<any[]>(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      ['slave1'],
    );
    expect(fbRows).toHaveLength(1);
    const fb = fbRows[0];
    expect(fb.mist_maker_state).toBe(0);
    expect(fb.led_heater_state).toBe(0);
    expect(fb.fan_speed).toBe(0);
    expect(fb.controller_mode).toBe('MIXED');
    expect(fb.controller_state).toBe('HEATING');
    expect(fb.safety_override).toBe(0);
    expect(fb.physical_outputs_enabled).toBe(0);
    expect(fb.requested_led_heater).toBe(1);
    expect(fb.requested_mist_maker).toBe(1);
    expect(fb.requested_fan_speed).toBe(30);
    expect(fb.mist_cooldown_remaining_sec).toBe(75);
    expect(fb.mist_on_elapsed_sec).toBe(14);
    expect(fb.mist_maker_mode).toBe('AUTO');
    expect(fb.led_heater_mode).toBe('AUTO');
    expect(fb.fan_mode).toBe('MANUAL');

    // Duplicate QoS 1 redelivery of identical telemetry does not insert a second sensor_logs row
    const [[beforeCnt]] = await databaseService.query<any[]>(
      'SELECT COUNT(*) AS cnt FROM chamber_sensor_logs WHERE slave_key = ?',
      ['slave1'],
    );
    const dupPersisted = await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/data',
      dryRunTelemetry,
    );
    expect(dupPersisted).toBe(true);
    const [[afterCnt]] = await databaseService.query<any[]>(
      'SELECT COUNT(*) AS cnt FROM chamber_sensor_logs WHERE slave_key = ?',
      ['slave1'],
    );
    expect(Number(afterCnt.cnt)).toBe(Number(beforeCnt.cnt));

    // Simulate backend restart: brand-new MqttService (empty runtime cache) & ActuatorsService
    const restartConfig = new ConfigService({
      DB_HOST: dbHost,
      DB_PORT: dbPort,
      DB_USERNAME: dbUser,
      DB_PASSWORD: dbPassword,
      DB_DATABASE: TEST_DB,
      MQTT_ENABLED: 'false',
    });
    const freshMqtt = new MqttService(databaseService, restartConfig);
    expect(freshMqtt.getLatestRuntimeState('slave1')).toBeNull();

    const freshActuators = new ActuatorsService(databaseService, freshMqtt);
    const stateAfterRestart = await freshActuators.getActuators('slave1');

    expect(stateAfterRestart.feedback.physicalOutputsEnabled).toBe(false);
    expect(stateAfterRestart.feedback.ledHeaterState).toBe(false);
    expect(stateAfterRestart.feedback.mistMakerState).toBe(false);
    expect(stateAfterRestart.feedback.fanSpeed).toBe(0);
    expect(stateAfterRestart.feedback.requestedActuators).toEqual({
      ledHeater: true,
      mistMaker: true,
      fanSpeed: 30,
    });
    expect(stateAfterRestart.feedback.mistCooldownRemainingSec).toBe(75);
    expect(stateAfterRestart.feedback.mistOnElapsedSec).toBe(14);
    expect(stateAfterRestart.feedback.actuatorModes).toEqual({
      mistMaker: 'AUTO',
      ledHeater: 'AUTO',
      fan: 'MANUAL',
    });

    const latestTelemetry = await monitoringService.getLatestTelemetry('slave1');
    expect(latestTelemetry?.suhuAvg).toBe(25.6);
    expect(latestTelemetry?.lightLux).toBe(318.25);
    expect(latestTelemetry?.soilMoisturePercent).toBeNull();
  });

  it('2. preserves SQL NULL semantics for omitted/null fields and rejects invalid fan speed or invalid actuator mode', async () => {
    const nullableTelemetry = JSON.stringify({
      schema_version: 2,
      slaveKey: 'slave1',
      timestamp: 5020,
      sensor: {
        temperature: null,
        humidity: null,
        light_lux: null,
        soil_moisture_raw: null,
        soil_moisture_percent: null,
      },
      sensor_valid: { aht20: false, bh1750: false, soil_moisture: false },
      actuator: { led_heater: false, mist_maker: false, fan_speed: 30 },
      controller: {
        mode: 'AUTO',
        state: 'FAILSAFE',
        safety_override: true,
        physical_outputs_enabled: null,
      },
    });

    expect(
      await mqttService.handleIncomingMessage('GerminationChamber/slave1/data', nullableTelemetry),
    ).toBe(true);

    const [fbRows] = await databaseService.query<any[]>(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      ['slave1'],
    );
    const fb = fbRows[0];
    expect(fb.fan_speed).toBe(30);
    expect(fb.safety_override).toBe(1);
    expect(fb.physical_outputs_enabled).toBeNull();
    expect(fb.requested_led_heater).toBeNull();
    expect(fb.requested_mist_maker).toBeNull();
    expect(fb.requested_fan_speed).toBeNull();
    expect(fb.mist_cooldown_remaining_sec).toBeNull();
    expect(fb.mist_on_elapsed_sec).toBeNull();
    expect(fb.mist_maker_mode).toBeNull();
    expect(fb.led_heater_mode).toBeNull();
    expect(fb.fan_mode).toBeNull();

    const [sensorRows] = await databaseService.query<any[]>(
      'SELECT suhu1, kelembaban1, light_lux, soil_moisture_raw, soil_moisture_percent FROM chamber_sensor_logs WHERE slave_key = ? ORDER BY id DESC LIMIT 1',
      ['slave1'],
    );
    expect(sensorRows[0]).toEqual({
      suhu1: null,
      kelembaban1: null,
      light_lux: null,
      soil_moisture_raw: null,
      soil_moisture_percent: null,
    });

    // Reject invalid requested fan speed (> 100) and invalid actuator mode
    const badFanJson = JSON.stringify({
      schema_version: 2,
      slaveKey: 'slave1',
      timestamp: 5030,
      sensor: { temperature: 27, humidity: 80, light_lux: 10, soil_moisture_raw: 2000, soil_moisture_percent: null },
      actuator: { led_heater: false, mist_maker: false, fan_speed: 30 },
      actuator_requested: { led_heater: false, mist_maker: false, fan_speed: 140 },
    });
    expect(await mqttService.handleIncomingMessage('GerminationChamber/slave1/data', badFanJson)).toBe(false);

    const badModeJson = JSON.stringify({
      schema_version: 2,
      slaveKey: 'slave1',
      timestamp: 5035,
      sensor: { temperature: 27, humidity: 80, light_lux: 10, soil_moisture_raw: 2000, soil_moisture_percent: null },
      actuator: { led_heater: false, mist_maker: false, fan_speed: 30 },
      controller: {
        mode: 'MIXED',
        state: 'NORMAL',
        safety_override: false,
        actuator_modes: { mist_maker: 'AUTO', led_heater: 'INVALID', fan: 'MANUAL' },
      },
    });
    expect(await mqttService.handleIncomingMessage('GerminationChamber/slave1/data', badModeJson)).toBe(false);
  });

  it('3. persists command audit lifecycle (PENDING -> APPLIED), enforces duplicate command_id across restarts, and ignores duplicate ACKs', async () => {
    mockPublish.mockResolvedValue(true);

    // A. Switch fan to MANUAL -> creates PENDING audit row (never APPLIED merely on publish!)
    const modeRes = await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-mode-fan-1',
      actuator: 'fan',
      mode: 'manual',
    });
    expect(modeRes.published).toBe(true);
    expect(modeRes.commandStatus).toBe('PENDING');

    let logs = await actuatorsService.getCommandAuditLogs('slave1');
    const modeAuditBeforeAck = logs.find((l) => l.commandId === 'cmd-db-mode-fan-1');
    expect(modeAuditBeforeAck).toBeDefined();
    expect(modeAuditBeforeAck?.actionType).toBe('MODE_CHANGE');
    expect(modeAuditBeforeAck?.actuator).toBe('fan');
    expect(modeAuditBeforeAck?.requestedValue).toBe('MANUAL');
    expect(modeAuditBeforeAck?.status).toBe('PENDING');

    // Deliver MODE_ACK via MqttService -> transitions audit row to APPLIED
    await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/ack',
      JSON.stringify({
        slaveKey: 'slave1',
        type: 'MODE_ACK',
        actuator: 'fan',
        command_id: 'cmd-db-mode-fan-1',
        mode: 'MANUAL',
        version: modeRes.commands.modeVersion,
        accepted: true,
        persistedNvs: true,
      }),
    );

    logs = await actuatorsService.getCommandAuditLogs('slave1');
    const modeAuditAfterAck = logs.find((l) => l.commandId === 'cmd-db-mode-fan-1');
    expect(modeAuditAfterAck?.status).toBe('APPLIED');
    expect(modeAuditAfterAck?.errorReason).toBeNull();

    // B. Send manual fan command (fan=65%) -> PENDING -> COMMAND_ACK -> APPLIED
    const fanRes = await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-fan-65',
      actuator: 'fan',
      value: 65,
    });
    expect(fanRes.commandStatus).toBe('PENDING');

    const ackPayload = JSON.stringify({
      slaveKey: 'slave1',
      type: 'COMMAND_ACK',
      command_id: 'cmd-db-fan-65',
      accepted: true,
    });
    await mqttService.handleIncomingMessage('GerminationChamber/slave1/ack', ackPayload);
    // Repeated / duplicate COMMAND_ACK must not create duplicate audit records or alter status
    await mqttService.handleIncomingMessage('GerminationChamber/slave1/ack', ackPayload);

    const [[dupAuditCnt]] = await databaseService.query<any[]>(
      'SELECT COUNT(*) AS cnt, MAX(status) AS st FROM chamber_command_audit_logs WHERE slave_key = ? AND command_id = ?',
      ['slave1', 'cmd-db-fan-65'],
    );
    expect(Number(dupAuditCnt.cnt)).toBe(1);
    expect(dupAuditCnt.st).toBe('APPLIED');

    // C. Recreate ActuatorsService (simulate backend restart) -> duplicate command_id is still rejected via SQL!
    const restartedActuators = new ActuatorsService(databaseService, mqttService);
    await expect(
      restartedActuators.updateActuators('slave1', {
        command_id: 'cmd-db-fan-65',
        actuator: 'fan',
        value: 65,
      }),
    ).rejects.toThrow(BadRequestException);

    const [[afterRestartCnt]] = await databaseService.query<any[]>(
      'SELECT COUNT(*) AS cnt FROM chamber_command_audit_logs WHERE slave_key = ? AND command_id = ?',
      ['slave1', 'cmd-db-fan-65'],
    );
    expect(Number(afterRestartCnt.cnt)).toBe(1);
  });

  it('4. records REJECTED, FAILED, and TIMEOUT states accurately and prevents delayed ACK from corrupting newer commands', async () => {
    // A. Pre-publication rejection: mist_maker is still in AUTO mode -> recorded as REJECTED
    await expect(
      actuatorsService.updateActuators('slave1', {
        command_id: 'cmd-db-auto-rejected',
        actuator: 'mist_maker',
        value: true,
      }),
    ).rejects.toThrow(BadRequestException);

    let logs = await actuatorsService.getCommandAuditLogs('slave1');
    const preRej = logs.find((l) => l.commandId === 'cmd-db-auto-rejected');
    expect(preRej?.status).toBe('REJECTED');
    expect(preRej?.errorReason).toMatch(/AUTO/);

    // B. ESP32 COMMAND_ACK rejection -> recorded as REJECTED
    mockPublish.mockResolvedValueOnce(true);
    await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-esp-rejected',
      actuator: 'fan',
      value: 20,
    });
    await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/ack',
      JSON.stringify({
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: 'cmd-db-esp-rejected',
        accepted: false,
        errorReason: 'Safety override: Overtemperature aktif, Fan tidak boleh di bawah 100%',
      }),
    );

    logs = await actuatorsService.getCommandAuditLogs('slave1');
    const espRej = logs.find((l) => l.commandId === 'cmd-db-esp-rejected');
    expect(espRej?.status).toBe('REJECTED');
    expect(espRej?.errorReason).toContain('Overtemperature aktif');

    // C. Broker publish failure -> recorded as FAILED (not PENDING or APPLIED)
    mockPublish.mockResolvedValueOnce(false);
    const failRes = await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-pub-failed',
      actuator: 'fan',
      value: 50,
    });
    expect(failRes.published).toBe(false);
    expect(failRes.commandStatus).toBe('FAILED');

    logs = await actuatorsService.getCommandAuditLogs('slave1');
    const pubFail = logs.find((l) => l.commandId === 'cmd-db-pub-failed');
    expect(pubFail?.status).toBe('FAILED');
    expect(pubFail?.errorReason).toContain('Gagal mempublikasikan');

    // D. Timeout & Delayed ACK protection
    actuatorsService.setAckTimeoutMs(50);
    mockPublish.mockResolvedValue(true);

    await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-timeout-old',
      actuator: 'fan',
      value: 40,
    });

    await new Promise((r) => setTimeout(r, 80));

    // Reconcile via getActuators -> transitions cmd-db-timeout-old to TIMEOUT in SQL
    const stateAfterTimeout = await actuatorsService.getActuators('slave1');
    expect(stateAfterTimeout.commands.lastCommandStatus).toBe('TIMEOUT');

    // Restore normal timeout and issue a newer command (cmd-db-newest, fan=85)
    actuatorsService.setAckTimeoutMs(10000);
    await actuatorsService.updateActuators('slave1', {
      command_id: 'cmd-db-newest',
      actuator: 'fan',
      value: 85,
    });

    // Delayed ACK arrives for the timed-out command -> must NOT corrupt cmd-db-newest or overwrite TIMEOUT
    await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/ack',
      JSON.stringify({
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: 'cmd-db-timeout-old',
        accepted: true,
      }),
    );

    const currentActuators = await actuatorsService.getActuators('slave1');
    expect(currentActuators.commands.lastCommandId).toBe('cmd-db-newest');
    expect(currentActuators.commands.lastCommandStatus).toBe('PENDING');
    expect(currentActuators.commands.fanSpeed).toBe(85);

    logs = await actuatorsService.getCommandAuditLogs('slave1');
    expect(logs.find((l) => l.commandId === 'cmd-db-timeout-old')?.status).toBe('TIMEOUT');
    expect(logs.find((l) => l.commandId === 'cmd-db-newest')?.status).toBe('PENDING');
  });

  it('5. rolls back MySQL transaction cleanly and releases connection when a related audit write fails', async () => {
    const [[beforeRow]] = await databaseService.query<any[]>(
      'SELECT fan_speed FROM chamber_actuator_commands WHERE slave_key = ?',
      ['slave1'],
    );
    expect(Number(beforeRow.fan_speed)).toBe(85);

    await expect(
      databaseService.withTransaction(async (conn) => {
        await conn.query(
          'UPDATE chamber_actuator_commands SET fan_speed = 99 WHERE slave_key = ?',
          ['slave1'],
        );
        // Force FK constraint violation on related audit insert -> must trigger full ROLLBACK
        await conn.query(
          `INSERT INTO chamber_command_audit_logs (
            slave_key, command_id, action_type, actuator, requested_value, status
          ) VALUES ('nonexistent_slave', 'cmd-rollback', 'MANUAL_COMMAND', 'fan', '99', 'PENDING')`,
        );
      }),
    ).rejects.toThrow();

    const [[afterRow]] = await databaseService.query<any[]>(
      'SELECT fan_speed FROM chamber_actuator_commands WHERE slave_key = ?',
      ['slave1'],
    );
    expect(Number(afterRow.fan_speed)).toBe(85);

    const health = await databaseService.checkHealth();
    expect(health.connected).toBe(true);
  });

  it('6. enforces 39-char command_id contract and preserves NULL vs 0 plus light_lux & soil_moisture_raw in real MySQL downsampled history', async () => {
    const monitoringService = new MonitoringService(databaseService);

    // A. 40-char command_id rejected before SQL write; 39-char command_id succeeds end-to-end
    const cid39 = 'cmd-mysql-12345678901234567890123456789';
    const cid40 = 'cmd-mysql-123456789012345678901234567890';
    expect(cid39).toHaveLength(39);
    expect(cid40).toHaveLength(40);

    await expect(
      actuatorsService.updateActuators('slave1', {
        command_id: cid40,
        actuator: 'fan',
        value: 35,
      }),
    ).rejects.toThrow(BadRequestException);

    mockPublish.mockResolvedValueOnce(true);
    const ok39 = await actuatorsService.updateActuators('slave1', {
      command_id: cid39,
      actuator: 'fan',
      value: 35,
    });
    expect(ok39.commandId).toBe(cid39);
    expect(ok39.commandStatus).toBe('PENDING');

    await mqttService.handleIncomingMessage(
      'GerminationChamber/slave1/ack',
      JSON.stringify({
        slaveKey: 'slave1',
        type: 'COMMAND_ACK',
        command_id: cid39,
        accepted: true,
      }),
    );
    const auditLogs = await actuatorsService.getCommandAuditLogs('slave1');
    expect(auditLogs.find((l) => l.commandId === cid39)?.status).toBe('APPLIED');

    // B. Real MySQL downsampled history: Bucket 1 = all NULL sensors; Bucket 2 = genuine 0.0 temp/RH/lux + raw soil ADC
    await databaseService.query('DELETE FROM chamber_sensor_logs WHERE slave_key = ?', ['slave1']);

    const nowSec = Math.floor(Date.now() / 1000);
    const bucket1Date = new Date((Math.floor((nowSec - 180) / 60) * 60 + 10) * 1000);
    const bucket2Date = new Date((Math.floor((nowSec - 60) / 60) * 60 + 10) * 1000);

    await databaseService.query(
      `INSERT INTO chamber_sensor_logs (
         slave_key, suhu1, suhu_avg, kelembaban1, kelembaban_avg,
         cahaya_raw_clear, light_lux, soil_moisture_raw, soil_moisture_percent,
         aht20_valid, bh1750_valid, soil_valid, schema_version, recorded_at
       ) VALUES
       (?, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, 0, 0, 2, ?),
       (?, 0.0, 0.0, 0.0, 0.0, 0, 0.00, 2387, NULL, 1, 1, 1, 2, ?)`,
      ['slave1', bucket1Date, 'slave1', bucket2Date],
    );

    const history = await monitoringService.getTelemetryHistory('slave1', '1h');
    expect(history.count).toBe(2);

    // Bucket 1: NULL stays null (never converted to 0)
    expect(history.data[0].suhuAvg).toBeNull();
    expect(history.data[0].kelembabanAvg).toBeNull();
    expect(history.data[0].lightLux).toBeNull();
    expect(history.data[0].cahayaRawClear).toBeNull();
    expect(history.data[0].soilMoistureRaw).toBeNull();

    // Bucket 2: legitimate numeric 0 stays 0, and raw soil ADC is preserved
    expect(history.data[1].suhuAvg).toBe(0);
    expect(history.data[1].kelembabanAvg).toBe(0);
    expect(history.data[1].lightLux).toBe(0);
    expect(history.data[1].cahayaRawClear).toBe(0);
    expect(history.data[1].soilMoistureRaw).toBe(2387);

    const latest = await monitoringService.getLatestTelemetry('slave1');
    expect(latest?.suhuAvg).toBe(0);
    expect(latest?.kelembabanAvg).toBe(0);
    expect(latest?.lightLux).toBe(0);
    expect(latest?.soilMoistureRaw).toBe(2387);
    expect(latest?.soilMoisturePercent).toBeNull();
  });
});
