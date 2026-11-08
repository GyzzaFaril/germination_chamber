import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module.js';
import { MqttModule } from '../mqtt/mqtt.module.js';
import { ActuatorsController } from './actuators.controller.js';
import { ActuatorsService } from './actuators.service.js';

@Module({
  imports: [DatabaseModule, MqttModule],
  controllers: [ActuatorsController],
  providers: [ActuatorsService],
  exports: [ActuatorsService],
})
export class ActuatorsModule {}
