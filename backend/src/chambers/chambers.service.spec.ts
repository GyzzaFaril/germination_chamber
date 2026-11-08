import { describe, it, expect, beforeEach, vi } from 'vitest';
import {
  BadRequestException,
  ConflictException,
  InternalServerErrorException,
  NotFoundException,
} from '@nestjs/common';
import { ChambersService, computeConnectionStatus } from './chambers.service.js';
import { DatabaseService } from '../database/database.service.js';

describe('ChambersService', () => {
  let service: ChambersService;
  let mockDatabaseService: {
    query: ReturnType<typeof vi.fn>;
    withTransaction: ReturnType<typeof vi.fn>;
  };

  const mockChamberRow1 = {
    slave_key: 'slave1',
    display_name: 'Chamber 1',
    is_active: 1,
    last_seen_at: null,
    created_at: new Date('2026-10-17T05:00:00.000Z'),
    updated_at: new Date('2026-10-17T05:00:00.000Z'),
  };

  const mockChamberRow2 = {
    slave_key: 'slave2',
    display_name: 'Chamber 2',
    is_active: 1,
    last_seen_at: new Date(Date.now() - 5000), // 5 detik lalu -> online
    created_at: new Date('2026-10-17T05:00:00.000Z'),
    updated_at: new Date('2026-10-17T05:00:00.000Z'),
  };

  beforeEach(() => {
    mockDatabaseService = {
      query: vi.fn(),
      withTransaction: vi.fn(),
    };
    service = new ChambersService(mockDatabaseService as unknown as DatabaseService);
  });


  describe('getAllChambers', () => {
    it('harus mengembalikan daftar chamber aktif secara default', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [mockChamberRow1, mockChamberRow2],
        [],
      ]);

      const result = await service.getAllChambers(false);
      expect(result).toHaveLength(2);
      expect(result[0].slaveKey).toBe('slave1');
      expect(result[0].isActive).toBe(true);
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        expect.stringContaining('WHERE is_active = 1'),
      );
    });

    it('harus mengembalikan seluruh chamber jika includeInactive = true', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [mockChamberRow1, mockChamberRow2, { ...mockChamberRow1, slave_key: 'slave3', is_active: 0 }],
        [],
      ]);

      const result = await service.getAllChambers(true);
      expect(result).toHaveLength(3);
      expect(mockDatabaseService.query).toHaveBeenCalledWith(
        expect.not.stringContaining('WHERE is_active = 1'),
      );
    });
  });

  describe('getChamberBySlaveKey', () => {
    it('harus mengembalikan detail chamber jika ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockChamberRow1], []]);

      const result = await service.getChamberBySlaveKey('slave1');
      expect(result.slaveKey).toBe('slave1');
      expect(result.displayName).toBe('Chamber 1');
      expect(result.isActive).toBe(true);
    });

    it('harus melempar NotFoundException jika chamber tidak ditemukan', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[], []]);

      await expect(service.getChamberBySlaveKey('slave99')).rejects.toThrow(NotFoundException);
    });

    it('harus menolak format slaveKey yang tidak valid', async () => {
      await expect(service.getChamberBySlaveKey('device-001')).rejects.toThrow(BadRequestException);
      await expect(service.getChamberBySlaveKey('slave0')).rejects.toThrow(BadRequestException);
    });
  });

  describe('createChamber', () => {
    it('harus berhasil membuat chamber dan entitas turunannya melalui transaksi', async () => {
      mockDatabaseService.query
        .mockResolvedValueOnce([[], []]) // Cek existing: belum ada
        .mockResolvedValueOnce([[mockChamberRow1], []]); // getChamberBySlaveKey setelah commit

      const mockConn = {
        query: vi.fn().mockResolvedValue([{ affectedRows: 1 }, []]),
      };

      mockDatabaseService.withTransaction.mockImplementation(async (callback) => {
        return callback(mockConn as unknown as import('mysql2/promise').PoolConnection);
      });

      const result = await service.createChamber({
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        isActive: true,
      });

      expect(result.slaveKey).toBe('slave1');
      expect(mockDatabaseService.withTransaction).toHaveBeenCalledTimes(1);
      // Memastikan 4 query transaksi dipanggil (chambers, setpoints, commands, feedback)
      expect(mockConn.query).toHaveBeenCalledTimes(4);
    });

    it('harus melempar ConflictException jika slaveKey sudah terdaftar', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockChamberRow1], []]); // Sudah ada

      await expect(
        service.createChamber({
          slaveKey: 'slave1',
          displayName: 'Chamber Duplikat',
        }),
      ).rejects.toThrow(ConflictException);

      expect(mockDatabaseService.withTransaction).not.toHaveBeenCalled();
    });

    it('harus menolak payload dengan field tidak dikenal', async () => {
      await expect(
        service.createChamber({
          slaveKey: 'slave4',
          displayName: 'Chamber 4',
          extraField: 'unknown',
        } as unknown as import('./dto/chamber.dto.js').CreateChamberDto),
      ).rejects.toThrow(BadRequestException);
    });

    it('harus menolak format slaveKey yang tidak sesuai pola slave1..N', async () => {
      await expect(
        service.createChamber({
          slaveKey: 'chamber4',
          displayName: 'Chamber 4',
        }),
      ).rejects.toThrow(BadRequestException);
    });

    it('harus melempar InternalServerErrorException jika transaksi database gagal', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[], []]); // Belum ada

      mockDatabaseService.withTransaction.mockRejectedValueOnce(
        new Error('Transaction rolled back: deadlock'),
      );

      await expect(
        service.createChamber({
          slaveKey: 'slave4',
          displayName: 'Chamber 4',
        }),
      ).rejects.toThrow(InternalServerErrorException);
    });
  });

  describe('updateChamber', () => {
    it('harus berhasil memperbarui nama tampilan dan/atau soft delete (is_active)', async () => {
      const updatedRow = {
        ...mockChamberRow1,
        display_name: 'Chamber Riset Baru',
        is_active: 0,
      };

      mockDatabaseService.query
        .mockResolvedValueOnce([[mockChamberRow1], []]) // Cek existing
        .mockResolvedValueOnce([{ affectedRows: 1 }, []]) // UPDATE
        .mockResolvedValueOnce([[updatedRow], []]); // getChamberBySlaveKey

      const result = await service.updateChamber('slave1', {
        displayName: 'Chamber Riset Baru',
        isActive: false,
      });

      expect(result.displayName).toBe('Chamber Riset Baru');
      expect(result.isActive).toBe(false);
    });

    it('harus melempar NotFoundException saat mengupdate chamber yang tidak ada', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[], []]);

      await expect(
        service.updateChamber('slave99', { displayName: 'Nama Baru' }),
      ).rejects.toThrow(NotFoundException);
    });

    it('harus menolak jika tipe data isActive bukan boolean', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockChamberRow1], []]);

      await expect(
        service.updateChamber('slave1', { isActive: 'false' as unknown as boolean }),
      ).rejects.toThrow(BadRequestException);
    });
  });

  describe('computeConnectionStatus', () => {
    const fixedNow = new Date('2026-10-17T12:00:00.000Z');

    it('harus menghasilkan inactive jika isActive = false terlepas dari last_seen_at', () => {
      expect(computeConnectionStatus(false, null, fixedNow)).toBe('inactive');
      expect(computeConnectionStatus(false, new Date('2026-10-17T11:59:55.000Z'), fixedNow)).toBe('inactive');
      expect(computeConnectionStatus(false, new Date('2026-10-17T11:00:00.000Z'), fixedNow)).toBe('inactive');
    });

    it('harus menghasilkan unknown jika isActive = true tetapi last_seen_at null atau invalid', () => {
      expect(computeConnectionStatus(true, null, fixedNow)).toBe('unknown');
      expect(computeConnectionStatus(true, undefined, fixedNow)).toBe('unknown');
      expect(computeConnectionStatus(true, 'invalid-date', fixedNow)).toBe('unknown');
    });

    it('harus menghasilkan online jika telemetri diterima dalam 15 detik terakhir', () => {
      // 5 detik lalu
      const seen5sAgo = new Date('2026-10-17T11:59:55.000Z');
      expect(computeConnectionStatus(true, seen5sAgo, fixedNow)).toBe('online');

      // Tepat 15 detik lalu
      const seen15sAgo = new Date('2026-10-17T11:59:45.000Z');
      expect(computeConnectionStatus(true, seen15sAgo, fixedNow)).toBe('online');

      // 0 detik lalu (sama persis dengan now)
      expect(computeConnectionStatus(true, fixedNow, fixedNow)).toBe('online');
    });

    it('harus menghasilkan offline jika telemetri diterima lebih dari 15 detik lalu', () => {
      // 16 detik lalu
      const seen16sAgo = new Date('2026-10-17T11:59:44.000Z');
      expect(computeConnectionStatus(true, seen16sAgo, fixedNow)).toBe('offline');

      // 1 menit lalu
      const seen1mAgo = new Date('2026-10-17T11:59:00.000Z');
      expect(computeConnectionStatus(true, seen1mAgo, fixedNow)).toBe('offline');

      // 1 hari lalu
      const seen1dAgo = new Date('2026-10-16T12:00:00.000Z');
      expect(computeConnectionStatus(true, seen1dAgo, fixedNow)).toBe('offline');
    });
  });

  describe('Verifikasi connectionStatus dan lastSeenAt pada endpoint', () => {
    it('getAllChambers menyertakan connectionStatus dan lastSeenAt yang tepat', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([
        [mockChamberRow1, mockChamberRow2],
        [],
      ]);

      const chambers = await service.getAllChambers(false);
      expect(chambers[0].slaveKey).toBe('slave1');
      expect(chambers[0].lastSeenAt).toBeNull();
      expect(chambers[0].connectionStatus).toBe('unknown');

      expect(chambers[1].slaveKey).toBe('slave2');
      expect(chambers[1].lastSeenAt).not.toBeNull();
      expect(chambers[1].connectionStatus).toBe('online');
    });

    it('getChamberBySlaveKey menyertakan connectionStatus dan lastSeenAt', async () => {
      mockDatabaseService.query.mockResolvedValueOnce([[mockChamberRow2], []]);

      const chamber = await service.getChamberBySlaveKey('slave2');
      expect(chamber.slaveKey).toBe('slave2');
      expect(chamber.connectionStatus).toBe('online');
      expect(chamber.lastSeenAt).toBe(mockChamberRow2.last_seen_at.toISOString());
    });
  });
});

