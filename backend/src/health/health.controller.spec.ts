import { Test, TestingModule } from '@nestjs/testing';
import { HttpException, HttpStatus } from '@nestjs/common';
import { HealthController } from './health.controller.js';
import { DatabaseService, DatabaseHealthResult } from '../database/database.service.js';

describe('HealthController', () => {
  let healthController: HealthController;
  let mockDatabaseService: {
    checkHealth: ReturnType<typeof vi.fn>;
    executeTestQuery: ReturnType<typeof vi.fn>;
  };

  beforeEach(async () => {
    mockDatabaseService = {
      checkHealth: vi.fn(),
      executeTestQuery: vi.fn(),
    };

    const module: TestingModule = await Test.createTestingModule({
      controllers: [HealthController],
      providers: [
        {
          provide: DatabaseService,
          useValue: mockDatabaseService,
        },
      ],
    }).compile();

    healthController = module.get<HealthController>(HealthController);
  });

  it('should return service info on GET /health', () => {
    const result = healthController.getHealth();
    expect(result.status).toBe('ok');
    expect(result.service).toBe('germination-chamber-backend');
    expect(result.timestamp).toBeDefined();
  });

  it('should return database health info when database is connected', async () => {
    const mockHealth: DatabaseHealthResult = {
      status: 'ok',
      connected: true,
      mysql_version: '8.0.46',
      active_database: 'germination_chamber',
    };
    mockDatabaseService.checkHealth.mockResolvedValue(mockHealth);

    const result = await healthController.getDatabaseHealth();
    expect(result).toEqual(mockHealth);
  });

  it('should throw HttpException 503 with CONFIG_ERROR when configuration is missing', async () => {
    const mockHealth: DatabaseHealthResult = {
      status: 'error',
      connected: false,
      errorType: 'CONFIG_ERROR',
      error: 'DB_PASSWORD is not configured in .env or is empty.',
    };
    mockDatabaseService.checkHealth.mockResolvedValue(mockHealth);

    try {
      await healthController.getDatabaseHealth();
      expect.unreachable('Should have thrown an HttpException');
    } catch (err) {
      expect(err).toBeInstanceOf(HttpException);
      const httpErr = err as HttpException;
      expect(httpErr.getStatus()).toBe(HttpStatus.SERVICE_UNAVAILABLE);
      const response = httpErr.getResponse() as DatabaseHealthResult & { statusCode: number };
      expect(response.connected).toBe(false);
      expect(response.status).toBe('error');
      expect(response.errorType).toBe('CONFIG_ERROR');
    }
  });

  it('should throw HttpException 503 with AUTH_ERROR when MySQL authentication fails', async () => {
    const mockHealth: DatabaseHealthResult = {
      status: 'error',
      connected: false,
      errorType: 'AUTH_ERROR',
      error: 'MySQL authentication failed for user "root" (ER_ACCESS_DENIED_ERROR).',
    };
    mockDatabaseService.checkHealth.mockResolvedValue(mockHealth);

    try {
      await healthController.getDatabaseHealth();
      expect.unreachable('Should have thrown an HttpException');
    } catch (err) {
      expect(err).toBeInstanceOf(HttpException);
      const httpErr = err as HttpException;
      expect(httpErr.getStatus()).toBe(HttpStatus.SERVICE_UNAVAILABLE);
      const response = httpErr.getResponse() as DatabaseHealthResult & { statusCode: number };
      expect(response.connected).toBe(false);
      expect(response.status).toBe('error');
      expect(response.errorType).toBe('AUTH_ERROR');
    }
  });

  it('should return query result on GET /health/database/query', async () => {
    const mockQueryResult = { status: 'ok' as const, result: 1 };
    mockDatabaseService.executeTestQuery.mockResolvedValue(mockQueryResult);

    const response = await healthController.testDatabaseQuery();
    expect(response).toEqual(mockQueryResult);
    expect(mockDatabaseService.executeTestQuery).toHaveBeenCalledTimes(1);
  });

  it('should throw HttpException 503 on GET /health/database/query when query execution fails', async () => {
    mockDatabaseService.executeTestQuery.mockRejectedValue(new Error('Connection lost'));

    try {
      await healthController.testDatabaseQuery();
      expect.unreachable('Should have thrown an HttpException');
    } catch (err) {
      expect(err).toBeInstanceOf(HttpException);
      const httpErr = err as HttpException;
      expect(httpErr.getStatus()).toBe(HttpStatus.SERVICE_UNAVAILABLE);
      const response = httpErr.getResponse() as Record<string, unknown>;
      expect(response.status).toBe('error');
      expect(response.message).toBe('Failed to execute query on MySQL database');
    }
  });
});
