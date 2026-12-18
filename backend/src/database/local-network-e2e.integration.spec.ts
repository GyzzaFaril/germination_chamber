import { type ChildProcess, execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { type INestApplication } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Test } from '@nestjs/testing';
import dotenv from 'dotenv';
import mqtt, { type MqttClient } from 'mqtt';
import mysql from 'mysql2/promise';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { AppModule } from '../app.module.js';
import { ApiKeyGuard } from '../common/api-key.guard.js';
import { validateOperationalEnvironment } from '../common/env.validation.js';
import { MqttService } from '../mqtt/mqtt.service.js';

dotenv.config({ path: path.resolve(process.cwd(), '.env') });

const LIVE_DB = process.env.DB_DATABASE || 'germination_chamber';
const E2E_DB = 'germination_chamber_test_local_e2e';
if (E2E_DB === LIVE_DB) {
  throw new Error('SAFETY ABORT: E2E database must never match operational database');
}

const MOSQUITTO_EXE = 'C:\\Program Files\\mosquitto\\mosquitto.exe';
const MOSQUITTO_PASSWD_EXE = 'C:\\Program Files\\mosquitto\\mosquitto_passwd.exe';
const hasMosquittoBinaries =
  fs.existsSync(MOSQUITTO_EXE) && fs.existsSync(MOSQUITTO_PASSWD_EXE);

function sleep(ms: number): Promise<void> {
  return new Promise((r) => setTimeout(r, ms));
}

async function waitForCondition(
  predicate: () => Promise<boolean> | boolean,
  timeoutMs = 8000,
  intervalMs = 100,
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await predicate()) return;
    await sleep(intervalMs);
  }
  throw new Error(`Condition not met within ${timeoutMs}ms`);
}

