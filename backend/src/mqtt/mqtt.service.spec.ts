import { describe, it, expect, beforeEach, vi } from 'vitest';
import { ConfigService } from '@nestjs/config';
import { MqttService } from './mqtt.service.js';
import { DatabaseService } from '../database/database.service.js';
import { validateTelemetryPayload } from './dto/telemetry-payload.dto.js';

describe('MqttService & Telemetry Payload Validation', () => {
  let service: MqttService;
  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
    withTransaction: ReturnType<typeof vi.fn>;
  };
  let mockConfigService: {
    get: ReturnType<typeof vi.fn>;
  };

  const validEsp32Json = JSON.stringify({
    GerminationChamber: {
      slave1: {
        sensor: {
          suhu1: 24.7,
          suhu2: 22.4,
          kelembaban1: 91.3,
          kelembaban2: 71.6,
          water_level: 44,
          cahaya: {
            F1_415nm: 10,
            F2_445nm: 20,
            F3_480nm: 30,
            F4_515nm: 40,
            F5_555nm: 50,
            F6_590nm: 60,
            F7_630nm: 70,
            F8_680nm: 80,
            clear: 700,
            nir: 25,
          },
        },
        aktuator: {
          mist_maker: true,
          blower: false,
          intakefan: 70,
          exhaustfan: 50,
          lampu1: true,
          lampu2: false,
          lampu3: false,
          lampu4: false,
          lampu5: false,
        },
      },
    },
  });

  beforeEach(() => {
    mockDatabaseService = {
      query: vi.fn(),
      withTransaction: vi.fn(),
    };

    mockConfigService = {
      get: vi.fn((key: string, defaultValue?: unknown) => {
        if (key === 'MQTT_ENABLED') return 'false'; // Hindari koneksi real broker saat testing
        if (key === 'MQTT_TOPIC_TELEMETRY') return 'GerminationChamber/+/data';
        return defaultValue;
      }),
    };

    service = new MqttService(
      mockDatabaseService as unknown as DatabaseService,
      mockConfigService as unknown as ConfigService,
    );
  });

  describe('validateTelemetryPayload', () => {
    it('harus memvalidasi dan memetakan payload valid dari ESP32 dengan benar', () => {
      const result = validateTelemetryPayload(validEsp32Json, 'slave1');

      expect(result.slaveKey).toBe('slave1');
      expect(result.sensor.suhu1).toBe(24.7);
      expect(result.sensor.suhu2).toBe(22.4);
      // Rata-rata: (24.7 + 22.4) / 2 = 23.55 -> 23.6
      expect(result.sensor.suhuAvg).toBe(23.6);
      // Rata-rata: (91.3 + 71.6) / 2 = 81.45 -> 81.5
      expect(result.sensor.kelembabanAvg).toBe(81.5);
      expect(result.sensor.waterLevel).toBe(44);
      expect(result.sensor.cahayaRawClear).toBe(700);

      expect(result.spectral.clearChannel).toBe(700);
      expect(result.spectral.nirChannel).toBe(25);
      expect(result.spectral.f1_415nm).toBe(10);
      expect(result.spectral.f8_680nm).toBe(80);

      expect(result.actuator).toBeDefined();
      expect(result.actuator?.mistMakerState).toBe(true);
      expect(result.actuator?.blowerState).toBe(false);
      expect(result.actuator?.intakeFanSpeed).toBe(70);
      expect(result.actuator?.exhaustFanSpeed).toBe(50);
      expect(result.actuator?.lampu1State).toBe(true);
      expect(result.actuator?.lampu2State).toBe(false);
    });

    it('harus memvalidasi payload mode fisik Tahap 7.2 (AHT20 single sensor, BH1750 broadband clear, null channels)', () => {
      const physicalJson = JSON.stringify({
        GerminationChamber: {
          slave1: {
            data_source: 'PHYSICAL',
            sensor_valid: true,
            sensor: {
              suhu1: 28.3,
              suhu2: null,
              suhu_avg: 28.3,
              kelembaban1: 74.2,
              kelembaban2: null,
              kelembaban_avg: 74.2,
              water_level: null,
              soil_moisture_raw: 2050,
              soil_moisture_calibrated: false,
              cahaya: {
                F1_415nm: null,
                F2_445nm: null,
                F3_480nm: null,
                F4_515nm: null,
                F5_555nm: null,
                F6_590nm: null,
                F7_630nm: null,
                F8_680nm: null,
                clear: 920,
                nir: null,
              },
            },
            aktuator: {
              mist_maker: false,
              blower: false,
              intakefan: 0,
              exhaustfan: 0,
              lampu1: false,
              lampu2: false,
              lampu3: false,
              lampu4: false,
              lampu5: false,
            },
          },
        },
      });

      const result = validateTelemetryPayload(physicalJson, 'slave1');

      expect(result.slaveKey).toBe('slave1');
      expect(result.sensor.suhu1).toBe(28.3);
      expect(result.sensor.suhu2).toBeNull();
      expect(result.sensor.suhuAvg).toBe(28.3);
      expect(result.sensor.kelembaban1).toBe(74.2);
      expect(result.sensor.kelembaban2).toBeNull();
      expect(result.sensor.kelembabanAvg).toBe(74.2);
      expect(result.sensor.waterLevel).toBeNull();
      expect(result.sensor.cahayaRawClear).toBe(920);

      expect(result.spectral.clearChannel).toBe(920);
      expect(result.spectral.nirChannel).toBeNull();
      expect(result.spectral.f1_415nm).toBeNull();
      expect(result.spectral.f8_680nm).toBeNull();

      expect(result.actuator).toBeDefined();
      expect(result.actuator?.mistMakerState).toBe(false);
      expect(result.actuator?.intakeFanSpeed).toBe(0);
    });

    it('harus menolak JSON malformed', () => {
      expect(() => {
        validateTelemetryPayload('{ invalid-json', 'slave1');
      }).toThrow(/JSON malformed/);
    });

    it('harus menolak jika root GerminationChamber tidak ada', () => {
      expect(() => {
        validateTelemetryPayload(JSON.stringify({ someKey: {} }), 'slave1');
      }).toThrow(/GerminationChamber/);
    });

    it('harus menolak jika slaveKey tidak sesuai format', () => {
      const invalidKeyJson = JSON.stringify({
        GerminationChamber: {
          invalid_slave: {
            sensor: {
              suhu1: 25,
              suhu2: 25,
              kelembaban1: 80,
              kelembaban2: 80,
              water_level: 50,
              cahaya: { clear: 100, nir: 10, F1_415nm: 1, F2_445nm: 2, F3_480nm: 3, F4_515nm: 4, F5_555nm: 5, F6_590nm: 6, F7_630nm: 7, F8_680nm: 8 },
            },
          },
        },
      });

      expect(() => {
        validateTelemetryPayload(invalidKeyJson, 'invalid_slave');
      }).toThrow(/format 'slave1', 'slave2'/);
    });

    it('harus menolak jika nilai sensor non-numerik', () => {
      const nanJson = JSON.stringify({
        GerminationChamber: {
          slave1: {
            sensor: {
              suhu1: 'bukan-angka',
              suhu2: 25,
              kelembaban1: 80,
              kelembaban2: 80,
              water_level: 50,
              cahaya: { clear: 100, nir: 10, F1_415nm: 1, F2_445nm: 2, F3_480nm: 3, F4_515nm: 4, F5_555nm: 5, F6_590nm: 6, F7_630nm: 7, F8_680nm: 8 },
            },
          },
        },
      });

      expect(() => {
        validateTelemetryPayload(nanJson, 'slave1');
      }).toThrow(/angka numerik valid/);
    });

    it('harus menolak jika water_level di luar 0-100%', () => {
      const invalidWaterJson = JSON.stringify({
        GerminationChamber: {
          slave1: {
            sensor: {
              suhu1: 25,
              suhu2: 25,
              kelembaban1: 80,
              kelembaban2: 80,
              water_level: 150,
              cahaya: { clear: 100, nir: 10, F1_415nm: 1, F2_445nm: 2, F3_480nm: 3, F4_515nm: 4, F5_555nm: 5, F6_590nm: 6, F7_630nm: 7, F8_680nm: 8 },
            },
          },
        },
      });

      expect(() => {
        validateTelemetryPayload(invalidWaterJson, 'slave1');
      }).toThrow(/rentang 0-100%/);
    });
  });

  describe('MqttService.handleIncomingMessage', () => {
    it('harus mengabaikan topik kontrol atau non-telemetri', async () => {
      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/control',
        validEsp32Json,
      );

      expect(result).toBe(false);
      expect(mockDatabaseService.query).not.toHaveBeenCalled();
    });

    it('harus mengabaikan payload jika JSON malformed', async () => {
      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        'bad-json',
      );

      expect(result).toBe(false);
      expect(mockDatabaseService.query).not.toHaveBeenCalled();
    });

    it('harus menolak dan tidak menyimpan jika chamber tidak terdaftar di database', async () => {
      // Mock chamber tidak ditemukan di DB
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        validEsp32Json,
      );

      expect(result).toBe(false);
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        expect.stringContaining('SELECT slave_key, is_active FROM chambers'),
        ['slave1'],
      );
      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    it('harus menolak jika chamber dalam status nonaktif (is_active = 0)', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 0 }],
      ]);

      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        validEsp32Json,
      );

      expect(result).toBe(false);
      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    it('harus berhasil menyimpan telemetri dan feedback aktuator ke database dalam transaksi', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);

      const mockConn = {
        query: vi.fn().mockResolvedValue([{}]),
      };

      mockDatabaseService.withTransaction.mockImplementationOnce(async (callback) => {
        return callback(mockConn);
      });

      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        validEsp32Json,
      );

      expect(result).toBe(true);
      expect(mockDatabaseService.withTransaction).toHaveBeenCalled();

      // Cek insert chamber_sensor_logs
      expect(mockConn.query).toHaveBeenCalledWith(
        expect.stringContaining('INSERT INTO chamber_sensor_logs'),
        [
          'slave1',
          24.7,
          22.4,
          23.6,
          91.3,
          71.6,
          81.5,
          700,
          44,
        ],
      );

      // Cek insert chamber_spectral_logs
      expect(mockConn.query).toHaveBeenCalledWith(
        expect.stringContaining('INSERT INTO chamber_spectral_logs'),
        [
          'slave1',
          10,
          20,
          30,
          40,
          50,
          60,
          70,
          80,
          700,
          25,
        ],
      );

      // Cek upsert chamber_actuator_feedback
      expect(mockConn.query).toHaveBeenCalledWith(
        expect.stringContaining('INSERT INTO chamber_actuator_feedback'),
        [
          'slave1',
          1, // mist_maker true
          0, // blower false
          70, // intakefan
          50, // exhaustfan
          1, // lampu1 true
          0, // lampu2 false
          0, // lampu3 false
          0, // lampu4 false
          0, // lampu5 false
        ],
      );

      // Cek update last_seen_at pada tabel chambers
      expect(mockConn.query).toHaveBeenCalledWith(
        expect.stringContaining('UPDATE chambers SET last_seen_at = CURRENT_TIMESTAMP(3) WHERE slave_key = ?'),
        ['slave1'],
      );
    });


    it('harus menangani kegagalan transaksi database dengan aman tanpa melempar unhandled error', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);

      mockDatabaseService.withTransaction.mockRejectedValueOnce(
        new Error('MySQL Deadlock or Connection Error'),
      );

      const result = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        validEsp32Json,
      );

      expect(result).toBe(false);
    });
  });

  describe('MqttService Lifecycle', () => {
    it('disconnectBroker harus membersihkan seluruh listener dan menutup client', () => {
      const mockMqttClient = {
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);
      service.disconnectBroker();

      expect(mockMqttClient.removeAllListeners).toHaveBeenCalled();
      expect(mockMqttClient.end).toHaveBeenCalledWith(true);
    });

    it('isConnected harus mengembalikan status koneksi client aktual', () => {
      expect(service.isConnected()).toBe(false);

      const mockMqttClient = {
        connected: true,
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);
      expect(service.isConnected()).toBe(true);

      mockMqttClient.connected = false;
      expect(service.isConnected()).toBe(false);
    });

    it('publish harus mengembalikan false jika client tidak terhubung', async () => {
      const result = await service.publish('test/topic', 'hello');
      expect(result).toBe(false);
    });

    it('publish harus mempublikasikan pesan dan mengembalikan true saat sukses', async () => {
      const mockMqttClient = {
        connected: true,
        publish: vi.fn((_topic, _payload, _opts, callback) => {
          callback(null);
        }),
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);
      const result = await service.publish('GerminationChamber/slave1/control', '{"mist_maker":true}');
      expect(result).toBe(true);
      expect(mockMqttClient.publish).toHaveBeenCalledWith(
        'GerminationChamber/slave1/control',
        '{"mist_maker":true}',
        { qos: 1, retain: false },
        expect.any(Function),
      );
    });

    it('publish harus mempublikasikan pesan dengan retain: true jika dispesifikasikan', async () => {
      const mockMqttClient = {
        connected: true,
        publish: vi.fn((_topic, _payload, _opts, callback) => {
          callback(null);
        }),
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);
      const result = await service.publish(
        'GerminationChamber/slave1/setpoint',
        '{"version":1}',
        1,
        5000,
        true,
      );
      expect(result).toBe(true);
      expect(mockMqttClient.publish).toHaveBeenCalledWith(
        'GerminationChamber/slave1/setpoint',
        '{"version":1}',
        { qos: 1, retain: true },
        expect.any(Function),
      );
    });

    it('publish harus mengembalikan false jika terjadi error pada client.publish', async () => {
      const mockMqttClient = {
        connected: true,
        publish: vi.fn((_topic, _payload, _opts, callback) => {
          callback(new Error('Connection lost'));
        }),
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);
      const result = await service.publish('GerminationChamber/slave1/control', '{"mist_maker":true}');
      expect(result).toBe(false);
    });

    it('handleIncomingAck harus memanggil handler yang terdaftar saat ACK valid diterima', async () => {
      const mockAckHandler = vi.fn();
      service.registerAckHandler('SETPOINT_ACK', mockAckHandler);

      const ackPayload = JSON.stringify({
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: 12345,
        accepted: true,
        persistedNvs: true,
      });

      const res = await service.handleIncomingMessage('GerminationChamber/slave1/ack', ackPayload);
      expect(res).toBe(true);
      expect(mockAckHandler).toHaveBeenCalledWith('slave1', {
        slaveKey: 'slave1',
        type: 'SETPOINT_ACK',
        version: 12345,
        accepted: true,
        persistedNvs: true,
      });
    });

    it('handleIncomingAck harus menolak ACK jika slaveKey tidak cocok dengan topik', async () => {
      const mockAckHandler = vi.fn();
      service.registerAckHandler('SETPOINT_ACK', mockAckHandler);

      const mismatchPayload = JSON.stringify({
        slaveKey: 'slave2', // mismatch dengan topik slave1
        type: 'SETPOINT_ACK',
        version: 12345,
        accepted: true,
      });

      const res = await service.handleIncomingMessage('GerminationChamber/slave1/ack', mismatchPayload);
      expect(res).toBe(false);
      expect(mockAckHandler).not.toHaveBeenCalled();
    });
  });

  describe('Universal Telemetry Ingestion (Phase 5: Flat R6.16 & Nested Compatibility)', () => {
    const validFlatR616Json = JSON.stringify({
      suhu1: 25.4,
      suhu2: 25.8,
      suhu_avg: 25.6,
      kelembaban1: 82.1,
      kelembaban2: 84.3,
      kelembaban_avg: 83.2,
      water_level: 78,
      F1_415nm: 120,
      F2_445nm: 240,
      F3_480nm: 360,
      F4_515nm: 480,
      F5_555nm: 600,
      F6_590nm: 720,
      F7_630nm: 840,
      F8_680nm: 960,
      clear: 15000,
      nir: 1100,
      mist_maker: true,
      blower: false,
      intakefan: 45,
      exhaustfan: 55,
      lampu1: true,
      lampu2: false,
      lampu3: true,
      lampu4: false,
      lampu5: false,
    });

    // 1. Valid nested telemetry
    it('1. harus memvalidasi payload nested valid dengan struktur lengkap', () => {
      const result = validateTelemetryPayload(validEsp32Json, 'slave1');
      expect(result.slaveKey).toBe('slave1');
      expect(result.sensor.suhu1).toBe(24.7);
      expect(result.sensor.suhu2).toBe(22.4);
      expect(result.spectral.clearChannel).toBe(700);
      expect(result.actuator?.mistMakerState).toBe(true);
    });

    // 2. Valid Flat JSON R6.16
    it('2. harus memvalidasi payload flat JSON R6.16 dengan benar', () => {
      const result = validateTelemetryPayload(validFlatR616Json, 'slave1');
      expect(result.slaveKey).toBe('slave1');
      expect(result.sensor.suhu1).toBe(25.4);
      expect(result.sensor.suhu2).toBe(25.8);
      expect(result.sensor.suhuAvg).toBe(25.6);
      expect(result.sensor.kelembaban1).toBe(82.1);
      expect(result.sensor.kelembaban2).toBe(84.3);
      expect(result.sensor.kelembabanAvg).toBe(83.2);
      expect(result.sensor.waterLevel).toBe(78);
      expect(result.sensor.cahayaRawClear).toBe(15000);

      expect(result.spectral.clearChannel).toBe(15000);
      expect(result.spectral.nirChannel).toBe(1100);
      expect(result.spectral.f1_415nm).toBe(120);
      expect(result.spectral.f8_680nm).toBe(960);

      expect(result.actuator).toBeDefined();
      expect(result.actuator?.mistMakerState).toBe(true);
      expect(result.actuator?.blowerState).toBe(false);
      expect(result.actuator?.intakeFanSpeed).toBe(45);
      expect(result.actuator?.exhaustFanSpeed).toBe(55);
      expect(result.actuator?.lampu1State).toBe(true);
      expect(result.actuator?.lampu3State).toBe(true);
    });

    // 3. DEF-01: Legacy topic mygerminationchamber/data MUST be rejected
    it('3. [DEF-01] harus menolak pesan dari topik legacy mygerminationchamber/data agar tidak mencemari slave1', async () => {
      const res = await service.handleIncomingMessage('mygerminationchamber/data', validFlatR616Json);
      expect(res).toBe(false);
      expect(mockDatabaseService.query).not.toHaveBeenCalled();
      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    it('3b. [DEF-01] chamber yang sudah aktif menerima Firmware v2 harus menolak payload legacy v1', async () => {
      const v2Json = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 635,
        sensor: {
          temperature: 25.3,
          humidity: 90.0,
          light_lux: 3.33,
          soil_moisture_raw: 2387,
          soil_moisture_percent: null,
        },
        sensor_valid: { aht20: true, bh1750: true, soil_moisture: true },
        actuator: { led_heater: true, mist_maker: false, fan_speed: 30 },
        controller: { mode: 'AUTO', state: 'HEATING', safety_override: false },
      });

      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);
      const mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb) => cb(mockConn));

      const v2Res = await service.handleIncomingMessage('GerminationChamber/slave1/data', v2Json);
      expect(v2Res).toBe(true);

      // Setelah v2 aktif, payload v1 untuk slave1 harus ditolak
      const v1Res = await service.handleIncomingMessage('GerminationChamber/slave1/data', validEsp32Json);
      expect(v1Res).toBe(false);
      expect(mockDatabaseService.withTransaction).toHaveBeenCalledTimes(1);
    });

    // 4. Nested topic mapped to the correct slave
    it('4. harus memetakan topik GerminationChamber/{slaveKey}/data ke slave yang tepat', async () => {
      const slave2Json = JSON.stringify({
        GerminationChamber: {
          slave2: {
            sensor: {
              suhu1: 26.0,
              suhu2: 26.0,
              kelembaban1: 75.0,
              kelembaban2: 75.0,
              water_level: 60,
              cahaya: { clear: 500 },
            },
          },
        },
      });

      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave2', is_active: 1 }],
      ]);
      const mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb) => cb(mockConn));

      const res = await service.handleIncomingMessage('GerminationChamber/slave2/data', slave2Json);
      expect(res).toBe(true);
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        expect.stringContaining('SELECT slave_key, is_active FROM chambers'),
        ['slave2'],
      );
    });

    // 5. Partial environment telemetry
    it('5. harus mendukung telemetri parsial lingkungan tanpa mengarang nilai (suhu2 null)', () => {
      const partialEnvJson = JSON.stringify({
        suhu1: 23.5,
        kelembaban1: 80.0,
        water_level: 50,
      });

      const result = validateTelemetryPayload(partialEnvJson, 'slave1');
      expect(result.sensor.suhu1).toBe(23.5);
      expect(result.sensor.suhu2).toBeNull();
      expect(result.sensor.suhuAvg).toBe(23.5);
      expect(result.sensor.kelembaban1).toBe(80.0);
      expect(result.sensor.kelembaban2).toBeNull();
      expect(result.sensor.kelembabanAvg).toBe(80.0);
    });

    // 6. Partial spectral telemetry
    it('6. harus mendukung telemetri parsial spektral (channel hilang bernilai null)', () => {
      const partialSpectralJson = JSON.stringify({
        suhu1: 25.0,
        clear: 12000,
        F1_415nm: 50,
      });

      const result = validateTelemetryPayload(partialSpectralJson, 'slave1');
      expect(result.spectral.clearChannel).toBe(12000);
      expect(result.spectral.f1_415nm).toBe(50);
      expect(result.spectral.nirChannel).toBeNull();
      expect(result.spectral.f2_445nm).toBeNull();
      expect(result.spectral.f8_680nm).toBeNull();
    });

    // 7. Missing actuator fields
    it('7. jika tidak ada field aktuator, actuator harus undefined', () => {
      const sensorOnlyJson = JSON.stringify({
        suhu1: 25.0,
        kelembaban1: 70.0,
        water_level: 60,
      });

      const result = validateTelemetryPayload(sensorOnlyJson, 'slave1');
      expect(result.actuator).toBeUndefined();
    });

    // 8. Explicit zero values
    it('8. nilai numerik 0 yang eksplisit harus dipertahankan (bukan dianggap null)', () => {
      const zeroJson = JSON.stringify({
        suhu1: 0.0,
        water_level: 0,
        intakefan: 0,
      });

      const result = validateTelemetryPayload(zeroJson, 'slave1');
      expect(result.sensor.suhu1).toBe(0.0);
      expect(result.sensor.waterLevel).toBe(0);
      expect(result.actuator?.intakeFanSpeed).toBe(0);
    });

    // 9. Explicit false values
    it('9. nilai boolean false yang eksplisit harus dipertahankan', () => {
      const falseJson = JSON.stringify({
        suhu1: 25.0,
        mist_maker: false,
        blower: false,
        lampu1: false,
      });

      const result = validateTelemetryPayload(falseJson, 'slave1');
      expect(result.actuator?.mistMakerState).toBe(false);
      expect(result.actuator?.blowerState).toBe(false);
      expect(result.actuator?.lampu1State).toBe(false);
    });

    // 10. Explicit average values
    it('10. nilai suhu_avg dan kelembaban_avg eksplisit harus diprioritaskan', () => {
      const explicitAvgJson = JSON.stringify({
        suhu1: 20.0,
        suhu2: 30.0,
        suhu_avg: 27.5,
        kelembaban1: 60.0,
        kelembaban2: 80.0,
        kelembaban_avg: 75.5,
      });

      const result = validateTelemetryPayload(explicitAvgJson, 'slave1');
      expect(result.sensor.suhuAvg).toBe(27.5);
      expect(result.sensor.kelembabanAvg).toBe(75.5);
    });

    // 11. Average fallback with one available sensor
    it('11. fallback perhitungan rata-rata dengan satu sensor tidak boleh membagi dua', () => {
      const oneSensorJson = JSON.stringify({
        suhu1: 22.4,
        kelembaban1: 83.5,
      });

      const result = validateTelemetryPayload(oneSensorJson, 'slave1');
      expect(result.sensor.suhuAvg).toBe(22.4);
      expect(result.sensor.kelembabanAvg).toBe(83.5);
    });

    // 12. Invalid numeric types
    it('12. harus menolak tipe numerik string yang tidak valid', () => {
      const invalidNumJson = JSON.stringify({
        suhu1: 'bukan_angka',
      });

      expect(() => {
        validateTelemetryPayload(invalidNumJson, 'slave1');
      }).toThrow(/angka numerik valid/);
    });

    // 13. Invalid boolean types
    it('13. harus menolak tipe boolean berupa string sembarang', () => {
      const invalidBoolJson = JSON.stringify({
        suhu1: 25.0,
        mist_maker: 'true',
      });

      expect(() => {
        validateTelemetryPayload(invalidBoolJson, 'slave1');
      }).toThrow(/boolean atau 0\/1/);
    });

    // 14. Malformed JSON
    it('14. harus menolak malformed JSON dengan aman', () => {
      expect(() => {
        validateTelemetryPayload('{ rusak json', 'slave1');
      }).toThrow(/JSON malformed/);
    });

    // 15. Unknown topic rejection
    it('15. harus menolak topik yang tidak dikenal', async () => {
      const res = await service.handleIncomingMessage('unknown/topic/here', validFlatR616Json);
      expect(res).toBe(false);
      expect(mockDatabaseService.query).not.toHaveBeenCalled();
    });

    // 16. Unknown slave rejection
    it('16. harus menolak telemetri jika slave tidak ada di tabel chambers', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      const res = await service.handleIncomingMessage('GerminationChamber/slave1/data', validFlatR616Json);
      expect(res).toBe(false);
      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    // 17. Inactive chamber rejection
    it('17. harus menolak telemetri jika chamber nonaktif (is_active = 0)', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 0 }],
      ]);

      const res = await service.handleIncomingMessage('GerminationChamber/slave1/data', validFlatR616Json);
      expect(res).toBe(false);
      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    // 18. Existing nested payload regression
    it('18. regresi: seluruh pemrosesan nested payload lama harus tetap berfungsi identik', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);
      const mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb) => cb(mockConn));

      const res = await service.handleIncomingMessage('GerminationChamber/slave1/data', validEsp32Json);
      expect(res).toBe(true);
      expect(mockConn.query).toHaveBeenCalledWith(
        expect.stringContaining('INSERT INTO chamber_sensor_logs'),
        expect.arrayContaining(['slave1', 24.7, 22.4, 23.6]),
      );
    });

    // 19. MQTT subscription after reconnect (DEF-01: tanpa mygerminationchamber/data)
    it('19. [DEF-01] hanya mendaftar subscribe ke GerminationChamber/+/data dan ack (tanpa topik legacy)', () => {
      const mockMqttClient = {
        connected: true,
        subscribe: vi.fn(),
        removeAllListeners: vi.fn(),
        end: vi.fn(),
        on: vi.fn(),
      };

      service.connectBroker(mockMqttClient as unknown as import('mqtt').MqttClient);

      // Ambil handler 'connect'
      const connectHandler = mockMqttClient.on.mock.calls.find((call) => call[0] === 'connect')?.[1];
      expect(connectHandler).toBeDefined();

      // Panggil event connect (mensimulasikan koneksi awal atau reconnect)
      connectHandler();

      expect(mockMqttClient.subscribe).toHaveBeenCalledWith(
        'GerminationChamber/+/data',
        { qos: 1 },
        expect.any(Function),
      );
      expect(mockMqttClient.subscribe).toHaveBeenCalledWith(
        'GerminationChamber/+/ack',
        { qos: 1 },
        expect.any(Function),
      );
      expect(mockMqttClient.subscribe).not.toHaveBeenCalledWith(
        'mygerminationchamber/data',
        expect.anything(),
        expect.anything(),
      );
    });
  });

  describe('Extended Actuator Feedback Persistence (Migration 006)', () => {
    it('1 & 5. memvalidasi dan menyimpan extended feedback lengkap serta memisahkan actuator fisik dari actuator_requested', async () => {
      const completeV2Json = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 2500,
        sensor: {
          temperature: 25.4,
          humidity: 78.2,
          light_lux: 120.5,
          soil_moisture_raw: 2300,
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
          mist_cooldown_remaining_sec: 45,
          mist_on_elapsed_sec: 12,
          actuator_modes: {
            mist_maker: 'AUTO',
            led_heater: 'AUTO',
            fan: 'MANUAL',
          },
        },
      });

      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);
      const mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb) => cb(mockConn));

      const ok = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        completeV2Json,
      );
      expect(ok).toBe(true);

      const feedbackCall = mockConn.query.mock.calls.find(
        (c) => typeof c[0] === 'string' && c[0].includes('INSERT INTO chamber_actuator_feedback'),
      );
      expect(feedbackCall).toBeDefined();
      expect(feedbackCall![0]).toContain('physical_outputs_enabled');
      expect(feedbackCall![0]).toContain('requested_led_heater');
      expect(feedbackCall![0]).toContain('mist_maker_mode');
      expect(feedbackCall![1]).toEqual([
        'slave1',
        0, // mist_maker_state (actual OFF)
        0, // led_heater_state (actual OFF)
        0, // intake_fan_speed
        0, // exhaust_fan_speed
        0, // fan_speed (actual 0%)
        0, // lampu1_state
        'MIXED',
        'HEATING',
        0, // safety_override
        0, // physical_outputs_enabled = false -> 0
        1, // requested_led_heater = true -> 1
        1, // requested_mist_maker = true -> 1
        30, // requested_fan_speed = 30
        45, // mist_cooldown_remaining_sec
        12, // mist_on_elapsed_sec
        'AUTO', // mist_maker_mode
        'AUTO', // led_heater_mode
        'MANUAL', // fan_mode
      ]);

      // Runtime cache harus konsisten dengan data yang ter-commit
      const rt = service.getLatestRuntimeState('slave1');
      expect(rt?.physicalOutputsEnabled).toBe(false);
      expect(rt?.actuatorRequested).toEqual({
        ledHeater: true,
        mistMaker: true,
        fanSpeed: 30,
      });
      expect(rt?.actuatorModes).toEqual({
        mistMaker: 'AUTO',
        ledHeater: 'AUTO',
        fan: 'MANUAL',
      });

      // Redelivery paket identik dengan timestamp sama harus diabaikan tanpa duplikasi INSERT
      const dupOk = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        completeV2Json,
      );
      expect(dupOk).toBe(true);
      expect(mockDatabaseService.withTransaction).toHaveBeenCalledTimes(1);
    });

    it('2. mempertahankan nilai NULL untuk seluruh kolom opsional Migration 006 saat tidak dikirim atau bernilai null', async () => {
      const minimalV2Json = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 2510,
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
          mist_cooldown_remaining_sec: null,
          mist_on_elapsed_sec: null,
        },
      });

      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);
      const mockConn = { query: vi.fn().mockResolvedValue([{}]) };
      mockDatabaseService.withTransaction.mockImplementationOnce(async (cb) => cb(mockConn));

      const ok = await service.handleIncomingMessage(
        'GerminationChamber/slave1/data',
        minimalV2Json,
      );
      expect(ok).toBe(true);

      const feedbackCall = mockConn.query.mock.calls.find(
        (c) => typeof c[0] === 'string' && c[0].includes('INSERT INTO chamber_actuator_feedback'),
      );
      expect(feedbackCall![1]).toEqual([
        'slave1',
        0,
        0,
        30,
        30,
        30,
        0,
        'AUTO',
        'FAILSAFE',
        1,
        null, // physical_outputs_enabled tetap NULL (bukan true/0 palsu)
        null, // requested_led_heater NULL
        null, // requested_mist_maker NULL
        null, // requested_fan_speed NULL
        null, // mist_cooldown_remaining_sec NULL
        null, // mist_on_elapsed_sec NULL
        null, // mist_maker_mode NULL
        null, // led_heater_mode NULL
        null, // fan_mode NULL
      ]);
    });

    it('3 & 4. menolak requested_fan_speed di luar 0-100 dan menolak actuator_modes tidak valid', () => {
      expect(() =>
        validateTelemetryPayload(
          JSON.stringify({
            schema_version: 2,
            slaveKey: 'slave1',
            sensor: { temperature: 27, humidity: 82, light_lux: 50, soil_moisture_raw: 2200, soil_moisture_percent: null },
            actuator_requested: { led_heater: false, mist_maker: false, fan_speed: 105 },
          }),
          'slave1',
        ),
      ).toThrow(/actuator_requested\.fan_speed/);

      expect(() =>
        validateTelemetryPayload(
          JSON.stringify({
            schema_version: 2,
            slaveKey: 'slave1',
            sensor: { temperature: 27, humidity: 82, light_lux: 50, soil_moisture_raw: 2200, soil_moisture_percent: null },
            controller: {
              mode: 'MIXED',
              state: 'NORMAL',
              safety_override: false,
              actuator_modes: {
                mist_maker: 'AUTO',
                led_heater: 'TURBO',
                fan: 'MANUAL',
              },
            },
          }),
          'slave1',
        ),
      ).toThrow(/actuator_modes\.led_heater/);
    });

    it('6 & 7. tidak mencemari runtimeTelemetryState atau crash ketika transaksi SQL gagal', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [{ slave_key: 'slave1', is_active: 1 }],
      ]);
      mockDatabaseService.withTransaction.mockRejectedValueOnce(new Error('SQL write error'));

      const payload = JSON.stringify({
        schema_version: 2,
        slaveKey: 'slave1',
        timestamp: 2600,
        sensor: { temperature: 27, humidity: 82, light_lux: 50, soil_moisture_raw: 2200, soil_moisture_percent: null },
        actuator: { led_heater: false, mist_maker: false, fan_speed: 0 },
        actuator_requested: { led_heater: true, mist_maker: false, fan_speed: 30 },
        controller: { mode: 'AUTO', state: 'HEATING', safety_override: false, physical_outputs_enabled: false },
      });

      const ok = await service.handleIncomingMessage('GerminationChamber/slave1/data', payload);
      expect(ok).toBe(false);
      expect(service.getLatestRuntimeState('slave1')).toBeNull();
    });
  });
});
