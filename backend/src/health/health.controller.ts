import {
  Controller,
  Get,
  HttpException,
  HttpStatus,
} from '@nestjs/common';
import { DatabaseService } from '../database/database.service.js';

@Controller('health')
export class HealthController {
  constructor(private readonly databaseService: DatabaseService) {}

  @Get()
  getHealth() {
    return {
      status: 'ok',
      service: 'germination-chamber-backend',
      timestamp: new Date().toISOString(),
    };
  }

  @Get('database')
  async getDatabaseHealth() {
    const health = await this.databaseService.checkHealth();
    if (!health.connected) {
      throw new HttpException(
        {
          statusCode: HttpStatus.SERVICE_UNAVAILABLE,
          ...health,
        },
        HttpStatus.SERVICE_UNAVAILABLE,
      );
    }
    return health;
  }

  @Get('database/query')
  async testDatabaseQuery() {
    try {
      return await this.databaseService.executeTestQuery();
    } catch (error: unknown) {
      const safeMessage =
        error instanceof Error
          ? error.message
          : 'Database query execution failed';
      throw new HttpException(
        {
          statusCode: HttpStatus.SERVICE_UNAVAILABLE,
          status: 'error',
          message: 'Failed to execute query on MySQL database',
          error: safeMessage,
        },
        HttpStatus.SERVICE_UNAVAILABLE,
      );
    }
  }
}
