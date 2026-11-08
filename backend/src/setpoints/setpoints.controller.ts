import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Patch,
} from '@nestjs/common';
import { SetpointsService } from './setpoints.service.js';
import type {
  SetpointResponseDto,
  UpdateSetpointDto,
} from './dto/setpoint.dto.js';

@Controller('api/chambers/:slaveKey/setpoints')
export class SetpointsController {
  constructor(private readonly setpointsService: SetpointsService) {}

  @Get()
  async getSetpoints(
    @Param('slaveKey') slaveKey: string,
  ): Promise<SetpointResponseDto> {
    return this.setpointsService.getSetpoints(slaveKey);
  }

  @Patch()
  @HttpCode(HttpStatus.OK)
  async updateSetpoints(
    @Param('slaveKey') slaveKey: string,
    @Body() dto: UpdateSetpointDto,
  ): Promise<SetpointResponseDto> {
    return this.setpointsService.updateSetpoints(slaveKey, dto);
  }
}
