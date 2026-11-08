
import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { AppController } from './app.controller.js';
import { AppService } from './app.service.js';
import { DatabaseModule } from './database/database.module.js';
import { HealthModule } from './health/health.module.js';
import { SetpointsModule } from './setpoints/setpoints.module.js';
import { ChambersModule } from './chambers/chambers.module.js';
import { MqttModule } from './mqtt/mqtt.module.js';
import { MonitoringModule } from './monitoring/monitoring.module.js';
import { ActuatorsModule } from './actuators/actuators.module.js';
import { AutomationModule } from './automation/automation.module.js';

const currentDir = dirname(fileURLToPath(import.meta.url));
const backendRoot = resolve(currentDir, '..');
const backendEnvPath = resolve(backendRoot, '.env');

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
      envFilePath: [
        backendEnvPath,
        resolve(process.cwd(), '.env'),
        resolve(process.cwd(), 'backend', '.env'),
      ],
    }),
    DatabaseModule,
    HealthModule,
    SetpointsModule,
    ChambersModule,
    MqttModule,
    MonitoringModule,
    ActuatorsModule,
    AutomationModule,
  ],
  controllers: [AppController],
  providers: [AppService],
})
export class AppModule {}