describe.skipIf(!hasMosquittoBinaries)(
  'Phase 7 — Live Local Mosquitto 2.x + Loopback NestJS + Isolated MySQL End-to-End Integration',
  () => {
    const mosqPort = 18891;
    const backendMqttUser = 'gc_nestjs_backend';
    const backendMqttPass = 'E2eBackendMqttPass_2026!';
    const espMqttUser = 'gc_esp32_slave1';
    const espMqttPass = 'E2eEsp32MqttPass_2026!';
    const testApiKey = 'e2e-local-operator-api-key-2026';

    let tmpDir: string;
    let confFile: string;
    let mosqProc: ChildProcess | null = null;
    let app: INestApplication | null = null;
    let baseUrl = '';
    let adminDbConfig: { host: string; port: number; user: string; password: string };
    let prevEnvSnapshot: Record<string, string | undefined> = {};

    function startMosquittoProcess(): ChildProcess {
      const proc = spawn(MOSQUITTO_EXE, ['-c', confFile], {
        stdio: 'ignore',
        windowsHide: true,
      });
      return proc;
    }

    async function stopMosquittoProcess(): Promise<void> {
      if (mosqProc && !mosqProc.killed && mosqProc.exitCode === null) {
        mosqProc.kill();
        await sleep(350);
      }
      mosqProc = null;
    }

    beforeAll(async () => {
      // 1. Provision isolated MySQL database with Migrations 001..006
      adminDbConfig = {
        host: process.env.DB_HOST || '127.0.0.1',
        port: Number(process.env.DB_PORT || 3306),
        user:
          process.env.DB_TEST_ADMIN_USERNAME ||
          process.env.DB_USERNAME ||
          'root',
        password:
          process.env.DB_TEST_ADMIN_PASSWORD || process.env.DB_PASSWORD || '',
      };

      const adminConn = await mysql.createConnection({
        ...adminDbConfig,
        multipleStatements: true,
      });
      try {
        await adminConn.query(`DROP DATABASE IF EXISTS \`${E2E_DB}\`;`);
        await adminConn.query(
          `CREATE DATABASE \`${E2E_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;`,
        );
        await adminConn.changeUser({ database: E2E_DB });

        const migDir = path.resolve(process.cwd(), 'src/database/migrations');
        const migFiles = fs
          .readdirSync(migDir)
          .filter((f) => f.endsWith('.sql') && !f.endsWith('.rollback.sql'))
          .sort();
        for (const f of migFiles) {
          await adminConn.query(fs.readFileSync(path.join(migDir, f), 'utf8'));
        }
      } finally {
        await adminConn.end();
      }

      // 2. Provision user-space Mosquitto 2.1.2 with actual deploy/mosquitto/acl.conf
      tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'gc_local_e2e_'));
      fs.mkdirSync(path.join(tmpDir, 'data'), { recursive: true });
      const pwFile = path.join(tmpDir, 'mosquitto.passwd');
      confFile = path.join(tmpDir, 'mosquitto.e2e.conf');
      const aclFile = path.resolve(process.cwd(), '../deploy/mosquitto/acl.conf');

      execFileSync(MOSQUITTO_PASSWD_EXE, ['-b', '-c', pwFile, backendMqttUser, backendMqttPass]);
      execFileSync(MOSQUITTO_PASSWD_EXE, ['-b', pwFile, espMqttUser, espMqttPass]);

      const confBody = [
        'per_listener_settings false',
        'allow_anonymous false',
        `password_file ${pwFile.replace(/\\/g, '/')}`,
        `acl_file ${aclFile.replace(/\\/g, '/')}`,
        `listener ${mosqPort} 0.0.0.0`,
        'protocol mqtt',
        'max_packet_size 4096',
        'max_keepalive 120',
        'persistence true',
        `persistence_location ${path.join(tmpDir, 'data').replace(/\\/g, '/')}/`,
      ].join('\n');
      fs.writeFileSync(confFile, confBody, 'ascii');

      mosqProc = startMosquittoProcess();
      await sleep(600);

      // 3. Boot full NestJS AppModule bound strictly to loopback 127.0.0.1
      const envOverrides: Record<string, string> = {
        HOST: '127.0.0.1',
        PORT: '0',
        API_KEY: testApiKey,
        DB_HOST: adminDbConfig.host,
        DB_PORT: String(adminDbConfig.port),
        DB_USERNAME: adminDbConfig.user,
        DB_PASSWORD: adminDbConfig.password,
        DB_DATABASE: E2E_DB,
        MQTT_ENABLED: 'true',
        MQTT_BROKER_PROTOCOL: 'mqtt',
        MQTT_BROKER_HOST: '127.0.0.1',
        MQTT_BROKER_PORT: String(mosqPort),
        MQTT_CLIENT_ID: 'gc-e2e-backend',
        MQTT_USERNAME: backendMqttUser,
        MQTT_PASSWORD: backendMqttPass,
        MQTT_TOPIC_TELEMETRY: 'GerminationChamber/+/data',
      };

      // Validate operational env contract (using 'gc_backend' check separately when admin user is root)
      validateOperationalEnvironment({
        ...envOverrides,
        PORT: '3000',
        DB_USERNAME: 'gc_backend',
      });

      prevEnvSnapshot = {};
      for (const k of Object.keys(envOverrides)) {
        prevEnvSnapshot[k] = process.env[k];
        process.env[k] = envOverrides[k];
      }

      const moduleRef = await Test.createTestingModule({
        imports: [AppModule],
      })
        .overrideProvider(ConfigService)
        .useValue(new ConfigService(envOverrides))
        .compile();

      app = moduleRef.createNestApplication();
      app.useGlobalGuards(new ApiKeyGuard());
      await app.init();
      await app.listen(0, '127.0.0.1');

      const httpServer = app.getHttpServer();
      const addr = httpServer.address();
      expect(addr.address).toBe('127.0.0.1'); // Loopback-only REST binding verified!
      baseUrl = `http://127.0.0.1:${addr.port}/api`;

      const mqttSvc = app.get(MqttService);
      await waitForCondition(() => mqttSvc.isConnected(), 8000);
    }, 60000);

    afterAll(async () => {
      try {
        if (app) {
          try {
            app.get(MqttService).disconnectBroker();
          } catch {
            // ignore if MqttService was not resolved
          }
          try {
            app.getHttpServer()?.closeAllConnections?.();
          } catch {
            // ignore
          }
          await app.close();
          app = null;
        }
      } finally {
        await stopMosquittoProcess();
        if (tmpDir && fs.existsSync(tmpDir)) {
          fs.rmSync(tmpDir, { recursive: true, force: true });
        }
        for (const [k, v] of Object.entries(prevEnvSnapshot)) {
          if (v === undefined) delete process.env[k];
          else process.env[k] = v;
        }
        if (adminDbConfig) {
          const cleanupConn = await mysql.createConnection(adminDbConfig);
          try {
            await cleanupConn.query(`DROP DATABASE IF EXISTS \`${E2E_DB}\`;`);
          } finally {
            await cleanupConn.end();
          }
        }
      }
    }, 30000);

    function connectMqttOnce(opts: mqtt.IClientOptions): Promise<MqttClient> {
      return new Promise((resolve, reject) => {
        const c = mqtt.connect(`mqtt://127.0.0.1:${mosqPort}`, {
          ...opts,
          reconnectPeriod: 0,
          connectTimeout: 3000,
        });
        c.once('connect', () => resolve(c));
        c.once('error', (err) => {
          c.end(true);
          reject(err);
        });
      });
    }

    it('1. rejects anonymous MQTT, wrong MQTT credentials, and unauthenticated/wrong-key REST mutations', async () => {
      // Anonymous MQTT -> rejected
      await expect(connectMqttOnce({ clientId: 'e2e-anon' })).rejects.toThrow(
        /Not authorized/i,
      );

      // Wrong MQTT password -> rejected
      await expect(
        connectMqttOnce({
          clientId: 'e2e-bad-pw',
          username: espMqttUser,
          password: 'wrong-password',
        }),
      ).rejects.toThrow(/Not authorized/i);

      // REST POST without x-api-key -> 401
      const noKeyRes = await fetch(`${baseUrl}/chambers/slave1/actuators`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ actuator: 'fan', mode: 'manual' }),
      });
      expect(noKeyRes.status).toBe(401);

      // REST PATCH with wrong x-api-key -> 401
      const badKeyRes = await fetch(`${baseUrl}/chambers/slave1/setpoints`, {
        method: 'PATCH',
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': 'invalid-operator-key',
        },
        body: JSON.stringify({ tempSetpoint: 27.5 }),
      });
      expect(badKeyRes.status).toBe(401);
    });

    it('2. executes full telemetry + NULL preservation + authenticated command -> MQTT -> ESP32 -> ACK -> REST round-trip', async () => {
      const espClient = await connectMqttOnce({
        clientId: 'ESP32_Germination_E2E1',
        username: espMqttUser,
        password: espMqttPass,
        protocolVersion: 5,
      });

      const receivedCommands: Array<{ topic: string; body: any }> = [];
      espClient.on('message', (topic, payload) => {
        const parsed = JSON.parse(payload.toString());
        receivedCommands.push({ topic, body: parsed });

        // Simulate ESP32 Dry-Run ACK responses automatically
        if (topic === 'GerminationChamber/slave1/mode') {
          espClient.publish(
            'GerminationChamber/slave1/ack',
            JSON.stringify({
              slaveKey: 'slave1',
              type: 'MODE_ACK',
              actuator: parsed.actuator ?? 'all',
              mode: parsed.mode,
              version: parsed.version,
              command_id: parsed.command_id,
              accepted: true,
              persistedNvs: true,
              physical_outputs_enabled: false,
              dry_run: true,
              timestamp: 101,
            }),
          );
        } else if (topic === 'GerminationChamber/slave1/control') {
          espClient.publish(
            'GerminationChamber/slave1/ack',
            JSON.stringify({
              slaveKey: 'slave1',
              type: 'COMMAND_ACK',
              command_id: parsed.command_id,
              accepted: true,
              physical_outputs_enabled: false,
              dry_run: true,
              timestamp: 102,
            }),
          );
        }
      });

      try {
        await new Promise<void>((res, rej) =>
          espClient.subscribe(
            [
              'GerminationChamber/slave1/control',
              'GerminationChamber/slave1/setpoint',
              'GerminationChamber/slave1/mode',
            ],
            { qos: 1 },
            (err) => (err ? rej(err) : res()),
          ),
        );

        // Verify ACL blocks ESP32 from publishing /control or slave2/data
        await expect(
          new Promise((res, rej) =>
            espClient.publish(
              'GerminationChamber/slave1/control',
              '{"forged":true}',
              { qos: 1 },
              (err) => (err ? rej(err) : res(true)),
            ),
          ),
        ).rejects.toThrow();

        // A. ESP32 publishes dry-run v2 telemetry with NULL temperature (AHT20 fault) + valid 0.00 lux + raw soil ADC
        const telemetryPayload = {
          schema_version: 2,
          slaveKey: 'slave1',
          timestamp: 9001,
          sensor: {
            temperature: null,
            humidity: null,
            light_lux: 0.0,
            soil_moisture_raw: 2412,
            soil_moisture_percent: null,
          },
          sensor_valid: {
            aht20: false,
            bh1750: true,
            soil_moisture: true,
          },
          actuator: {
            led_heater: false,
            mist_maker: false,
            fan_speed: 0,
          },
          actuator_requested: {
            led_heater: false,
            mist_maker: false,
            fan_speed: 30,
          },
          controller: {
            mode: 'MANUAL',
            state: 'FAILSAFE',
            safety_override: true,
            physical_outputs_enabled: false,
            mist_cooldown_remaining_sec: 45,
            mist_on_elapsed_sec: 0,
            actuator_modes: {
              mist_maker: 'AUTO',
              led_heater: 'AUTO',
              fan: 'MANUAL',
            },
          },
        };

        espClient.publish(
          'GerminationChamber/slave1/data',
          JSON.stringify(telemetryPayload),
        );

        // Wait for NestJS to persist into MySQL and serve via REST
        await waitForCondition(async () => {
          const r = await fetch(`${baseUrl}/chambers/slave1/telemetry/latest`);
          if (r.status !== 200) return false;
          const text = await r.text();
          return text !== '' && text !== 'null';
        }, 6000);

        const latestRes = await fetch(`${baseUrl}/chambers/slave1/telemetry/latest`);
        const latestJson: any = await latestRes.json();
        expect(latestJson.suhuAvg).toBeNull(); // NULL preserved (NOT converted to 0!)
        expect(latestJson.kelembabanAvg).toBeNull();
        expect(latestJson.lightLux).toBe(0); // Genuine numeric 0 preserved!
        expect(latestJson.soilMoistureRaw).toBe(2412);
        expect(latestJson.soilMoisturePercent).toBeNull();

        // Check extended actuator feedback via REST
        const actGet1 = await (
          await fetch(`${baseUrl}/chambers/slave1/actuators`)
        ).json();
        expect(actGet1.feedback.physicalOutputsEnabled).toBe(false);
        expect(actGet1.feedback.fanSpeed).toBe(0);
        expect(actGet1.feedback.requestedActuators).toEqual({
          ledHeater: false,
          mistMaker: false,
          fanSpeed: 30,
        });
        expect(actGet1.feedback.actuatorModes).toEqual({
          mistMaker: 'AUTO',
          ledHeater: 'AUTO',
          fan: 'MANUAL',
        });

        // B. Authenticated mode switch (fan -> MANUAL) + manual fan command (55%) -> ESP32 ACK -> APPLIED via REST
        const modePostRes = await fetch(`${baseUrl}/chambers/slave1/actuators`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': testApiKey,
          },
          body: JSON.stringify({
            command_id: 'cmd-e2e-fan-mode-1',
            actuator: 'fan',
            mode: 'manual',
          }),
        });
        expect(modePostRes.status).toBe(200);

        await waitForCondition(async () => {
          const j: any = await (
            await fetch(`${baseUrl}/chambers/slave1/actuators`)
          ).json();
          return (
            j.commands.modeSyncStatus === 'IN_SYNC' &&
            j.commands.lastCommandId === 'cmd-e2e-fan-mode-1' &&
            j.commands.lastCommandStatus === 'APPLIED'
          );
        }, 6000);

        const cmdPostRes = await fetch(`${baseUrl}/chambers/slave1/actuators`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': testApiKey,
          },
          body: JSON.stringify({
            command_id: 'cmd-e2e-fan-55',
            actuator: 'fan',
            value: 55,
          }),
        });
        expect(cmdPostRes.status).toBe(200);

        await waitForCondition(async () => {
          const j: any = await (
            await fetch(`${baseUrl}/chambers/slave1/actuators`)
          ).json();
          return (
            j.commands.lastCommandId === 'cmd-e2e-fan-55' &&
            j.commands.lastCommandStatus === 'APPLIED'
          );
        }, 6000);

        expect(
          receivedCommands.some(
            (c) =>
              c.topic === 'GerminationChamber/slave1/control' &&
              c.body.command_id === 'cmd-e2e-fan-55' &&
              c.body.value === 55,
          ),
        ).toBe(true);
      } finally {
        espClient.end(true);
      }
    }, 15000);

    it('3. handles Mosquitto broker stop gracefully (recording FAILED) and recovers automatically when Mosquitto restarts', async () => {
      const mqttSvc = app!.get(MqttService);

      // Stop Mosquitto
      await stopMosquittoProcess();
      await waitForCondition(() => !mqttSvc.isConnected(), 6000);

      // Command issued while broker is down -> NestJS stays up and records published: false, commandStatus: FAILED
      const downRes = await fetch(`${baseUrl}/chambers/slave1/actuators`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': testApiKey,
        },
        body: JSON.stringify({
          command_id: 'cmd-e2e-broker-down',
          actuator: 'fan',
          value: 40,
        }),
      });
      expect(downRes.status).toBe(200);
      const downJson: any = await downRes.json();
      expect(downJson.published).toBe(false);
      expect(downJson.commandStatus).toBe('FAILED');

      // Restart Mosquitto on the same port -> NestJS reconnectPeriod (5000ms) automatically reconnects
      mosqProc = startMosquittoProcess();
      await waitForCondition(() => mqttSvc.isConnected(), 10000);
      expect(mqttSvc.isConnected()).toBe(true);
    }, 20000);
  },
);
