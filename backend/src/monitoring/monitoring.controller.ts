import { Controller, Get, Param, Query } from '@nestjs/common';
import { MonitoringService } from './monitoring.service.js';

@Controller('api/chambers')
export class MonitoringController {
  constructor(private readonly monitoringService: MonitoringService) {}

  /**
   * Mengambil data telemetri sensor paling mutakhir untuk satu chamber
   * GET /api/chambers/:slaveKey/telemetry/latest
   */
  @Get(':slaveKey/telemetry/latest')
  async getLatestTelemetry(@Param('slaveKey') slaveKey: string) {
    return this.monitoringService.getLatestTelemetry(slaveKey);
  }

  /**
   * Mengambil histori telemetri sensor dengan agregasi downsampling
   * GET /api/chambers/:slaveKey/telemetry/history?range=1h|6h|24h|7d
   */
  @Get(':slaveKey/telemetry/history')
  async getTelemetryHistory(
    @Param('slaveKey') slaveKey: string,
    @Query('range') range?: string,
  ) {
    return this.monitoringService.getTelemetryHistory(slaveKey, range);
  }

  /**
   * Mengambil daftar baris pembacaan telemetri mentah terbaru
   * GET /api/chambers/:slaveKey/telemetry/readings?limit=20
   */
  @Get(':slaveKey/telemetry/readings')
  async getLatestReadings(
    @Param('slaveKey') slaveKey: string,
    @Query('limit') limit?: string,
  ) {
    const parsedLimit = limit ? parseInt(limit, 10) : 20;
    return this.monitoringService.getLatestReadings(
      slaveKey,
      Number.isNaN(parsedLimit) ? 20 : parsedLimit,
    );
  }

  /**
   * Mengambil data spektral AS7341 paling mutakhir
   * GET /api/chambers/:slaveKey/spectral/latest
   */
  @Get(':slaveKey/spectral/latest')
  async getLatestSpectral(@Param('slaveKey') slaveKey: string) {
    return this.monitoringService.getLatestSpectral(slaveKey);
  }

  /**
   * Mengambil histori data spektral AS7341 dengan downsampling
   * GET /api/chambers/:slaveKey/spectral/history?range=1h|6h|24h|7d
   */
  @Get(':slaveKey/spectral/history')
  async getSpectralHistory(
    @Param('slaveKey') slaveKey: string,
    @Query('range') range?: string,
  ) {
    return this.monitoringService.getSpectralHistory(slaveKey, range);
  }
}

@Controller('api/monitoring')
export class MonitoringAliasController {
  constructor(private readonly monitoringService: MonitoringService) {}

  @Get(':slaveKey/latest')
  async getLatestTelemetry(@Param('slaveKey') slaveKey: string) {
    return this.monitoringService.getLatestTelemetry(slaveKey);
  }

  @Get(':slaveKey/history')
  async getTelemetryHistory(
    @Param('slaveKey') slaveKey: string,
    @Query('range') range?: string,
  ) {
    return this.monitoringService.getTelemetryHistory(slaveKey, range);
  }

  @Get(':slaveKey/readings')
  async getLatestReadings(
    @Param('slaveKey') slaveKey: string,
    @Query('limit') limit?: string,
  ) {
    const parsedLimit = limit ? parseInt(limit, 10) : 20;
    return this.monitoringService.getLatestReadings(
      slaveKey,
      Number.isNaN(parsedLimit) ? 20 : parsedLimit,
    );
  }

  @Get(':slaveKey/spectral/latest')
  async getLatestSpectral(@Param('slaveKey') slaveKey: string) {
    return this.monitoringService.getLatestSpectral(slaveKey);
  }

  @Get(':slaveKey/spectral/history')
  async getSpectralHistory(
    @Param('slaveKey') slaveKey: string,
    @Query('range') range?: string,
  ) {
    return this.monitoringService.getSpectralHistory(slaveKey, range);
  }
}
