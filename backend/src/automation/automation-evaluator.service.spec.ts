import { describe, expect, it } from 'vitest';
import { AutomationEvaluatorService } from './automation-evaluator.service.js';
import type { ActuatorCommandState } from '../actuators/dto/actuator.dto.js';
import type { SetpointResponseDto } from '../setpoints/dto/setpoint.dto.js';
import type { EvaluationContextDto } from './dto/automation-evaluator.dto.js';

describe('AutomationEvaluatorService (Deterministic Rule-Based Evaluator)', () => {
  const service = new AutomationEvaluatorService();

  const mockSetpoint: SetpointResponseDto = {
    slaveKey: 'slave1',
    tempSetpoint: 28.0,
    tempLower: 26.0,
    tempUpper: 30.0,
    humiditySetpoint: 85,
    humidityLower: 80,
    humidityUpper: 90,
    lightSetpoint: 7000,
    lightLower: 6000,
    lightUpper: 8000,
    intakeFanSpeed: 60,
    exhaustFanSpeed: 50,
    blowerDelay: 60,
    mistOff: 50,
    updatedAt: new Date().toISOString(),
  };

  const createInitialCommands = (
    overrides?: Partial<ActuatorCommandState>,
  ): ActuatorCommandState => ({
    operatingMode: 'auto',
    mistMakerMode: 'auto',
    mistMakerCommand: false,
    blowerMode: 'auto',
    blowerCommand: false,
    intakeFanMode: 'auto',
    intakeFanSpeed: 60,
    exhaustFanMode: 'auto',
    exhaustFanSpeed: 50,
    lampu1Command: false,
    lampu2Command: false,
    lampu3Command: false,
    lampu4Command: false,
    lampu5Command: false,
    updatedAt: new Date().toISOString(),
    ...overrides,
  });

  const now = new Date('2026-10-19T12:00:00.000Z');

  // ===========================================================================
  // 1. Pengujian Chamber Nonaktif
  // ===========================================================================
  describe('Chamber Inactive', () => {
    it('mengembalikan status CHAMBER_INACTIVE dan hasChanges: false jika chamberActive = false', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: false,
        telemetry: {
          suhuAvg: 24.0,
          kelembabanAvg: 70.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands(),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('CHAMBER_INACTIVE');
      expect(result.hasChanges).toBe(false);
      expect(result.reasons[0]).toContain('CHAMBER_INACTIVE');
      expect(result.proposedCommands).toEqual(context.currentCommands);
    });
  });

  // ===========================================================================
  // 2. Pengujian Ketersediaan Telemetri & Data Tidak Valid
  // ===========================================================================
  describe('Invalid Data & Missing Telemetry', () => {
    it('mengembalikan FAILSAFE_INVALID_DATA jika telemetry bernilai null dan mengamankan aktuator', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: null,
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true,
          blowerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('FAILSAFE_INVALID_DATA');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.blowerCommand).toBe(false);
      expect(result.proposedCommands.intakeFanSpeed).toBe(20);
      expect(result.reasons[0]).toContain('Data telemetri sensor tidak tersedia');
    });

    it('mengembalikan FAILSAFE_INVALID_DATA jika suhu bernilai NaN atau di luar batas fisik', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 85.0, // di luar batas 0-60°C
          kelembabanAvg: 82.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: false,
          blowerCommand: false,
          intakeFanSpeed: 20,
          exhaustFanSpeed: 20,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('FAILSAFE_INVALID_DATA');
      expect(result.hasChanges).toBe(false);
      expect(result.reasons[0]).toContain('Nilai suhu (85) berada di luar rentang fisik');
    });

    it('mengembalikan FAILSAFE_INVALID_DATA jika kelembaban bernilai di luar 0-100%', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 110.0, // di luar 100%
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: false,
          blowerCommand: false,
          intakeFanSpeed: 20,
          exhaustFanSpeed: 20,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('FAILSAFE_INVALID_DATA');
      expect(result.hasChanges).toBe(false);
      expect(result.reasons[0]).toContain('Nilai kelembaban (110) berada di luar rentang fisik');
    });

    it('mengembalikan FAILSAFE_INVALID_DATA dan mematikan Mist Maker jika waterLevel tidak valid (< 0 atau > 100)', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 82.0,
          waterLevel: -5,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true, // Mist maker sebelumnya aktif
          blowerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('FAILSAFE_INVALID_DATA');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.blowerCommand).toBe(false);
      expect(result.reasons[0]).toContain('Nilai level air (-5) tidak valid');
    });
  });

  // ===========================================================================
  // 3. Pengujian Sensor Kadaluarsa (Stale Sensor Telemetry)
  // ===========================================================================
  describe('Stale Sensor Telemetry', () => {
    it('mengembalikan FAILSAFE_STALE dan mematikan aktuator pembuat kelembaban jika selisih waktu > 30s', () => {
      const staleRecordedTime = new Date('2026-10-19T11:59:15.000Z'); // 45 detik yang lalu

      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 75.0,
          waterLevel: 80,
          recordedAt: staleRecordedTime.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true,
          blowerCommand: true,
          intakeFanSpeed: 60,
          exhaustFanSpeed: 50,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('FAILSAFE_STALE');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.blowerCommand).toBe(false);
      expect(result.proposedCommands.intakeFanSpeed).toBe(20); // safe undercool speed
      expect(result.proposedCommands.exhaustFanSpeed).toBe(20);
      expect(result.reasons[0]).toContain('FAILSAFE_SENSOR_STALE');
    });
  });

  // ===========================================================================
  // 4. Pengujian Ketersediaan Setpoint
  // ===========================================================================
  describe('Setpoint Unavailable', () => {
    it('mengembalikan SETPOINT_UNAVAILABLE jika setpoint bernilai null', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 85.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: null,
        currentCommands: createInitialCommands(),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('SETPOINT_UNAVAILABLE');
      expect(result.hasChanges).toBe(false);
      expect(result.reasons[0]).toContain('SETPOINT_UNAVAILABLE');
    });
  });

  // ===========================================================================
  // 5. Pengujian Mode Manual (Bypass & Override)
  // ===========================================================================
  describe('Manual Mode Isolation', () => {
    it('mengembalikan BYPASS_MANUAL jika operatingMode global adalah manual', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 35.0, // sangat panas
          kelembabanAvg: 50.0, // sangat kering
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          operatingMode: 'manual',
          mistMakerCommand: false,
          intakeFanSpeed: 40,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('BYPASS_MANUAL');
      expect(result.hasChanges).toBe(false);
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.intakeFanSpeed).toBe(40);
    });

    it('mempertahankan aktuator individual yang bermode manual meskipun operatingMode global auto', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 60.0, // di bawah batas, seharusnya mist on
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          operatingMode: 'auto',
          mistMakerMode: 'manual', // manual override
          mistMakerCommand: false,
          intakeFanMode: 'manual',
          intakeFanSpeed: 75,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      // Mist Maker dan Intake Fan manual tidak diubah
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.intakeFanSpeed).toBe(75);
      expect(result.reasons.some((r) => r.includes('MIST_MAKER_MANUAL'))).toBe(true);
      expect(result.reasons.some((r) => r.includes('INTAKE_FAN_MANUAL'))).toBe(true);
    });

    it('tidak pernah memodifikasi sakelar lampu secara otomatis', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 85.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          lampu1Command: true,
          lampu2Command: false,
          lampu3Command: true,
          lampu4Command: false,
          lampu5Command: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.proposedCommands.lampu1Command).toBe(true);
      expect(result.proposedCommands.lampu2Command).toBe(false);
      expect(result.proposedCommands.lampu3Command).toBe(true);
      expect(result.proposedCommands.lampu4Command).toBe(false);
      expect(result.proposedCommands.lampu5Command).toBe(true);
    });
  });

  // ===========================================================================
  // 6. Pengujian Mode AUTO (Kendali Mikroklimat & Histeresis)
  // ===========================================================================
  describe('Mode AUTO Microclimate Evaluation', () => {
    it('menyalakan Mist Maker dan Blower saat kelembaban di bawah batas bawah (RH < lower - H_rh)', () => {
      // humidityLower = 80, hysteresis = 2.0 -> threshold = 78.0
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0, // normal
          kelembabanAvg: 77.5, // < 78.0
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: false,
          blowerCommand: false,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('APPLY_CHANGES');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.mistMakerCommand).toBe(true);
      expect(result.proposedCommands.blowerCommand).toBe(true); // sinkron dengan mist maker
      expect(result.reasons.some((r) => r.includes('HUMIDITY_BELOW_LOWER_BOUND'))).toBe(true);
      expect(result.reasons.some((r) => r.includes('BLOWER_SYNC_WITH_MIST_ON'))).toBe(true);
    });

    it('mematikan Mist Maker saat kelembaban mencapai target + histeresis (RH >= target + H_rh)', () => {
      // humiditySetpoint = 85, hysteresis = 2.0 -> threshold = 87.0
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 87.5, // >= 87.0
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true,
          blowerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('APPLY_CHANGES');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.proposedCommands.blowerCommand).toBe(false);
      expect(result.reasons.some((r) => r.includes('HUMIDITY_REACHED_TARGET'))).toBe(true);
    });

    it('mempertahankan status Mist Maker saat nilai berada di dalam deadband histeresis (status: HOLD)', () => {
      // Lower = 80, H_rh = 2 -> band adalah [78.0 - 87.0]
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 81.0, // di dalam deadband
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true, // sebelumnya aktif
          blowerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('HOLD');
      expect(result.hasChanges).toBe(false);
      expect(result.proposedCommands.mistMakerCommand).toBe(true);
      expect(result.reasons.some((r) => r.includes('HUMIDITY_IN_DEADBAND'))).toBe(true);
      expect(result.reasons.some((r) => r.includes('HOLD'))).toBe(true);
    });

    it('menaikkan kecepatan kipas ke 100% saat suhu melampaui batas atas (T > tempUpper + H_temp)', () => {
      // tempUpper = 30.0, H_temp = 0.5 -> threshold = 30.5°C
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 31.2, // > 30.5°C
          kelembabanAvg: 85.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          intakeFanSpeed: 60,
          exhaustFanSpeed: 50,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('APPLY_CHANGES');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.intakeFanSpeed).toBe(100);
      expect(result.proposedCommands.exhaustFanSpeed).toBe(100);
      expect(result.reasons.some((r) => r.includes('TEMPERATURE_ABOVE_UPPER_BOUND'))).toBe(true);
    });

    it('menurunkan kecepatan kipas ke 20% saat suhu di bawah batas bawah (T < tempLower - H_temp)', () => {
      // tempLower = 26.0, H_temp = 0.5 -> threshold = 25.5°C
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 24.8, // < 25.5°C
          kelembabanAvg: 85.0,
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          intakeFanSpeed: 60,
          exhaustFanSpeed: 50,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('APPLY_CHANGES');
      expect(result.hasChanges).toBe(true);
      expect(result.proposedCommands.intakeFanSpeed).toBe(20);
      expect(result.proposedCommands.exhaustFanSpeed).toBe(20);
      expect(result.reasons.some((r) => r.includes('TEMPERATURE_BELOW_LOWER_BOUND'))).toBe(true);
    });
  });

  // ===========================================================================
  // 7. Pengujian Safety Interlock: Dry-Run Protection (Level Air Rendah / Hilang)
  // ===========================================================================
  describe('Dry-Run Protection (Water Level < 20% & Missing Water Level)', () => {
    it('memaksa Mist Maker tetap OFF jika level air < 20% meskipun kelembaban sangat rendah', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 50.0, // sangat kering, butuh mist maker
          waterLevel: 15, // < 20% bahaya kekeringan
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.reasons.some((r) => r.includes('INTERLOCK_LOW_WATER_LEVEL'))).toBe(true);
    });

    it('memaksa Mist Maker tetap OFF jika waterLevel null atau undefined (data air tidak tersedia)', () => {
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 50.0, // sangat kering, butuh mist maker
          waterLevel: undefined, // data level air tidak tersedia
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: true,
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.proposedCommands.mistMakerCommand).toBe(false);
      expect(result.reasons.some((r) => r.includes('INTERLOCK_UNKNOWN_WATER_LEVEL'))).toBe(true);
    });
  });

  // ===========================================================================
  // 8. Pengujian Kondisi Tanpa Perubahan Target (NO_OP Idempotency)
  // ===========================================================================
  describe('NO_OP Idempotency', () => {
    it('mengembalikan status NO_OP dan hasChanges: false jika hasil evaluasi sama persis dengan target aktif dan tidak berada di holding deadband', () => {
      // Kondisi normal: suhu 28.0°C (target setpoint), kelembaban 88% (mencapai target > 87%), water level 80%
      const context: EvaluationContextDto = {
        slaveKey: 'slave1',
        chamberActive: true,
        telemetry: {
          suhuAvg: 28.0,
          kelembabanAvg: 88.0, // target kelembaban sudah tercapai (mist off)
          waterLevel: 80,
          recordedAt: now.toISOString(),
        },
        setpoint: mockSetpoint,
        currentCommands: createInitialCommands({
          mistMakerCommand: false,
          blowerCommand: false,
          intakeFanSpeed: 60, // setpoint default
          exhaustFanSpeed: 50, // setpoint default
        }),
        evaluationTime: now,
      };

      const result = service.evaluate(context);

      expect(result.status).toBe('NO_OP');
      expect(result.hasChanges).toBe(false);
      expect(result.reasons.some((r) => r.includes('NO_OP'))).toBe(true);
      expect(result.proposedCommands).toEqual(context.currentCommands);
    });
  });
});
