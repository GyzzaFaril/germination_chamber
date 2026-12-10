import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import mqtt, { type MqttClient } from 'mqtt';
import type { RowDataPacket } from 'mysql2/promise';
import { DatabaseService } from '../database/database.service.js';
import {
  type ValidatedActuatorModes,
  type ValidatedRequestedActuators,
  type ValidatedTelemetry,
  validateTelemetryPayload,
} from './dto/telemetry-payload.dto.js';

export interface ChamberRuntimeTelemetryState {
  physicalOutputsEnabled: boolean | null;
  actuatorRequested: ValidatedRequestedActuators | null;
  mistCooldownRemainingSec: number | null;
  mistOnElapsedSec: number | null;
  actuatorModes: ValidatedActuatorModes | null;
  updatedAt: string;
}

interface ChamberRow extends RowDataPacket {
  slave_key: string;
  is_active: number;
}

@Injectable()
export class MqttService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(MqttService.name);
  private client?: MqttClient;
  private messageHandlerRegistered = false;
  private readonly v2ActiveChambers = new Set<string>();
  private readonly runtimeTelemetryState = new Map<string, ChamberRuntimeTelemetryState>();
  private readonly lastPersistedTelemetrySignature = new Map<
    string,
    { signature: string; persistedAtMs: number }
  >();
  private static readonly TELEMETRY_DEDUP_WINDOW_MS = 15000;

  isV2ActiveChamber(slaveKey: string): boolean {
    return this.v2ActiveChambers.has(slaveKey);
  }

  getLatestRuntimeState(slaveKey: string): ChamberRuntimeTelemetryState | null {
    return this.runtimeTelemetryState.get(slaveKey) ?? null;
  }

  constructor(
    private readonly databaseService: DatabaseService,
    private readonly configService: ConfigService,
  ) { }

  onModuleInit(): void {
    const isEnabled = this.configService.get<string>('MQTT_ENABLED', 'true') !== 'false';
    if (!isEnabled) {
      this.logger.log('MQTT subscriber dinonaktifkan melalui konfigurasi (MQTT_ENABLED=false).');
      return;
    }

    this.connectBroker();
  }

  onModuleDestroy(): void {
    this.disconnectBroker();
  }

  /**
   * Menghubungkan client MQTT ke broker yang dikonfigurasi
   */
  connectBroker(customClient?: MqttClient): void {
    if (customClient) {
      this.client = customClient;
      this.registerListeners();
      return;
    }

    const host = (this.configService.get<string>('MQTT_BROKER_HOST') ?? '').trim();
    const port = Number(this.configService.get<number>('MQTT_BROKER_PORT', 1883));
    const protocol = (this.configService.get<string>('MQTT_BROKER_PROTOCOL', 'mqtt') || 'mqtt') as 'mqtt' | 'tcp' | 'ws' | 'wss';
    const baseClientId = this.configService.get<string>('MQTT_CLIENT_ID', 'germination-chamber-backend');
    const username = this.configService.get<string>('MQTT_USERNAME')?.trim();
    const password = this.configService.get<string>('MQTT_PASSWORD')?.trim();

    if (!host) {
      this.logger.error(
        'Konfigurasi MQTT_BROKER_HOST wajib disetel (misal 127.0.0.1 untuk Mosquitto lokal). Fallback ke broker publik telah dihapus.',
      );
      return;
    }

    if (/hivemq\.com|mosquitto\.org|emqx\.io/i.test(host)) {
      this.logger.error(
        `Broker MQTT publik ('${host}') dilarang pada arsitektur deployment lokal.`,
      );
      return;
    }

    if (process.env.NODE_ENV !== 'test' && (!username || !password)) {
      this.logger.error(
        'MQTT_USERNAME dan MQTT_PASSWORD wajib disetel pada mode operasional (akses MQTT anonim dinonaktifkan).',
      );
      return;
    }

    const randomSuffix = Math.random().toString(16).substring(2, 8);
    const clientId = `${baseClientId}-${randomSuffix}`;

    const brokerUrl = `${protocol}://${host}:${port}`;

    try {
      this.logger.log(`Menghubungkan ke MQTT Broker [${brokerUrl}] dengan Client ID: ${clientId}`);

      this.client = mqtt.connect(brokerUrl, {
        clientId,
        username: username || undefined,
        password: password || undefined,
        clean: true,
        reconnectPeriod: 5000,
        connectTimeout: 10000,
      });

      this.registerListeners();
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`Gagal menginisialisasi koneksi MQTT: ${msg}`);
    }
  }

  /**
   * Memutuskan koneksi MQTT broker secara aman
   */
  disconnectBroker(): void {
    if (this.client) {
      this.client.removeAllListeners();
      this.messageHandlerRegistered = false;
      this.client.end(true);
      this.client = undefined;
      this.logger.log('Koneksi MQTT subscriber ditutup dengan aman.');
    }
  }

  /**
   * Mengecek status keterhubungan client MQTT ke broker
   */
  isConnected(): boolean {
    return Boolean(this.client && this.client.connected);
  }

  private readonly ackHandlers = new Map<
    string,
    (slaveKey: string, payload: any) => Promise<void> | void
  >();

  /**
   * Mendaftarkan handler untuk pesan ACK berdasarkan field 'type'
   */
  registerAckHandler(
    type: string,
    handler: (slaveKey: string, payload: any) => Promise<void> | void,
  ): void {
    this.ackHandlers.set(type, handler);
  }

  /**
   * Mempublikasikan pesan ke topik MQTT secara aman dengan batas waktu (timeout)
   * @param topic Topik tujuan
   * @param payload Pesan string atau Buffer
   * @param qos Quality of Service (default 1)
   * @param timeoutMs Batas waktu tunggu pengiriman (default 5000 ms)
   * @param retain Flag retain broker (default false)
   */
  async publish(
    topic: string,
    payload: string | Buffer,
    qos: 0 | 1 | 2 = 1,
    timeoutMs = 5000,
    retain = false,
  ): Promise<boolean> {
    if (!this.client || !this.client.connected) {
      this.logger.warn(
        `Gagal mempublikasikan ke [${topic}]: MQTT client tidak terhubung ke broker.`,
      );
      return false;
    }

    return new Promise<boolean>((resolve) => {
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          this.logger.warn(
            `Batas waktu pengiriman (${timeoutMs} ms) tercapai untuk topik [${topic}].`,
          );
          resolve(false);
        }
      }, timeoutMs);

      this.client!.publish(topic, payload, { qos, retain }, (err) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          if (err) {
            this.logger.error(
              `Kesalahan saat mempublikasikan ke [${topic}]: ${err.message}`,
            );
            resolve(false);
          } else {
            this.logger.log(`Berhasil mempublikasikan pesan ke [${topic}]`);
            resolve(true);
          }
        }
      });
    });
  }

  /**
   * Mendaftarkan listener event MQTT (hanya sekali untuk mencegah handler ganda)
   */
  private registerListeners(): void {
    if (!this.client || this.messageHandlerRegistered) {
      return;
    }

    const telemetryTopic = this.configService.get<string>(
      'MQTT_TOPIC_TELEMETRY',
      'GerminationChamber/+/data',
    );
    const ackTopic = 'GerminationChamber/+/ack';

    this.client.on('connect', () => {
      this.logger.log(`Terhubung ke broker MQTT. Mendaftar langganan: ${telemetryTopic}, ${ackTopic}`);
      this.client?.subscribe(telemetryTopic, { qos: 1 }, (err) => {
        if (err) {
          this.logger.error(`Gagal subscribe topik '${telemetryTopic}': ${err.message}`);
        } else {
          this.logger.log(`Berhasil subscribe ke topik telemetri: '${telemetryTopic}'`);
        }
      });
      this.client?.subscribe(ackTopic, { qos: 1 }, (err) => {
        if (err) {
          this.logger.error(`Gagal subscribe topik '${ackTopic}': ${err.message}`);
        } else {
          this.logger.log(`Berhasil subscribe ke topik ACK: '${ackTopic}'`);
        }
      });
    });

    this.client.on('reconnect', () => {
      this.logger.debug('Menghubungkan ulang ke broker MQTT...');
    });

    this.client.on('close', () => {
      this.logger.debug('Koneksi broker MQTT terputus (close).');
    });

    this.client.on('offline', () => {
      this.logger.warn('Broker MQTT offline.');
    });

    this.client.on('error', (err) => {
      this.logger.error(`Kesalahan koneksi MQTT: ${err.message}`);
    });

    this.client.on('message', (topic: string, payload: Buffer) => {
      this.handleIncomingMessage(topic, payload).catch((err: unknown) => {
        const msg = err instanceof Error ? err.message : String(err);
        this.logger.error(`Kesalahan penanganan pesan MQTT pada [${topic}]: ${msg}`);
      });
    });

    this.messageHandlerRegistered = true;
  }

  /**
   * Memproses pesan masuk dari topik MQTT (telemetri atau ACK)
   */
  async handleIncomingMessage(
    topic: string,
    payload: Buffer | string,
  ): Promise<boolean> {
    const trimmedTopic = topic.trim();

    // 1. Ekstrak dan tangani pesan ACK: GerminationChamber/{slaveKey}/ack
    const ackPattern = /^GerminationChamber\/(slave[1-9]\d*)\/ack$/;
    const ackMatch = ackPattern.exec(trimmedTopic);
    if (ackMatch) {
      const ackSlaveKey = ackMatch[1];
      return this.handleIncomingAck(ackSlaveKey, payload);
    }

    // 2. Ekstrak dan validasi topik telemetri (DEF-01: tolak topik legacy mygerminationchamber/*)
    if (trimmedTopic.toLowerCase().startsWith('mygerminationchamber/')) {
      this.logger.warn(
        `[DEF-01] Mengabaikan topik legacy '${trimmedTopic}' agar tidak mencemari telemetri chamber v2.`,
      );
      return false;
    }

    const topicPattern = /^GerminationChamber\/(slave[1-9]\d*)\/data$/;
    const match = topicPattern.exec(trimmedTopic);
    if (!match) {
      // Topik bukan telemetri data maupun ACK yang diharapkan
      return false;
    }
    const topicSlaveKey = match[1];

    // 3. Parse dan validasi skema JSON payload
    let telemetry: ValidatedTelemetry;
    try {
      telemetry = validateTelemetryPayload(payload, topicSlaveKey);
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`[${topicSlaveKey}] Payload telemetri tidak valid: ${msg}`);
      return false;
    }

    // DEF-01: Cegah payload legacy (schema_version < 2) menimpa chamber yang sudah aktif di Firmware v2
    const resolvedSchemaVersion = telemetry.schemaVersion ?? 1;
    if (resolvedSchemaVersion < 2 && this.v2ActiveChambers.has(telemetry.slaveKey)) {
      this.logger.warn(
        `[${telemetry.slaveKey}] [DEF-01] Menolak payload legacy v${resolvedSchemaVersion} karena chamber aktif pada Firmware v2.`,
      );
      return false;
    }

    // Idempotency guard untuk redelivery paket telemetri identik (QoS 1 DUP dengan timestamp sama)
    const rawPayloadText =
      typeof payload === 'string' ? payload.trim() : payload.toString('utf-8').trim();
    const dedupSignature =
      telemetry.timestamp !== undefined ? `${telemetry.timestamp}:${rawPayloadText}` : null;
    if (dedupSignature !== null) {
      const prev = this.lastPersistedTelemetrySignature.get(telemetry.slaveKey);
      const nowMs = Date.now();
      if (
        prev &&
        prev.signature === dedupSignature &&
        nowMs - prev.persistedAtMs < MqttService.TELEMETRY_DEDUP_WINDOW_MS
      ) {
        this.logger.debug(
          `[${telemetry.slaveKey}] Mengabaikan redelivery telemetri duplikat (timestamp=${telemetry.timestamp}).`,
        );
        return true;
      }
    }

    // 3. Pastikan chamber terdaftar dan aktif di database
    let chambers: ChamberRow[];
    try {
      const [rows] = await this.databaseService.query<ChamberRow[]>(
        'SELECT slave_key, is_active FROM chambers WHERE slave_key = ?',
        [telemetry.slaveKey],
      );
      chambers = rows;
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`[${telemetry.slaveKey}] Gagal memverifikasi chamber di database: ${msg}`);
      return false;
    }

    if (!chambers || chambers.length === 0) {
      this.logger.warn(
        `[${telemetry.slaveKey}] Chamber tidak terdaftar di database. Telemetri diabaikan.`,
      );
      return false;
    }

    if (!chambers[0].is_active) {
      this.logger.debug(
        `[${telemetry.slaveKey}] Chamber berada dalam status nonaktif. Telemetri diabaikan.`,
      );
      return false;
    }

    // 4. Simpan ke database menggunakan transaksi multi-tabel
    try {
      await this.databaseService.withTransaction(async (conn) => {
        if (telemetry.schemaVersion === 2) {
          // A. Insert chamber_sensor_logs (Schema v2: AHT20, BH1750 light_lux, Soil V1.2, validity flags)
          await conn.query(
            `INSERT INTO chamber_sensor_logs (
              slave_key, suhu1, suhu2, suhu_avg,
              kelembaban1, kelembaban2, kelembaban_avg,
              cahaya_raw_clear, light_lux, water_level,
              soil_moisture_raw, soil_moisture_percent,
              aht20_valid, bh1750_valid, soil_valid, schema_version
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 2)`,
            [
              telemetry.slaveKey,
              telemetry.sensor.suhu1,
              null,
              telemetry.sensor.suhuAvg,
              telemetry.sensor.kelembaban1,
              null,
              telemetry.sensor.kelembabanAvg,
              telemetry.sensor.cahayaRawClear,
              telemetry.sensor.lightLux ?? null,
              null,
              telemetry.sensor.soilMoistureRaw ?? null,
              telemetry.sensor.soilMoisturePercent ?? null,
              telemetry.sensorValid ? (telemetry.sensorValid.aht20 ? 1 : 0) : null,
              telemetry.sensorValid ? (telemetry.sensorValid.bh1750 ? 1 : 0) : null,
              telemetry.sensorValid ? (telemetry.sensorValid.soilMoisture ? 1 : 0) : null,
            ],
          );

          // B. Upsert chamber_actuator_feedback (3 physical actuators + Migration 006 extended feedback)
          if (telemetry.actuator || telemetry.actuatorRequested || telemetry.controller) {
            const act = telemetry.actuator;
            const req = telemetry.actuatorRequested;
            const ctrl = telemetry.controller;

            const physicalOutputsEnabledVal =
              ctrl?.physicalOutputsEnabled !== undefined && ctrl?.physicalOutputsEnabled !== null
                ? ctrl.physicalOutputsEnabled
                  ? 1
                  : 0
                : null;
            const requestedLedHeaterVal =
              req?.ledHeater !== undefined && req?.ledHeater !== null
                ? req.ledHeater
                  ? 1
                  : 0
                : null;
            const requestedMistMakerVal =
              req?.mistMaker !== undefined && req?.mistMaker !== null
                ? req.mistMaker
                  ? 1
                  : 0
                : null;
            const requestedFanSpeedVal =
              req?.fanSpeed !== undefined && req?.fanSpeed !== null ? req.fanSpeed : null;
            const mistCooldownRemainingVal =
              ctrl?.mistCooldownRemainingSec !== undefined &&
              ctrl?.mistCooldownRemainingSec !== null
                ? ctrl.mistCooldownRemainingSec
                : null;
            const mistOnElapsedVal =
              ctrl?.mistOnElapsedSec !== undefined && ctrl?.mistOnElapsedSec !== null
                ? ctrl.mistOnElapsedSec
                : null;
            const mistMakerModeVal = ctrl?.actuatorModes?.mistMaker ?? null;
            const ledHeaterModeVal = ctrl?.actuatorModes?.ledHeater ?? null;
            const fanModeVal = ctrl?.actuatorModes?.fan ?? null;

            await conn.query(
              `INSERT INTO chamber_actuator_feedback (
                slave_key, mist_maker_state, led_heater_state, blower_state,
                intake_fan_speed, exhaust_fan_speed, fan_speed,
                lampu1_state, lampu2_state, lampu3_state, lampu4_state, lampu5_state,
                controller_mode, controller_state, safety_override,
                physical_outputs_enabled, requested_led_heater, requested_mist_maker, requested_fan_speed,
                mist_cooldown_remaining_sec, mist_on_elapsed_sec,
                mist_maker_mode, led_heater_mode, fan_mode,
                last_reported
              ) VALUES (?, ?, ?, 0, ?, ?, ?, ?, 0, 0, 0, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP(3))
              ON DUPLICATE KEY UPDATE
                mist_maker_state = VALUES(mist_maker_state),
                led_heater_state = VALUES(led_heater_state),
                blower_state = VALUES(blower_state),
                intake_fan_speed = VALUES(intake_fan_speed),
                exhaust_fan_speed = VALUES(exhaust_fan_speed),
                fan_speed = VALUES(fan_speed),
                lampu1_state = VALUES(lampu1_state),
                controller_mode = VALUES(controller_mode),
                controller_state = VALUES(controller_state),
                safety_override = VALUES(safety_override),
                physical_outputs_enabled = VALUES(physical_outputs_enabled),
                requested_led_heater = VALUES(requested_led_heater),
                requested_mist_maker = VALUES(requested_mist_maker),
                requested_fan_speed = VALUES(requested_fan_speed),
                mist_cooldown_remaining_sec = VALUES(mist_cooldown_remaining_sec),
                mist_on_elapsed_sec = VALUES(mist_on_elapsed_sec),
                mist_maker_mode = VALUES(mist_maker_mode),
                led_heater_mode = VALUES(led_heater_mode),
                fan_mode = VALUES(fan_mode),
                last_reported = CURRENT_TIMESTAMP(3)`,
              [
                telemetry.slaveKey,
                act?.mistMakerState ? 1 : 0,
                act?.ledHeaterState ? 1 : 0,
                act?.fanSpeed ?? 0,
                act?.fanSpeed ?? 0,
                act?.fanSpeed ?? 0,
                act?.ledHeaterState ? 1 : 0,
                ctrl?.mode ?? null,
                ctrl?.state ?? null,
                ctrl?.safetyOverride ? 1 : 0,
                physicalOutputsEnabledVal,
                requestedLedHeaterVal,
                requestedMistMakerVal,
                requestedFanSpeedVal,
                mistCooldownRemainingVal,
                mistOnElapsedVal,
                mistMakerModeVal,
                ledHeaterModeVal,
                fanModeVal,
              ],
            );
          }
        } else {
          // A. Insert chamber_sensor_logs (Schema v1 / Flat R6.16)
          await conn.query(
            `INSERT INTO chamber_sensor_logs (
              slave_key, suhu1, suhu2, suhu_avg,
              kelembaban1, kelembaban2, kelembaban_avg,
              cahaya_raw_clear, water_level
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            [
              telemetry.slaveKey,
              telemetry.sensor.suhu1,
              telemetry.sensor.suhu2,
              telemetry.sensor.suhuAvg,
              telemetry.sensor.kelembaban1,
              telemetry.sensor.kelembaban2,
              telemetry.sensor.kelembabanAvg,
              telemetry.sensor.cahayaRawClear,
              telemetry.sensor.waterLevel,
            ],
          );

          // B. Insert chamber_spectral_logs
          await conn.query(
            `INSERT INTO chamber_spectral_logs (
              slave_key, f1_415nm, f2_445nm, f3_480nm, f4_515nm,
              f5_555nm, f6_590nm, f7_630nm, f8_680nm,
              clear_channel, nir_channel
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            [
              telemetry.slaveKey,
              telemetry.spectral.f1_415nm,
              telemetry.spectral.f2_445nm,
              telemetry.spectral.f3_480nm,
              telemetry.spectral.f4_515nm,
              telemetry.spectral.f5_555nm,
              telemetry.spectral.f6_590nm,
              telemetry.spectral.f7_630nm,
              telemetry.spectral.f8_680nm,
              telemetry.spectral.clearChannel,
              telemetry.spectral.nirChannel,
            ],
          );

          // C. Update chamber_actuator_feedback jika dilaporkan dalam telemetri
          if (telemetry.actuator) {
            await conn.query(
              `INSERT INTO chamber_actuator_feedback (
                slave_key, mist_maker_state, blower_state, intake_fan_speed, exhaust_fan_speed,
                lampu1_state, lampu2_state, lampu3_state, lampu4_state, lampu5_state,
                last_reported
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP(3))
              ON DUPLICATE KEY UPDATE
                mist_maker_state = VALUES(mist_maker_state),
                blower_state = VALUES(blower_state),
                intake_fan_speed = VALUES(intake_fan_speed),
                exhaust_fan_speed = VALUES(exhaust_fan_speed),
                lampu1_state = VALUES(lampu1_state),
                lampu2_state = VALUES(lampu2_state),
                lampu3_state = VALUES(lampu3_state),
                lampu4_state = VALUES(lampu4_state),
                lampu5_state = VALUES(lampu5_state),
                last_reported = CURRENT_TIMESTAMP(3)`,
              [
                telemetry.slaveKey,
                telemetry.actuator.mistMakerState ? 1 : 0,
                telemetry.actuator.blowerState ? 1 : 0,
                telemetry.actuator.intakeFanSpeed,
                telemetry.actuator.exhaustFanSpeed,
                telemetry.actuator.lampu1State ? 1 : 0,
                telemetry.actuator.lampu2State ? 1 : 0,
                telemetry.actuator.lampu3State ? 1 : 0,
                telemetry.actuator.lampu4State ? 1 : 0,
                telemetry.actuator.lampu5State ? 1 : 0,
              ],
            );
          }
        }

        // D. Perbarui last_seen_at pada tabel chambers menggunakan waktu server
        await conn.query(
          'UPDATE chambers SET last_seen_at = CURRENT_TIMESTAMP(3) WHERE slave_key = ?',
          [telemetry.slaveKey],
        );
      });

      // Perbarui runtime cache & dedup signature HANYA setelah transaksi SQL berhasil commit
      if (resolvedSchemaVersion >= 2) {
        this.v2ActiveChambers.add(telemetry.slaveKey);
        this.runtimeTelemetryState.set(telemetry.slaveKey, {
          physicalOutputsEnabled: telemetry.controller?.physicalOutputsEnabled ?? null,
          actuatorRequested: telemetry.actuatorRequested ?? null,
          mistCooldownRemainingSec: telemetry.controller?.mistCooldownRemainingSec ?? null,
          mistOnElapsedSec: telemetry.controller?.mistOnElapsedSec ?? null,
          actuatorModes: telemetry.controller?.actuatorModes ?? null,
          updatedAt: new Date().toISOString(),
        });
      }
      if (dedupSignature !== null) {
        this.lastPersistedTelemetrySignature.set(telemetry.slaveKey, {
          signature: dedupSignature,
          persistedAtMs: Date.now(),
        });
      }

      this.logger.log(
        `[MQTT] Telemetri [${telemetry.slaveKey}] tersimpan: T_avg=${telemetry.sensor.suhuAvg ?? '-'}°C, RH_avg=${telemetry.sensor.kelembabanAvg ?? '-'}%, Clear=${telemetry.sensor.cahayaRawClear ?? '-'}, Water=${telemetry.sensor.waterLevel ?? '-'}%`,
      );

      return true;
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.error(`[${telemetry.slaveKey}] Gagal menyimpan telemetri ke database: ${msg}`);
      return false;
    }
  }

  /**
   * Memproses pesan ACK yang diterima dari ESP32
   */
  async handleIncomingAck(
    slaveKey: string,
    payload: Buffer | string,
  ): Promise<boolean> {
    try {
      const raw = typeof payload === 'string' ? payload : payload.toString('utf-8');
      const data = JSON.parse(raw);

      if (!data || typeof data !== 'object') {
        this.logger.warn(`[${slaveKey}] Payload ACK tidak valid (bukan JSON object).`);
        return false;
      }

      // Validasi slaveKey dalam payload jika ada
      if (data.slaveKey && data.slaveKey !== slaveKey) {
        this.logger.warn(
          `[${slaveKey}] ACK slaveKey mismatch: topik=${slaveKey}, payload=${data.slaveKey}`,
        );
        return false;
      }

      const ackType = data.type || 'SETPOINT_ACK';
      const handler = this.ackHandlers.get(ackType);
      if (handler) {
        await handler(slaveKey, data);
        this.logger.log(`[${slaveKey}] Berhasil memproses ACK tipe '${ackType}'`);
        return true;
      } else {
        this.logger.debug(`[${slaveKey}] Tidak ada handler untuk ACK tipe '${ackType}'`);
        return false;
      }
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : String(err);
      this.logger.warn(`[${slaveKey}] Gagal memproses pesan ACK: ${msg}`);
      return false;
    }
  }
}
