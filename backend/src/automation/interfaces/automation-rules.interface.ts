/**
 * Interface & konfigurasi parameter aturan deterministik untuk Automation Evaluator
 */

export interface AutomationRulesConfig {
  /**
   * Toleransi histeresis suhu dalam °C (default: 0.5°C)
   */
  hysteresisTemp: number;

  /**
   * Toleransi histeresis kelembapan dalam % RH (default: 2.0%)
   */
  hysteresisHumidity: number;

  /**
   * Batas minimum persentase air tangki untuk mengizinkan Mist Maker beroperasi (default: 20%)
   */
  dryRunWaterLevelThreshold: number;

  /**
   * Batas waktu kadaluarsa data telemetri dalam milidetik (default: 30000 ms = 30 detik)
   */
  staleTelemetryTimeoutMs: number;

  /**
   * Kecepatan kipas (intake & exhaust) saat suhu melampaui batas atas (tempUpper + hysteresis) (default: 100%)
   */
  overheatFanSpeed: number;

  /**
   * Kecepatan kipas saat suhu di bawah batas bawah (tempLower - hysteresis) (default: 20%)
   */
  undercoolFanSpeed: number;

  /**
   * Rentang suhu fisik yang dianggap valid (°C)
   */
  validTempMin: number;
  validTempMax: number;

  /**
   * Rentang kelembapan fisik yang dianggap valid (% RH)
   */
  validHumidityMin: number;
  validHumidityMax: number;
}

export const DEFAULT_AUTOMATION_RULES: AutomationRulesConfig = {
  hysteresisTemp: 0.5,
  hysteresisHumidity: 2.0,
  dryRunWaterLevelThreshold: 20,
  staleTelemetryTimeoutMs: 30000,
  overheatFanSpeed: 100,
  undercoolFanSpeed: 20,
  validTempMin: 0.0,
  validTempMax: 60.0,
  validHumidityMin: 0.0,
  validHumidityMax: 100.0,
};

export type EvaluationStatus =
  | 'APPLY_CHANGES'
  | 'NO_OP'
  | 'HOLD'
  | 'BYPASS_MANUAL'
  | 'FAILSAFE_STALE'
  | 'FAILSAFE_INVALID_DATA'
  | 'CHAMBER_INACTIVE'
  | 'SETPOINT_UNAVAILABLE';
