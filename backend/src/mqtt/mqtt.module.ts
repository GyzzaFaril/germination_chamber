import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module.js';
import { MqttService } from './mqtt.service.js';

@Module({
  imports: [DatabaseModule],
  providers: [MqttService],
  exports: [MqttService],
})
export class MqttModule {}
