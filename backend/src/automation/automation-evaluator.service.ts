import { Injectable, Logger } from '@nestjs/common';
import type { ActuatorCommandState } from '../actuators/dto/actuator.dto.js';
import {
  DEFAULT_AUTOMATION_RULES,
  type AutomationRulesConfig,
  type EvaluationStatus,
} from './interfaces/automation-rules.interface.js';
import type {
  EvaluationContextDto,
  EvaluationDecisionDto,
} from './dto/automation-evaluator.dto.js';

@Injectable()
export class AutomationEvaluatorService {
  private readonly logger = new Logger(AutomationEvaluatorService.name);

  /**
   * Fungsi deterministik murni untuk mengevaluasi mikroklimat sensor terhadap setpoint.
   * Tidak memiliki efek samping (side effects), tidak memanggil database, dan tidak mengirim MQTT.
   */
  evaluate(context: EvaluationContextDto): EvaluationDecisionDto {
    const config: AutomationRulesConfig = {
      ...DEFAULT_AUTOMATION_RULES,
      ...context.rulesConfig,
    };

    const evalTime = context.evaluationTime
      ? new Date(context.evaluationTime)
      : new Date();
    const evaluatedAtIso = evalTime.toISOString();

    const current = context.currentCommands;

    // =========================================================================
    // 1. Pemeriksaan Keaktifan Chamber
    // =========================================================================
    if (!context.chamberActive) {
      return {
        slaveKey: context.slaveKey,
        status: 'CHAMBER_INACTIVE',
        hasChanges: false,
        proposedCommands: { ...current },
        reasons: ['CHAMBER_INACTIVE: Kabinet dalam status nonaktif. Evaluasi otomatis dihentikan.'],
        evaluatedAt: evaluatedAtIso,
      };
    }

    // =========================================================================
    // 2. Pemeriksaan Ketersediaan Telemetri
    // =========================================================================
    // 2. Pemeriksaan Ketersediaan Telemetri
    // =========================================================================
    if (!context.telemetry) {
      const safeCommands = this.createSafeActuatorCommands(current, config);
      const hasChanges = this.haveCommandsChanged(current, safeCommands);

      return {
        slaveKey: context.slaveKey,
        status: 'FAILSAFE_INVALID_DATA',
        hasChanges,
        proposedCommands: safeCommands,
        reasons: ['FAILSAFE_INVALID_DATA: Data telemetri sensor tidak tersedia (null). Aktuator dialihkan ke status aman.'],
        evaluatedAt: evaluatedAtIso,
      };
    }

    const { telemetry } = context;

    // =========================================================================
    // 3. Pemeriksaan Data Sensor Kadaluarsa (Stale Sensor Telemetry)
    // =========================================================================
    const recordedTime = new Date(telemetry.recordedAt).getTime();
    const evalTimeMs = evalTime.getTime();

    if (Number.isNaN(recordedTime) || evalTimeMs - recordedTime > config.staleTelemetryTimeoutMs) {
      const staleSeconds = Number.isNaN(recordedTime)
        ? 'tidak valid'
        : Math.round((evalTimeMs - recordedTime) / 1000);

      const staleCommands = this.createSafeActuatorCommands(current, config);
      const hasChanges = this.haveCommandsChanged(current, staleCommands);

      return {
        slaveKey: context.slaveKey,
        status: 'FAILSAFE_STALE',
        hasChanges,
        proposedCommands: staleCommands,
        reasons: [
          `FAILSAFE_SENSOR_STALE: Data sensor kadaluarsa (${staleSeconds}s > ambang batas ${config.staleTelemetryTimeoutMs / 1000}s). Aktuator dialihkan ke status aman.`,
        ],
        evaluatedAt: evaluatedAtIso,
      };
    }

    // =========================================================================
    // 4. Pemeriksaan Validitas Nilai Fisik Sensor (Out-of-Bounds Check)
    // =========================================================================
    const { suhuAvg, kelembabanAvg, waterLevel } = telemetry;

    if (
      suhuAvg === undefined ||
      suhuAvg === null ||
      Number.isNaN(suhuAvg) ||
      suhuAvg < config.validTempMin ||
      suhuAvg > config.validTempMax
    ) {
      const safeCommands = this.createSafeActuatorCommands(current, config);
      const hasChanges = this.haveCommandsChanged(current, safeCommands);

      return {
        slaveKey: context.slaveKey,
        status: 'FAILSAFE_INVALID_DATA',
        hasChanges,
        proposedCommands: safeCommands,
        reasons: [
          `FAILSAFE_INVALID_DATA: Nilai suhu (${suhuAvg}) berada di luar rentang fisik (${config.validTempMin} - ${config.validTempMax}°C). Aktuator dialihkan ke status aman.`,
        ],
        evaluatedAt: evaluatedAtIso,
      };
    }

    if (
      kelembabanAvg === undefined ||
      kelembabanAvg === null ||
      Number.isNaN(kelembabanAvg) ||
      kelembabanAvg < config.validHumidityMin ||
      kelembabanAvg > config.validHumidityMax
    ) {
      const safeCommands = this.createSafeActuatorCommands(current, config);
      const hasChanges = this.haveCommandsChanged(current, safeCommands);

      return {
        slaveKey: context.slaveKey,
        status: 'FAILSAFE_INVALID_DATA',
        hasChanges,
        proposedCommands: safeCommands,
        reasons: [
          `FAILSAFE_INVALID_DATA: Nilai kelembaban (${kelembabanAvg}) berada di luar rentang fisik (${config.validHumidityMin} - ${config.validHumidityMax}%). Aktuator dialihkan ke status aman.`,
        ],
        evaluatedAt: evaluatedAtIso,
      };
    }

    if (
      waterLevel !== undefined &&
      waterLevel !== null &&
      (Number.isNaN(waterLevel) || waterLevel < 0 || waterLevel > 100)
    ) {
      const safeCommands = this.createSafeActuatorCommands(current, config);
      const hasChanges = this.haveCommandsChanged(current, safeCommands);

      return {
        slaveKey: context.slaveKey,
        status: 'FAILSAFE_INVALID_DATA',
        hasChanges,
        proposedCommands: safeCommands,
        reasons: [
          `FAILSAFE_INVALID_DATA: Nilai level air (${waterLevel}) tidak valid (harus 0 - 100%). Aktuator dialihkan ke status aman.`,
        ],
        evaluatedAt: evaluatedAtIso,
      };
    }

    // =========================================================================
    // 5. Pemeriksaan Ketersediaan Setpoint
    // =========================================================================
    if (!context.setpoint) {
      return {
        slaveKey: context.slaveKey,
        status: 'SETPOINT_UNAVAILABLE',
        hasChanges: false,
        proposedCommands: { ...current },
        reasons: ['SETPOINT_UNAVAILABLE: Setpoint lingkungan untuk kabinet belum dikonfigurasi.'],
        evaluatedAt: evaluatedAtIso,
      };
    }

    const { setpoint } = context;

    // =========================================================================
    // 6. Pemeriksaan Bypass Mode Manual Global
    // =========================================================================
    if (current.operatingMode === 'manual') {
      return {
        slaveKey: context.slaveKey,
        status: 'BYPASS_MANUAL',
        hasChanges: false,
        proposedCommands: { ...current },
        reasons: ['BYPASS_MANUAL: Mode operasi global chamber disetel ke MANUAL oleh pengguna.'],
        evaluatedAt: evaluatedAtIso,
      };
    }

    // =========================================================================
    // 7. Evaluasi Logika Deterministik per Aktuator
    // =========================================================================
    const proposed: ActuatorCommandState = { ...current };
    const reasons: string[] = [];

    // --- A. Lampu (1..5): Selalu Manual Only ---
    proposed.lampu1Command = current.lampu1Command;
    proposed.lampu2Command = current.lampu2Command;
    proposed.lampu3Command = current.lampu3Command;
    proposed.lampu4Command = current.lampu4Command;
    proposed.lampu5Command = current.lampu5Command;

    // --- B. Mist Maker ---
    if (current.mistMakerMode === 'manual') {
      proposed.mistMakerCommand = current.mistMakerCommand;
      reasons.push('MIST_MAKER_MANUAL: Mode individu Mist Maker adalah MANUAL.');
    } else {
      // Hard Interlock 1: Dry-Run Protection (Kekeringan Air / Ketiadaan Data Level Air)
      if (
        waterLevel === undefined ||
        waterLevel === null ||
        waterLevel < config.dryRunWaterLevelThreshold
      ) {
        proposed.mistMakerCommand = false;
        const waterReason =
          waterLevel === undefined || waterLevel === null
            ? 'INTERLOCK_UNKNOWN_WATER_LEVEL: Data level air tidak tersedia (null/undefined). Mist Maker dipaksa OFF demi keamanan dry-run.'
            : `INTERLOCK_LOW_WATER_LEVEL: Level air (${waterLevel}%) di bawah batas ambang keselamatan (<${config.dryRunWaterLevelThreshold}%). Mist Maker dipaksa OFF.`;
        reasons.push(waterReason);
      } else if (kelembabanAvg < setpoint.humidityLower - config.hysteresisHumidity) {
        proposed.mistMakerCommand = true;
        reasons.push(
          `HUMIDITY_BELOW_LOWER_BOUND: Kelembaban (${kelembabanAvg}%) di bawah batas toleransi (${setpoint.humidityLower - config.hysteresisHumidity}%). Mist Maker dinyalakan.`,
        );
      } else if (kelembabanAvg >= setpoint.humiditySetpoint + config.hysteresisHumidity) {
        proposed.mistMakerCommand = false;
        reasons.push(
          `HUMIDITY_REACHED_TARGET: Kelembaban (${kelembabanAvg}%) telah mencapai target (${setpoint.humiditySetpoint + config.hysteresisHumidity}%). Mist Maker dimatikan.`,
        );
      } else {
        // Berada di dalam pita deadband histeresis: pertahankan status sebelumnya
        proposed.mistMakerCommand = current.mistMakerCommand;
        reasons.push(
          `HUMIDITY_IN_DEADBAND: Kelembaban (${kelembabanAvg}%) dalam rentang toleransi deadband [${setpoint.humidityLower - config.hysteresisHumidity}% - ${setpoint.humiditySetpoint + config.hysteresisHumidity}%]. Status Mist Maker dipertahankan.`,
        );
      }
    }

    // --- C. Blower Sirkulasi ---
    if (current.blowerMode === 'manual') {
      proposed.blowerCommand = current.blowerCommand;
      reasons.push('BLOWER_MANUAL: Mode individu Blower adalah MANUAL.');
    } else {
      if (proposed.mistMakerCommand) {
        proposed.blowerCommand = true;
        reasons.push('BLOWER_SYNC_WITH_MIST_ON: Blower dinyalakan sinkron dengan Mist Maker untuk sirkulasi kabut.');
      } else {
        proposed.blowerCommand = false;
        reasons.push('BLOWER_OFF_MIST_INACTIVE: Mist Maker tidak aktif. Blower disetel ke OFF.');
      }
    }

    // --- D. Intake Fan ---
    const wasOverheat = current.intakeFanSpeed >= config.overheatFanSpeed;
    const wasUndercool = current.intakeFanSpeed <= config.undercoolFanSpeed && current.intakeFanSpeed > 0;

    if (current.intakeFanMode === 'manual') {
      proposed.intakeFanSpeed = current.intakeFanSpeed;
      reasons.push('INTAKE_FAN_MANUAL: Mode individu Intake Fan adalah MANUAL.');
    } else {
      if (suhuAvg > setpoint.tempUpper + config.hysteresisTemp || (wasOverheat && suhuAvg > setpoint.tempUpper)) {
        proposed.intakeFanSpeed = config.overheatFanSpeed;
        reasons.push(
          wasOverheat && suhuAvg <= setpoint.tempUpper + config.hysteresisTemp
            ? `TEMPERATURE_OVERHEAT_HOLD: Suhu (${suhuAvg}°C) masih di atas ambang pelepasan (${setpoint.tempUpper}°C). Status pendinginan kipas intake dipertahankan.`
            : `TEMPERATURE_ABOVE_UPPER_BOUND: Suhu (${suhuAvg}°C) melebihi batas atas (${setpoint.tempUpper + config.hysteresisTemp}°C). Kecepatan kipas intake disetel ke ${config.overheatFanSpeed}%.`,
        );
      } else if (suhuAvg < setpoint.tempLower - config.hysteresisTemp || (wasUndercool && suhuAvg < setpoint.tempLower)) {
        proposed.intakeFanSpeed = config.undercoolFanSpeed;
        reasons.push(
          wasUndercool && suhuAvg >= setpoint.tempLower - config.hysteresisTemp
            ? `TEMPERATURE_UNDERCOOL_HOLD: Suhu (${suhuAvg}°C) masih di bawah ambang pelepasan (${setpoint.tempLower}°C). Status sirkulasi minimum kipas intake dipertahankan.`
            : `TEMPERATURE_BELOW_LOWER_BOUND: Suhu (${suhuAvg}°C) di bawah batas bawah (${setpoint.tempLower - config.hysteresisTemp}°C). Kecepatan kipas intake disetel ke ${config.undercoolFanSpeed}%.`,
        );
      } else {
        proposed.intakeFanSpeed = setpoint.intakeFanSpeed;
        reasons.push(
          `TEMPERATURE_IN_NORMAL_RANGE: Suhu dalam rentang normal. Kecepatan kipas intake disetel ke setpoint default (${setpoint.intakeFanSpeed}%).`,
        );
      }
    }

    // --- E. Exhaust Fan ---
    const wasExhaustOverheat = current.exhaustFanSpeed >= config.overheatFanSpeed;
    const wasExhaustUndercool = current.exhaustFanSpeed <= config.undercoolFanSpeed && current.exhaustFanSpeed > 0;

    if (current.exhaustFanMode === 'manual') {
      proposed.exhaustFanSpeed = current.exhaustFanSpeed;
      reasons.push('EXHAUST_FAN_MANUAL: Mode individu Exhaust Fan adalah MANUAL.');
    } else {
      if (suhuAvg > setpoint.tempUpper + config.hysteresisTemp || (wasExhaustOverheat && suhuAvg > setpoint.tempUpper)) {
        proposed.exhaustFanSpeed = config.overheatFanSpeed;
        reasons.push(
          wasExhaustOverheat && suhuAvg <= setpoint.tempUpper + config.hysteresisTemp
            ? `TEMPERATURE_OVERHEAT_HOLD: Suhu (${suhuAvg}°C) masih di atas ambang pelepasan (${setpoint.tempUpper}°C). Status pendinginan kipas exhaust dipertahankan.`
            : `TEMPERATURE_ABOVE_UPPER_BOUND: Suhu (${suhuAvg}°C) melebihi batas atas (${setpoint.tempUpper + config.hysteresisTemp}°C). Kecepatan kipas exhaust disetel ke ${config.overheatFanSpeed}%.`,
        );
      } else if (suhuAvg < setpoint.tempLower - config.hysteresisTemp || (wasExhaustUndercool && suhuAvg < setpoint.tempLower)) {
        proposed.exhaustFanSpeed = config.undercoolFanSpeed;
        reasons.push(
          wasExhaustUndercool && suhuAvg >= setpoint.tempLower - config.hysteresisTemp
            ? `TEMPERATURE_UNDERCOOL_HOLD: Suhu (${suhuAvg}°C) masih di bawah ambang pelepasan (${setpoint.tempLower}°C). Status sirkulasi minimum kipas exhaust dipertahankan.`
            : `TEMPERATURE_BELOW_LOWER_BOUND: Suhu (${suhuAvg}°C) di bawah batas bawah (${setpoint.tempLower - config.hysteresisTemp}°C). Kecepatan kipas exhaust disetel ke ${config.undercoolFanSpeed}%.`,
        );
      } else {
        proposed.exhaustFanSpeed = setpoint.exhaustFanSpeed;
        reasons.push(
          `TEMPERATURE_IN_NORMAL_RANGE: Suhu dalam rentang normal. Kecepatan kipas exhaust disetel ke setpoint default (${setpoint.exhaustFanSpeed}%).`,
        );
      }
    }

    // =========================================================================
    // 8. Pemeriksaan Perubahan Target (Idempotency / Anti-Flapping)
    // =========================================================================
    const hasChanges = this.haveCommandsChanged(current, proposed);
    let status: EvaluationStatus = hasChanges ? 'APPLY_CHANGES' : 'NO_OP';

    if (!hasChanges) {
      const isHoldingDeadband = reasons.some((r) => r.includes('_IN_DEADBAND'));
      if (isHoldingDeadband) {
        status = 'HOLD';
        reasons.push('HOLD: Parameter lingkungan berada dalam rentang toleransi deadband histeresis. Status aktif dipertahankan.');
      } else {
        reasons.push('NO_OP: Target seluruh aktuator identik dengan status perintah yang sedang aktif.');
      }
    }

    return {
      slaveKey: context.slaveKey,
      status,
      hasChanges,
      proposedCommands: proposed,
      reasons,
      evaluatedAt: evaluatedAtIso,
    };
  }

