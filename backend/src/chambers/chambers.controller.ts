import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Patch,
  Post,
  Query,
} from '@nestjs/common';
import { ChambersService } from './chambers.service.js';
import type {
  ChamberDto,
  CreateChamberDto,
  UpdateChamberDto,
} from './dto/chamber.dto.js';

@Controller('api/chambers')
export class ChambersController {
  constructor(private readonly chambersService: ChambersService) {}

  @Get()
  async getAllChambers(
    @Query('includeInactive') includeInactive?: string,
  ): Promise<ChamberDto[]> {
    const isInclude = includeInactive === 'true' || includeInactive === '1';
    return this.chambersService.getAllChambers(isInclude);
  }

  @Get(':slaveKey')
  async getChamber(
    @Param('slaveKey') slaveKey: string,
  ): Promise<ChamberDto> {
    return this.chambersService.getChamberBySlaveKey(slaveKey);
  }

  @Post()
  @HttpCode(HttpStatus.CREATED)
  async createChamber(
    @Body() dto: CreateChamberDto,
  ): Promise<ChamberDto> {
    return this.chambersService.createChamber(dto);
  }

  @Patch(':slaveKey')
  @HttpCode(HttpStatus.OK)
  async updateChamber(
    @Param('slaveKey') slaveKey: string,
    @Body() dto: UpdateChamberDto,
  ): Promise<ChamberDto> {
    return this.chambersService.updateChamber(slaveKey, dto);
  }
}
