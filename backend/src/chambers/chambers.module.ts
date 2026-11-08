import { Module } from '@nestjs/common';
import { DatabaseModule } from '../database/database.module.js';
import { ChambersController } from './chambers.controller.js';
import { ChambersService } from './chambers.service.js';

@Module({
  imports: [DatabaseModule],
  controllers: [ChambersController],
  providers: [ChambersService],
  exports: [ChambersService],
})
export class ChambersModule {}
