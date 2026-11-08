import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Post,
} from '@nestjs/common';
import { ActuatorsService } from './actuators.service.js';
import type {
  GetActuatorsResponseDto,
  PostActuatorResponseDto,
  UpdateActuatorDto,
} from './dto/actuator.dto.js';

@Controller('api/chambers/:slaveKey/actuators')
export class ActuatorsController {
  constructor(private readonly actuatorsService: ActuatorsService) {}

  @Get()
  async getActuators(
    @Param('slaveKey') slaveKey: string,
  ): Promise<GetActuatorsResponseDto> {
    return this.actuatorsService.getActuators(slaveKey);
  }

  @Post()
  @HttpCode(HttpStatus.OK)
  async updateActuators(
    @Param('slaveKey') slaveKey: string,
    @Body() dto: UpdateActuatorDto,
  ): Promise<PostActuatorResponseDto> {
    return this.actuatorsService.updateActuators(slaveKey, dto);
  }
}
