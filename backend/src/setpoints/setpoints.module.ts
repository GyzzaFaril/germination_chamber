import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module.js';
import { MqttModule } from '../mqtt/mqtt.module.js';
import { SetpointsController } from './setpoints.controller.js';
import { SetpointsService } from './setpoints.service.js';

@Module({
  imports: [DatabaseModule, MqttModule],
  controllers: [SetpointsController],
  providers: [SetpointsService],
  exports: [SetpointsService],
})
export class SetpointsModule {}
