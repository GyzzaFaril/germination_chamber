import { describe, it, expect, beforeEach, vi } from 'vitest';
import {
  BadRequestException,
  InternalServerErrorException,
  NotFoundException,
} from '@nestjs/common';
import { MonitoringService } from './monitoring.service.js';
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
});
