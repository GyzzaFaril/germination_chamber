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
});
