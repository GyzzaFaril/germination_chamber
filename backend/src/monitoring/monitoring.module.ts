import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module.js';
import {
  MonitoringAliasController,
  MonitoringController,
} from './monitoring.controller.js';
import { MonitoringService } from './monitoring.service.js';

@Module({
  imports: [DatabaseModule],
  controllers: [MonitoringController, MonitoringAliasController],
  providers: [MonitoringService],
  exports: [MonitoringService],
})
export class MonitoringModule {}