  /**
   * Helper untuk mengonfigurasi status aman (safe-state) seluruh aktuator otomatis saat terjadi failsafe.
   */
  private createSafeActuatorCommands(
    current: ActuatorCommandState,
    config: AutomationRulesConfig,
  ): ActuatorCommandState {
    return {
      ...current,
      mistMakerCommand: current.mistMakerMode === 'auto' ? false : current.mistMakerCommand,
      blowerCommand: current.blowerMode === 'auto' ? false : current.blowerCommand,
      intakeFanSpeed: current.intakeFanMode === 'auto' ? config.undercoolFanSpeed : current.intakeFanSpeed,
      exhaustFanSpeed: current.exhaustFanMode === 'auto' ? config.undercoolFanSpeed : current.exhaustFanSpeed,
    };
  }

  /**
   * Helper untuk membandingkan apakah terdapat perbedaan fisik antara target perintah aktif dan yang diusulkan.
   */
  private haveCommandsChanged(
    current: ActuatorCommandState,
    proposed: ActuatorCommandState,
  ): boolean {
    return (
      current.mistMakerCommand !== proposed.mistMakerCommand ||
      current.blowerCommand !== proposed.blowerCommand ||
      current.intakeFanSpeed !== proposed.intakeFanSpeed ||
      current.exhaustFanSpeed !== proposed.exhaustFanSpeed ||
      current.lampu1Command !== proposed.lampu1Command ||
      current.lampu2Command !== proposed.lampu2Command ||
      current.lampu3Command !== proposed.lampu3Command ||
      current.lampu4Command !== proposed.lampu4Command ||
      current.lampu5Command !== proposed.lampu5Command
    );
  }
}
