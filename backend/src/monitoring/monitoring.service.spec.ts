import { describe, it, expect, beforeEach, vi } from 'vitest';
import {
  BadRequestException,
  InternalServerErrorException,
  NotFoundException,
} from '@nestjs/common';
import { MonitoringService } from './monitoring.service.js';
import { MonitoringController } from './monitoring.controller.js';
import { DatabaseService } from '../database/database.service.js';

describe('MonitoringService', () => {
  let service: MonitoringService;
  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
  };

  const mockSensorRow = {
    id: 1,
    slave_key: 'slave1',
    suhu1: '24.2',
    suhu2: '24.0',
    suhu_avg: '24.1',
    kelembaban1: '94.5',
    kelembaban2: '86.1',
    kelembaban_avg: '90.3',
    cahaya_raw_clear: 16101,
    water_level: 12,
    recorded_at: new Date('2026-10-17T11:06:23.393Z'),
  };

  const mockSpectralRow = {
    id: 1,
    slave_key: 'slave1',
    f1_415nm: 1843,
    f2_445nm: 3296,
    f3_480nm: 4326,
    f4_515nm: 6835,
    f5_555nm: 8294,
    f6_590nm: 5113,
    f7_630nm: 3806,
    f8_680nm: 4552,
    clear_channel: 16101,
    nir_channel: 1378,
    recorded_at: new Date('2026-10-17T11:06:23.395Z'),
  };

  beforeEach(() => {
    mockDatabaseService = {
      query: vi.fn(),
    };
    service = new MonitoringService(
      mockDatabaseService as unknown as DatabaseService,
    );
  });

  describe('getLatestTelemetry', () => {
    it('harus mengembalikan telemetri terbaru jika data tersedia', async () => {
      // 1. Chamber exists
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      // 2. Latest log
      mockDatabaseService.query.mockResolvedValueOnce([[mockSensorRow]]);

      const result = await service.getLatestTelemetry('slave1');

      expect(result).not.toBeNull();
      expect(result?.slaveKey).toBe('slave1');
      expect(result?.suhu1).toBe(24.2);
      expect(result?.suhuAvg).toBe(24.1);
      expect(result?.cahayaRawClear).toBe(16101);
      expect(result?.waterLevel).toBe(12);
      expect(result?.recordedAt).toContain('2026-10-17T11:06:23.393Z');
    });

    it('harus mengembalikan null jika belum ada log sensor (data kosong)', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]); // Kosong

      const result = await service.getLatestTelemetry('slave1');

      expect(result).toBeNull();
    });

    it('harus melempar NotFoundException jika chamber tidak ditemukan di database', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]); // Chamber 404

      await expect(service.getLatestTelemetry('slave99')).rejects.toThrow(
        NotFoundException,
      );
    });

    it('harus melempar BadRequestException jika slaveKey formatnya tidak valid', async () => {
      await expect(service.getLatestTelemetry('invalid-key')).rejects.toThrow(
        BadRequestException,
      );
    });

    it('harus melempar InternalServerErrorException jika terjadi kegagalan query database', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockRejectedValueOnce(new Error('DB Connection Lost'));

      await expect(service.getLatestTelemetry('slave1')).rejects.toThrow(
        InternalServerErrorException,
      );
    });
  });

  describe('getTelemetryHistory (Downsampling)', () => {
    it('harus mengembalikan histori teragregasi untuk rentang 1h dengan bucket 60 detik', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);

      const mockBucket = {
        bucket_time: new Date('2026-10-17T11:00:00.000Z'),
        suhu1: '24.0',
        suhu2: '24.2',
        suhu_avg: '24.1',
        kelembaban1: '90.0',
        kelembaban2: '85.0',
        kelembaban_avg: '87.5',
        cahaya_raw_clear: '15000',
        water_level: '50',
        sample_count: 12,
      };
      mockDatabaseService.query.mockResolvedValueOnce([[mockBucket]]);

      const result = await service.getTelemetryHistory('slave1', '1h');

      expect(result.slaveKey).toBe('slave1');
      expect(result.range).toBe('1h');
      expect(result.bucketSeconds).toBe(60);
      expect(result.count).toBe(1);
      expect(result.data[0].suhuAvg).toBe(24.1);
      expect(result.data[0].cahayaRawClear).toBe(15000);
      expect(result.data[0].sampleCount).toBe(12);
    });

    it('harus mendukung rentang 6h, 24h, dan 7d dengan parameter bucket yang tepat', async () => {
      // Test 6h (bucket 300s)
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);
      const res6h = await service.getTelemetryHistory('slave1', '6h');
      expect(res6h.bucketSeconds).toBe(300);

      // Test 24h (bucket 900s)
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);
      const res24h = await service.getTelemetryHistory('slave1', '24h');
      expect(res24h.bucketSeconds).toBe(900);

      // Test 7d (bucket 7200s)
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);
      const res7d = await service.getTelemetryHistory('slave1', '7d');
      expect(res7d.bucketSeconds).toBe(7200);
    });

    it('harus melempar BadRequestException jika rentang waktu tidak valid', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);

      await expect(service.getTelemetryHistory('slave1', '30m')).rejects.toThrow(
        BadRequestException,
      );
    });

    it('harus mengembalikan list data kosong jika tidak ada rekaman dalam rentang waktu', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      const result = await service.getTelemetryHistory('slave1', '1h');

      expect(result.count).toBe(0);
      expect(result.data).toEqual([]);
    });

    it('harus melempar NotFoundException jika chamber tidak ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      await expect(service.getTelemetryHistory('slave99', '1h')).rejects.toThrow(
        NotFoundException,
      );
    });
  });

  describe('getLatestSpectral', () => {
    it('harus mengembalikan pembacaan spektral terbaru jika data tersedia', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[mockSpectralRow]]);

      const result = await service.getLatestSpectral('slave1');

      expect(result).not.toBeNull();
      expect(result?.slaveKey).toBe('slave1');
      expect(result?.f1_415nm).toBe(1843);
      expect(result?.f8_680nm).toBe(4552);
      expect(result?.clearChannel).toBe(16101);
      expect(result?.nirChannel).toBe(1378);
    });

    it('harus mengembalikan null jika data spektral kosong', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      const result = await service.getLatestSpectral('slave1');

      expect(result).toBeNull();
    });

    it('harus melempar NotFoundException jika chamber tidak ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      await expect(service.getLatestSpectral('slave99')).rejects.toThrow(
        NotFoundException,
      );
    });
  });

  describe('getSpectralHistory', () => {
    it('harus mengembalikan histori spektral teragregasi', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);

      const mockSpectralBucket = {
        bucket_time: new Date('2026-10-17T11:00:00.000Z'),
        f1_415nm: '1500',
        f2_445nm: '2500',
        f3_480nm: '3500',
        f4_515nm: '4500',
        f5_555nm: '5500',
        f6_590nm: '6500',
        f7_630nm: '7500',
        f8_680nm: '8500',
        clear_channel: '16000',
        nir_channel: '1200',
        sample_count: 8,
      };
      mockDatabaseService.query.mockResolvedValueOnce([[mockSpectralBucket]]);

      const result = await service.getSpectralHistory('slave1', '24h');

      expect(result.slaveKey).toBe('slave1');
      expect(result.range).toBe('24h');
      expect(result.count).toBe(1);
      expect(result.data[0].clearChannel).toBe(16000);
      expect(result.data[0].f1_415nm).toBe(1500);
    });

    it('harus melempar BadRequestException jika rentang tidak valid', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);

      await expect(service.getSpectralHistory('slave1', '999d')).rejects.toThrow(
        BadRequestException,
      );
    });
  });

  describe('getLatestReadings', () => {
    it('harus mengembalikan pembacaan mentah terbaru dibatasi limit', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[mockSensorRow]]);

      const result = await service.getLatestReadings('slave1', 10);

      expect(result).toHaveLength(1);
      expect(result[0].slaveKey).toBe('slave1');
      expect(result[0].suhuAvg).toBe(24.1);
      expect(mockDatabaseService.query).toHaveBeenNthCalledWith(
        2,
        expect.stringContaining('ORDER BY id DESC'),
        ['slave1', 10],
      );
    });
  });

  describe('Firmware v2 Telemetry SQL & DTO Mapping', () => {
    it('getLatestTelemetry SQL query harus menyeleksi seluruh kolom v2 secara eksplisit', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[]]);

      await service.getLatestTelemetry('slave1');

      const executedSql = mockDatabaseService.query.mock.calls[1][0] as string;
      expect(executedSql).toContain('light_lux');
      expect(executedSql).toContain('soil_moisture_raw');
      expect(executedSql).toContain('soil_moisture_percent');
      expect(executedSql).toContain('aht20_valid');
      expect(executedSql).toContain('bh1750_valid');
      expect(executedSql).toContain('soil_valid');
      expect(executedSql).toContain('schema_version');
    });

    it('harus memetakan row MySQL Firmware v2 (DECIMAL strings, TINYINT flags, NULL soil percent) dengan tepat', async () => {
      const v2Row = {
        id: 5690,
        slave_key: 'slave1',
        suhu1: '27.4',
        suhu2: null,
        suhu_avg: '27.4',
        kelembaban1: '82.5',
        kelembaban2: null,
        kelembaban_avg: '82.5',
        cahaya_raw_clear: 482,
        light_lux: '482.25',
        water_level: null,
        soil_moisture_raw: 2150,
        soil_moisture_percent: null,
        aht20_valid: 1,
        bh1750_valid: 1,
        soil_valid: 1,
        schema_version: 2,
        recorded_at: new Date('2026-12-01T07:30:00.000Z'),
      };

      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[v2Row]]);

      const result = await service.getLatestTelemetry('slave1');

      expect(result).not.toBeNull();
      expect(result?.slaveKey).toBe('slave1');
      expect(result?.schemaVersion).toBe(2);
      expect(result?.suhu1).toBe(27.4);
      expect(result?.suhu2).toBeNull();
      expect(result?.suhuAvg).toBe(27.4);
      expect(result?.kelembaban1).toBe(82.5);
      expect(result?.kelembaban2).toBeNull();
      expect(result?.kelembabanAvg).toBe(82.5);
      expect(result?.lightLux).toBe(482.25);
      expect(result?.cahayaRawClear).toBe(482);
      expect(result?.waterLevel).toBeNull();
      expect(result?.soilMoistureRaw).toBe(2150);
      expect(result?.soilMoisturePercent).toBeNull();
      expect(result?.aht20Valid).toBe(true);
      expect(result?.bh1750Valid).toBe(true);
      expect(result?.soilValid).toBe(true);
    });

    it('tidak boleh mengubah sensor invalid/NULL menjadi angka 0 yang menyesatkan', async () => {
      const invalidSensorV2Row = {
        id: 5691,
        slave_key: 'slave1',
        suhu1: null,
        suhu2: null,
        suhu_avg: null,
        kelembaban1: null,
        kelembaban2: null,
        kelembaban_avg: null,
        cahaya_raw_clear: null,
        light_lux: null,
        water_level: null,
        soil_moisture_raw: 1850,
        soil_moisture_percent: '64.5',
        aht20_valid: 0,
        bh1750_valid: '0',
        soil_valid: '1',
        schema_version: 2,
        recorded_at: new Date('2026-12-01T07:31:00.000Z'),
      };

      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[invalidSensorV2Row]]);

      const result = await service.getLatestTelemetry('slave1');

      expect(result?.suhu1).toBeNull();
      expect(result?.suhuAvg).toBeNull();
      expect(result?.kelembaban1).toBeNull();
      expect(result?.kelembabanAvg).toBeNull();
      expect(result?.lightLux).toBeNull();
      expect(result?.cahayaRawClear).toBeNull();
      expect(result?.aht20Valid).toBe(false);
      expect(result?.bh1750Valid).toBe(false);
      expect(result?.soilValid).toBe(true);
      expect(result?.soilMoistureRaw).toBe(1850);
      expect(result?.soilMoisturePercent).toBe(64.5);
    });

    it('tetap kompatibel dengan row legacy v1 setelah migrasi 005 (kolom v2 NULL, schema_version=1)', async () => {
      const legacyRowAfterMigration = {
        ...mockSensorRow,
        light_lux: null,
        soil_moisture_raw: null,
        soil_moisture_percent: null,
        aht20_valid: null,
        bh1750_valid: null,
        soil_valid: null,
        schema_version: 1,
      };

      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[legacyRowAfterMigration]]);

      const result = await service.getLatestTelemetry('slave1');

      expect(result?.schemaVersion).toBe(1);
      expect(result?.suhu1).toBe(24.2);
      expect(result?.suhu2).toBe(24.0);
      expect(result?.waterLevel).toBe(12);
      expect(result?.lightLux).toBeNull();
      expect(result?.soilMoistureRaw).toBeNull();
      expect(result?.soilMoisturePercent).toBeNull();
      expect(result?.aht20Valid).toBeNull();
      expect(result?.bh1750Valid).toBeNull();
      expect(result?.soilValid).toBeNull();
    });

    it('MonitoringController GET /api/chambers/:slaveKey/telemetry/latest meneruskan DTO v2 secara utuh', async () => {
      const controller = new MonitoringController(service);
      const v2Row = {
        id: 5692,
        slave_key: 'slave1',
        suhu1: '28.1',
        suhu2: null,
        suhu_avg: '28.1',
        kelembaban1: '84.0',
        kelembaban2: null,
        kelembaban_avg: '84.0',
        cahaya_raw_clear: 1200,
        light_lux: '1200.50',
        water_level: null,
        soil_moisture_raw: 1920,
        soil_moisture_percent: '58.0',
        aht20_valid: 1,
        bh1750_valid: 1,
        soil_valid: 1,
        schema_version: 2,
        recorded_at: new Date('2026-12-01T07:32:00.000Z'),
      };

      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[v2Row]]);

      const response = await controller.getLatestTelemetry('slave1');

      expect(response).toMatchObject({
        slaveKey: 'slave1',
        schemaVersion: 2,
        suhuAvg: 28.1,
        kelembabanAvg: 84.0,
        lightLux: 1200.5,
        soilMoistureRaw: 1920,
        soilMoisturePercent: 58.0,
        aht20Valid: true,
        bh1750Valid: true,
        soilValid: true,
      });
    });

    it('getLatestReadings SQL juga menyeleksi dan memetakan field v2', async () => {
      const v2Row = {
        id: 5693,
        slave_key: 'slave1',
        suhu1: '27.9',
        suhu2: null,
        suhu_avg: '27.9',
        kelembaban1: '81.2',
        kelembaban2: null,
        kelembaban_avg: '81.2',
        cahaya_raw_clear: 310,
        light_lux: '310.40',
        water_level: null,
        soil_moisture_raw: 2300,
        soil_moisture_percent: null,
        aht20_valid: 1,
        bh1750_valid: 1,
        soil_valid: 1,
        schema_version: 2,
        recorded_at: new Date('2026-12-01T07:33:00.000Z'),
      };

      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);
      mockDatabaseService.query.mockResolvedValueOnce([[v2Row]]);

      const rows = await service.getLatestReadings('slave1', 5);
      const executedSql = mockDatabaseService.query.mock.calls[1][0] as string;
      expect(executedSql).toContain('light_lux');
      expect(executedSql).toContain('soil_moisture_raw');
      expect(executedSql).toContain('schema_version');

      expect(rows).toHaveLength(1);
      expect(rows[0].lightLux).toBe(310.4);
      expect(rows[0].soilMoistureRaw).toBe(2300);
      expect(rows[0].soilMoisturePercent).toBeNull();
      expect(rows[0].schemaVersion).toBe(2);
    });

    it('getTelemetryHistory mempertahankan SQL NULL sebagai null (bukan 0), nilai numerik 0 sebagai 0, serta menyertakan light_lux dan soil_moisture_raw', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[{ slave_key: 'slave1' }]]);

      const nullBucket = {
        bucket_time: new Date('2026-12-01T08:00:00.000Z'),
        suhu1: null,
        suhu2: null,
        suhu_avg: null,
        kelembaban1: null,
        kelembaban2: null,
        kelembaban_avg: null,
        cahaya_raw_clear: null,
        light_lux: null,
        soil_moisture_raw: null,
        water_level: null,
        sample_count: 5,
      };
      const zeroBucket = {
        bucket_time: new Date('2026-12-01T08:01:00.000Z'),
        suhu1: '0.0',
        suhu2: null,
        suhu_avg: '0.0',
        kelembaban1: '0.0',
        kelembaban2: null,
        kelembaban_avg: '0.0',
        cahaya_raw_clear: '0',
        light_lux: '0.00',
        soil_moisture_raw: '2387',
        water_level: null,
        sample_count: 6,
      };

      mockDatabaseService.query.mockResolvedValueOnce([[nullBucket, zeroBucket]]);

      const history = await service.getTelemetryHistory('slave1', '1h');
      const executedSql = mockDatabaseService.query.mock.calls[1][0] as string;
      expect(executedSql).toContain('ROUND(AVG(light_lux), 2) as light_lux');
      expect(executedSql).toContain('ROUND(AVG(soil_moisture_raw)) as soil_moisture_raw');

      expect(history.count).toBe(2);

      // Bucket 1: seluruh sensor invalid/NULL -> wajib tetap null (TIDAK menjadi 0)
      expect(history.data[0].suhu1).toBeNull();
      expect(history.data[0].suhuAvg).toBeNull();
      expect(history.data[0].kelembaban1).toBeNull();
      expect(history.data[0].kelembabanAvg).toBeNull();
      expect(history.data[0].cahayaRawClear).toBeNull();
      expect(history.data[0].lightLux).toBeNull();
      expect(history.data[0].soilMoistureRaw).toBeNull();
      expect(history.data[0].waterLevel).toBeNull();
      expect(history.data[0].sampleCount).toBe(5);

      // Bucket 2: pembacaan nol yang sah -> wajib tetap numerik 0 (TIDAK menjadi null)
      expect(history.data[1].suhu1).toBe(0);
      expect(history.data[1].suhuAvg).toBe(0);
      expect(history.data[1].kelembaban1).toBe(0);
      expect(history.data[1].kelembabanAvg).toBe(0);
      expect(history.data[1].cahayaRawClear).toBe(0);
      expect(history.data[1].lightLux).toBe(0);
      expect(history.data[1].soilMoistureRaw).toBe(2387);
      expect(history.data[1].waterLevel).toBeNull();
    });
  });
});
