/**
 * Tipe data dan fungsi validasi untuk payload telemetri MQTT dari ESP32 (Universal: Flat R6.16 & Nested).
 */

export interface ValidatedSensorValidity {
  aht20: boolean;
  bh1750: boolean;
  soilMoisture: boolean;
}

export interface ValidatedActuatorModes {
  mistMaker: 'AUTO' | 'MANUAL' | null;
  ledHeater: 'AUTO' | 'MANUAL' | null;
  fan: 'AUTO' | 'MANUAL' | null;
}

export interface ValidatedControllerState {
  mode: 'AUTO' | 'MANUAL' | 'MIXED';
  state: string;
  safetyOverride: boolean;
  physicalOutputsEnabled?: boolean | null;
  mistCooldownRemainingSec?: number | null;
  mistOnElapsedSec?: number | null;
  actuatorModes?: ValidatedActuatorModes;
}

export interface ValidatedRequestedActuators {
  ledHeater: boolean | null;
  mistMaker: boolean | null;
  fanSpeed: number | null;
}

export interface ValidatedSensorData {
  suhu1: number | null;
  suhu2: number | null;
  suhuAvg: number | null;
  kelembaban1: number | null;
  kelembaban2: number | null;
  kelembabanAvg: number | null;
  cahayaRawClear: number | null;
  waterLevel: number | null;
  // Schema v2 hardware fields
  lightLux?: number | null;
  soilMoistureRaw?: number | null;
  soilMoisturePercent?: number | null;
}

export interface ValidatedSpectralData {
  f1_415nm: number | null;
  f2_445nm: number | null;
  f3_480nm: number | null;
  f4_515nm: number | null;
  f5_555nm: number | null;
  f6_590nm: number | null;
  f7_630nm: number | null;
  f8_680nm: number | null;
  clearChannel: number | null;
  nirChannel: number | null;
}

export interface ValidatedActuatorFeedback {
  mistMakerState: boolean;
  blowerState: boolean;
  intakeFanSpeed: number;
  exhaustFanSpeed: number;
  lampu1State: boolean;
  lampu2State: boolean;
  lampu3State: boolean;
  lampu4State: boolean;
  lampu5State: boolean;
  // Schema v2 hardware fields
  ledHeaterState?: boolean;
  fanSpeed?: number;
}

export interface ValidatedTelemetry {
  slaveKey: string;
  schemaVersion?: 1 | 2;
  timestamp?: number;
  sensor: ValidatedSensorData;
  sensorValid?: ValidatedSensorValidity;
  spectral: ValidatedSpectralData;
  actuator?: ValidatedActuatorFeedback;
  actuatorRequested?: ValidatedRequestedActuators;
  controller?: ValidatedControllerState;
}

export const FLAT_SENSOR_SIGNATURE_KEYS = [
  'suhu1',
  'suhu2',
  'suhu_avg',
  'kelembaban1',
  'kelembaban2',
  'kelembaban_avg',
  'water_level',
  'clear',
  'nir',
  'F1_415nm',
  'F2_445nm',
  'F3_480nm',
  'F4_515nm',
  'F5_555nm',
  'F6_590nm',
  'F7_630nm',
  'F8_680nm',
];

/**
 * Mendeteksi apakah payload berupa flat JSON telemetri yang memuat field sensor
 */
export function isFlatTelemetry(json: Record<string, unknown>): boolean {
  return FLAT_SENSOR_SIGNATURE_KEYS.some((key) => key in json);
}

/**
 * Validasi dan parse payload telemetri MQTT (Universal: Nested JSON & Flat JSON).
 * Mengembalikan objek ValidatedTelemetry jika valid, atau melempar Error jika malformed/invalid.
 */
export function validateTelemetryPayload(
  payloadRaw: Buffer | string,
  expectedSlaveKey?: string,
): ValidatedTelemetry {
  const text = typeof payloadRaw === 'string' ? payloadRaw : payloadRaw.toString('utf-8');

  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch (err: unknown) {
    const msg = err instanceof Error ? err.message : String(err);
    throw new Error(`JSON malformed: ${msg}`);
  }

  if (!json || typeof json !== 'object' || Array.isArray(json)) {
    throw new Error('Payload harus berupa JSON object');
  }

  const root = json as Record<string, unknown>;

  // Branch 0: Format Firmware Prototype Hardware v2 (schema_version === 2)
  if (root['schema_version'] === 2) {
    return parseSchemaV2Telemetry(root, expectedSlaveKey);
  }

  // Branch 1: Format Nested JSON dengan key "GerminationChamber"
  if ('GerminationChamber' in root) {
    return parseNestedTelemetry(root, expectedSlaveKey);
  }

  // Branch 2: Format Flat JSON R6.16
  if (isFlatTelemetry(root)) {
    return parseFlatTelemetry(root, expectedSlaveKey ?? 'slave1');
  }

  throw new Error("Payload tidak memiliki root object 'GerminationChamber', bukan schema_version 2, dan tidak memiliki tanda tangan telemetri flat sensor valid");
}

function parseSchemaV2Telemetry(
  root: Record<string, unknown>,
  expectedSlaveKey?: string,
): ValidatedTelemetry {
  const payloadSlaveKey = typeof root['slaveKey'] === 'string' ? root['slaveKey'].trim() : undefined;
  const slaveKey = payloadSlaveKey || expectedSlaveKey;

  const slavePattern = /^slave[1-9]\d*$/;
  if (!slaveKey || !slavePattern.test(slaveKey)) {
    throw new Error(`slaveKey '${slaveKey ?? ''}' tidak valid pada payload schema v2`);
  }
  if (expectedSlaveKey && payloadSlaveKey && expectedSlaveKey !== payloadSlaveKey) {
    throw new Error(`slaveKey mismatch pada payload schema v2: topik=${expectedSlaveKey}, payload=${payloadSlaveKey}`);
  }

  const sensorObj = root['sensor'];
  if (!sensorObj || typeof sensorObj !== 'object' || Array.isArray(sensorObj)) {
    throw new Error("Bagian 'sensor' wajib ada dan berupa objek pada payload schema v2");
  }
  const s = sensorObj as Record<string, unknown>;

  const temperature = parseStrictDouble(s['temperature'], 'sensor.temperature', false);
  const humidity = parseStrictDouble(s['humidity'], 'sensor.humidity', false);
  const lightLux = parseStrictDouble(s['light_lux'], 'sensor.light_lux', false);
  const soilRaw = parseStrictNonNegativeInt(s['soil_moisture_raw'], 'sensor.soil_moisture_raw', false);
  const soilPercent = parseStrictDouble(s['soil_moisture_percent'], 'sensor.soil_moisture_percent', false);

  if (lightLux !== null && lightLux < 0) {
    throw new Error(`sensor.light_lux (${lightLux}) tidak boleh negatif`);
  }
  if (soilRaw !== null && soilRaw > 4095) {
    throw new Error(`sensor.soil_moisture_raw (${soilRaw}) di luar rentang ADC 12-bit (0-4095)`);
  }
  if (soilPercent !== null && (soilPercent < 0 || soilPercent > 100)) {
    throw new Error(`sensor.soil_moisture_percent (${soilPercent}) di luar rentang 0-100%`);
  }

  // Validasi sensor_valid
  let sensorValid: ValidatedSensorValidity = {
    aht20: temperature !== null && humidity !== null,
    bh1750: lightLux !== null,
    soilMoisture: soilRaw !== null,
  };
  const validObj = root['sensor_valid'];
  if (validObj && typeof validObj === 'object' && !Array.isArray(validObj)) {
    const v = validObj as Record<string, unknown>;
    sensorValid = {
      aht20: parseStrictBool(v['aht20'], 'sensor_valid.aht20') ?? sensorValid.aht20,
      bh1750: parseStrictBool(v['bh1750'], 'sensor_valid.bh1750') ?? sensorValid.bh1750,
      soilMoisture: parseStrictBool(v['soil_moisture'], 'sensor_valid.soil_moisture') ?? sensorValid.soilMoisture,
    };
  }

  // Validasi actuator (3 physical channels: led_heater, mist_maker, fan_speed)
  let actuatorFeedback: ValidatedActuatorFeedback | undefined;
  const actObj = root['actuator'];
  if (actObj && typeof actObj === 'object' && !Array.isArray(actObj)) {
    const a = actObj as Record<string, unknown>;
    const ledHeater = parseStrictBool(a['led_heater'], 'actuator.led_heater') ?? false;
    const mistMaker = parseStrictBool(a['mist_maker'], 'actuator.mist_maker') ?? false;
    const rawFan = parseStrictNonNegativeInt(a['fan_speed'], 'actuator.fan_speed', false) ?? 0;
    if (rawFan > 100) {
      throw new Error(`actuator.fan_speed (${rawFan}) di luar rentang 0-100%`);
    }

    actuatorFeedback = {
      mistMakerState: mistMaker,
      ledHeaterState: ledHeater,
      fanSpeed: rawFan,
      // Backward-compatible legacy columns
      blowerState: false,
      intakeFanSpeed: rawFan,
      exhaustFanSpeed: rawFan,
      lampu1State: ledHeater,
      lampu2State: false,
      lampu3State: false,
      lampu4State: false,
      lampu5State: false,
    };
  }

  // Validasi actuator_requested (target yang diminta controller — terpisah dari output fisik!)
  let actuatorRequested: ValidatedRequestedActuators | undefined;
  const reqObj = root['actuator_requested'];
  if (reqObj !== undefined && reqObj !== null) {
    if (typeof reqObj !== 'object' || Array.isArray(reqObj)) {
      throw new Error("Field 'actuator_requested' harus berupa JSON object");
    }
    const r = reqObj as Record<string, unknown>;
    const reqLed = parseStrictBool(r['led_heater'], 'actuator_requested.led_heater');
    const reqMist = parseStrictBool(r['mist_maker'], 'actuator_requested.mist_maker');
    const reqFan = parseStrictNonNegativeInt(r['fan_speed'], 'actuator_requested.fan_speed', false);
    if (reqFan !== null && reqFan > 100) {
      throw new Error(`actuator_requested.fan_speed (${reqFan}) di luar rentang 0-100%`);
    }
    actuatorRequested = {
      ledHeater: reqLed,
      mistMaker: reqMist,
      fanSpeed: reqFan,
    };
  }

  // Validasi controller state
  let controllerState: ValidatedControllerState | undefined;
  const ctrlObj = root['controller'];
  if (ctrlObj !== undefined && ctrlObj !== null) {
    if (typeof ctrlObj !== 'object' || Array.isArray(ctrlObj)) {
      throw new Error("Field 'controller' harus berupa JSON object");
    }
    const c = ctrlObj as Record<string, unknown>;
    const rawMode = typeof c['mode'] === 'string' ? c['mode'].trim().toUpperCase() : 'AUTO';
    if (rawMode !== 'AUTO' && rawMode !== 'MANUAL' && rawMode !== 'MIXED') {
      throw new Error(`controller.mode '${String(c['mode'])}' tidak valid (harus AUTO, MANUAL, atau MIXED)`);
    }
    const rawState = typeof c['state'] === 'string' && c['state'].trim().length > 0
      ? c['state'].trim().toUpperCase()
      : 'NORMAL';
    const safetyOverride = parseStrictBool(c['safety_override'], 'controller.safety_override') ?? false;
    const hasPhysicalOutputsEnabled = 'physical_outputs_enabled' in c;
    const physicalOutputsEnabled = hasPhysicalOutputsEnabled
      ? parseStrictBool(c['physical_outputs_enabled'], 'controller.physical_outputs_enabled')
      : undefined;

    const hasMistCooldown = 'mist_cooldown_remaining_sec' in c;
    const mistCooldownRemainingSec = hasMistCooldown
      ? parseStrictNonNegativeInt(c['mist_cooldown_remaining_sec'], 'controller.mist_cooldown_remaining_sec', false)
      : undefined;
    if (mistCooldownRemainingSec !== undefined && mistCooldownRemainingSec !== null && mistCooldownRemainingSec > 65535) {
      throw new Error(`controller.mist_cooldown_remaining_sec (${mistCooldownRemainingSec}) melebihi batas SMALLINT UNSIGNED (65535)`);
    }

    const hasMistElapsed = 'mist_on_elapsed_sec' in c;
    const mistOnElapsedSec = hasMistElapsed
      ? parseStrictNonNegativeInt(c['mist_on_elapsed_sec'], 'controller.mist_on_elapsed_sec', false)
      : undefined;
    if (mistOnElapsedSec !== undefined && mistOnElapsedSec !== null && mistOnElapsedSec > 65535) {
      throw new Error(`controller.mist_on_elapsed_sec (${mistOnElapsedSec}) melebihi batas SMALLINT UNSIGNED (65535)`);
    }

    let actuatorModes: ValidatedActuatorModes | undefined;
    const modesObj = c['actuator_modes'];
    if (modesObj !== undefined && modesObj !== null) {
      if (typeof modesObj !== 'object' || Array.isArray(modesObj)) {
        throw new Error("Field 'controller.actuator_modes' harus berupa JSON object");
      }
      const m = modesObj as Record<string, unknown>;
      const parseModeField = (v: unknown, fieldName: string): 'AUTO' | 'MANUAL' | null => {
        if (v === undefined || v === null) {
          return null;
        }
        if (typeof v !== 'string') {
          throw new Error(`Field '${fieldName}' harus berupa string 'AUTO' atau 'MANUAL'`);
        }
        const normalized = v.trim().toUpperCase();
        if (normalized !== 'AUTO' && normalized !== 'MANUAL') {
          throw new Error(`Field '${fieldName}' tidak valid ('${v}'). Nilai yang didukung: AUTO atau MANUAL`);
        }
        return normalized;
      };
      actuatorModes = {
        mistMaker: parseModeField(m['mist_maker'], 'controller.actuator_modes.mist_maker'),
        ledHeater: parseModeField(m['led_heater'], 'controller.actuator_modes.led_heater'),
        fan: parseModeField(m['fan'], 'controller.actuator_modes.fan'),
      };
    }

    controllerState = {
      mode: rawMode,
      state: rawState,
      safetyOverride,
      ...(hasPhysicalOutputsEnabled ? { physicalOutputsEnabled } : {}),
      ...(hasMistCooldown ? { mistCooldownRemainingSec } : {}),
      ...(hasMistElapsed ? { mistOnElapsedSec } : {}),
      ...(actuatorModes !== undefined ? { actuatorModes } : {}),
    };
  }

  const timestamp = parseStrictNonNegativeInt(root['timestamp'], 'timestamp', false) ?? undefined;
  const effectiveTemp = sensorValid.aht20 ? temperature : null;
  const effectiveHum = sensorValid.aht20 ? humidity : null;
  const effectiveLux = sensorValid.bh1750 ? lightLux : null;
  const effectiveSoilRaw = sensorValid.soilMoisture ? soilRaw : null;
  const effectiveSoilPct = sensorValid.soilMoisture ? soilPercent : null;

  return {
    slaveKey,
    schemaVersion: 2,
    timestamp,
    sensor: {
      suhu1: effectiveTemp,
      suhu2: null,
      suhuAvg: effectiveTemp,
      kelembaban1: effectiveHum,
      kelembaban2: null,
      kelembabanAvg: effectiveHum,
      cahayaRawClear: effectiveLux !== null ? Math.round(effectiveLux) : null,
      waterLevel: null,
      lightLux: effectiveLux,
      soilMoistureRaw: effectiveSoilRaw,
      soilMoisturePercent: effectiveSoilPct,
    },
    sensorValid,
    spectral: {
      f1_415nm: null,
      f2_445nm: null,
      f3_480nm: null,
      f4_515nm: null,
      f5_555nm: null,
      f6_590nm: null,
      f7_630nm: null,
      f8_680nm: null,
      clearChannel: effectiveLux !== null ? Math.round(effectiveLux) : null,
      nirChannel: null,
    },
    actuator: actuatorFeedback,
    ...(actuatorRequested ? { actuatorRequested } : {}),
    controller: controllerState,
  };
}

function parseNestedTelemetry(
  root: Record<string, unknown>,
  expectedSlaveKey?: string,
): ValidatedTelemetry {
  const chamberGroup = root['GerminationChamber'];
  if (!chamberGroup || typeof chamberGroup !== 'object' || Array.isArray(chamberGroup)) {
    throw new Error("Payload tidak memiliki root object 'GerminationChamber'");
  }

  const chamberMap = chamberGroup as Record<string, unknown>;
  const slaveKeys = Object.keys(chamberMap);
  if (slaveKeys.length === 0) {
    throw new Error("Objek 'GerminationChamber' kosong");
  }

  let slaveKey = expectedSlaveKey;
  if (!slaveKey || !(slaveKey in chamberMap)) {
    slaveKey = slaveKeys[0];
  }

  const slaveData = chamberMap[slaveKey];
  if (!slaveData || typeof slaveData !== 'object' || Array.isArray(slaveData)) {
    throw new Error(`Data untuk slaveKey '${slaveKey}' tidak ditemukan dalam payload`);
  }

  const slavePattern = /^slave[1-9]\d*$/;
  if (!slavePattern.test(slaveKey)) {
    throw new Error(`slaveKey '${slaveKey}' tidak valid. Harus menggunakan format 'slave1', 'slave2', dst.`);
  }

  const slaveObj = slaveData as Record<string, unknown>;
  const sensorObj = slaveObj['sensor'];
  if (!sensorObj || typeof sensorObj !== 'object' || Array.isArray(sensorObj)) {
    throw new Error(`Bagian 'sensor' hilang atau tidak valid untuk slave '${slaveKey}'`);
  }

  const s = sensorObj as Record<string, unknown>;

  // Validasi nilai sensor
  const suhu1 = parseStrictDouble(s['suhu1'], 'sensor.suhu1', false);
  const suhu2 = parseStrictDouble(s['suhu2'], 'sensor.suhu2', false);
  const explicitSuhuAvg = parseStrictDouble(s['suhu_avg'], 'sensor.suhu_avg', false);
  const kelembaban1 = parseStrictDouble(s['kelembaban1'], 'sensor.kelembaban1', false);
  const kelembaban2 = parseStrictDouble(s['kelembaban2'], 'sensor.kelembaban2', false);
  const explicitKelembabanAvg = parseStrictDouble(s['kelembaban_avg'], 'sensor.kelembaban_avg', false);
  const waterLevel = parseStrictDouble(s['water_level'], 'sensor.water_level', false);

  if (waterLevel !== null && (waterLevel < 0 || waterLevel > 100)) {
    throw new Error(`sensor.water_level (${waterLevel}) berada di luar rentang 0-100%`);
  }

  const suhuAvg = computeAverage(explicitSuhuAvg, suhu1, suhu2);
  const kelembabanAvg = computeAverage(explicitKelembabanAvg, kelembaban1, kelembaban2);

  // Validasi cahaya & spektral AS7341
  let clearChannel: number | null = null;
  let nirChannel: number | null = null;
  let f1: number | null = null;
  let f2: number | null = null;
  let f3: number | null = null;
  let f4: number | null = null;
  let f5: number | null = null;
  let f6: number | null = null;
  let f7: number | null = null;
  let f8: number | null = null;

  const cahayaObj = s['cahaya'];
  if (cahayaObj && typeof cahayaObj === 'object' && !Array.isArray(cahayaObj)) {
    const c = cahayaObj as Record<string, unknown>;
    clearChannel = parseStrictNonNegativeInt(c['clear'], 'sensor.cahaya.clear', false);
    nirChannel = parseStrictNonNegativeInt(c['nir'], 'sensor.cahaya.nir', false);
    f1 = parseStrictNonNegativeInt(c['F1_415nm'] ?? c['f1_415nm'], 'sensor.cahaya.F1_415nm', false);
    f2 = parseStrictNonNegativeInt(c['F2_445nm'] ?? c['f2_445nm'], 'sensor.cahaya.F2_445nm', false);
    f3 = parseStrictNonNegativeInt(c['F3_480nm'] ?? c['f3_480nm'], 'sensor.cahaya.F3_480nm', false);
    f4 = parseStrictNonNegativeInt(c['F4_515nm'] ?? c['f4_515nm'], 'sensor.cahaya.F4_515nm', false);
    f5 = parseStrictNonNegativeInt(c['F5_555nm'] ?? c['f5_555nm'], 'sensor.cahaya.F5_555nm', false);
    f6 = parseStrictNonNegativeInt(c['F6_590nm'] ?? c['f6_590nm'], 'sensor.cahaya.F6_590nm', false);
    f7 = parseStrictNonNegativeInt(c['F7_630nm'] ?? c['f7_630nm'], 'sensor.cahaya.F7_630nm', false);
    f8 = parseStrictNonNegativeInt(c['F8_680nm'] ?? c['f8_680nm'], 'sensor.cahaya.F8_680nm', false);
  }

  // Validasi feedback aktuator
  let actuatorFeedback: ValidatedActuatorFeedback | undefined;
  const actuatorRaw = slaveObj['aktuator'] ?? slaveObj['actuator'];
  if (actuatorRaw && typeof actuatorRaw === 'object' && !Array.isArray(actuatorRaw)) {
    const act = actuatorRaw as Record<string, unknown>;
    const rawMist = parseStrictBool(act['mist_maker'], 'aktuator.mist_maker');
    const rawBlower = parseStrictBool(act['blower'], 'aktuator.blower');
    const rawIntake = parseStrictNonNegativeInt(act['intakefan'] ?? act['intake_fan'], 'aktuator.intakefan', false);
    const rawExhaust = parseStrictNonNegativeInt(act['exhaustfan'] ?? act['exhaust_fan'], 'aktuator.exhaustfan', false);
    const rawLampu1 = parseStrictBool(act['lampu1'] ?? act['lampu'], 'aktuator.lampu1');
    const rawLampu2 = parseStrictBool(act['lampu2'], 'aktuator.lampu2');
    const rawLampu3 = parseStrictBool(act['lampu3'], 'aktuator.lampu3');
    const rawLampu4 = parseStrictBool(act['lampu4'], 'aktuator.lampu4');
    const rawLampu5 = parseStrictBool(act['lampu5'], 'aktuator.lampu5');

    actuatorFeedback = {
      mistMakerState: rawMist ?? false,
      blowerState: rawBlower ?? false,
      intakeFanSpeed: rawIntake !== null ? Math.min(100, rawIntake) : 0,
      exhaustFanSpeed: rawExhaust !== null ? Math.min(100, rawExhaust) : 0,
      lampu1State: rawLampu1 ?? false,
      lampu2State: rawLampu2 ?? false,
      lampu3State: rawLampu3 ?? false,
      lampu4State: rawLampu4 ?? false,
      lampu5State: rawLampu5 ?? false,
    };
  }

  return {
    slaveKey,
    sensor: {
      suhu1,
      suhu2,
      suhuAvg,
      kelembaban1,
      kelembaban2,
      kelembabanAvg,
      cahayaRawClear: clearChannel,
      waterLevel: waterLevel !== null ? Math.round(waterLevel) : null,
    },
    spectral: {
      f1_415nm: f1,
      f2_445nm: f2,
      f3_480nm: f3,
      f4_515nm: f4,
      f5_555nm: f5,
      f6_590nm: f6,
      f7_630nm: f7,
      f8_680nm: f8,
      clearChannel,
      nirChannel,
    },
    actuator: actuatorFeedback,
  };
}

function parseFlatTelemetry(
  root: Record<string, unknown>,
  targetSlaveKey: string,
): ValidatedTelemetry {
  const slavePattern = /^slave[1-9]\d*$/;
  if (!slavePattern.test(targetSlaveKey)) {
    throw new Error(`slaveKey '${targetSlaveKey}' tidak valid. Harus menggunakan format 'slave1', 'slave2', dst.`);
  }

  // Parse environment
  const suhu1 = parseStrictDouble(root['suhu1'], 'suhu1', false);
  const suhu2 = parseStrictDouble(root['suhu2'], 'suhu2', false);
  const explicitSuhuAvg = parseStrictDouble(root['suhu_avg'], 'suhu_avg', false);
  const kelembaban1 = parseStrictDouble(root['kelembaban1'], 'kelembaban1', false);
  const kelembaban2 = parseStrictDouble(root['kelembaban2'], 'kelembaban2', false);
  const explicitKelembabanAvg = parseStrictDouble(root['kelembaban_avg'], 'kelembaban_avg', false);
  const waterLevel = parseStrictDouble(root['water_level'], 'water_level', false);

  if (waterLevel !== null && (waterLevel < 0 || waterLevel > 100)) {
    throw new Error(`sensor.water_level (${waterLevel}) berada di luar rentang 0-100%`);
  }

  const suhuAvg = computeAverage(explicitSuhuAvg, suhu1, suhu2);
  const kelembabanAvg = computeAverage(explicitKelembabanAvg, kelembaban1, kelembaban2);

  // Parse spectral
  const clearChannel = parseStrictNonNegativeInt(root['clear'] ?? root['cahaya'], 'clear', false);
  const nirChannel = parseStrictNonNegativeInt(root['nir'], 'nir', false);
  const f1 = parseStrictNonNegativeInt(root['F1_415nm'] ?? root['f1_415nm'], 'F1_415nm', false);
  const f2 = parseStrictNonNegativeInt(root['F2_445nm'] ?? root['f2_445nm'], 'F2_445nm', false);
  const f3 = parseStrictNonNegativeInt(root['F3_480nm'] ?? root['f3_480nm'], 'F3_480nm', false);
  const f4 = parseStrictNonNegativeInt(root['F4_515nm'] ?? root['f4_515nm'], 'F4_515nm', false);
  const f5 = parseStrictNonNegativeInt(root['F5_555nm'] ?? root['f5_555nm'], 'F5_555nm', false);
  const f6 = parseStrictNonNegativeInt(root['F6_590nm'] ?? root['f6_590nm'], 'F6_590nm', false);
  const f7 = parseStrictNonNegativeInt(root['F7_630nm'] ?? root['f7_630nm'], 'F7_630nm', false);
  const f8 = parseStrictNonNegativeInt(root['F8_680nm'] ?? root['f8_680nm'], 'F8_680nm', false);

  // Parse actuator (jika ada salah satu field aktuator)
  const hasActuatorField =
    root['mist_maker'] !== undefined ||
    root['blower'] !== undefined ||
    root['intakefan'] !== undefined ||
    root['intake_fan'] !== undefined ||
    root['exhaustfan'] !== undefined ||
    root['exhaust_fan'] !== undefined ||
    root['lampu1'] !== undefined ||
    root['lampu2'] !== undefined ||
    root['lampu3'] !== undefined ||
    root['lampu4'] !== undefined ||
    root['lampu5'] !== undefined ||
    root['lampu'] !== undefined;

  let actuatorFeedback: ValidatedActuatorFeedback | undefined;
  if (hasActuatorField) {
    const rawMist = parseStrictBool(root['mist_maker'], 'mist_maker');
    const rawBlower = parseStrictBool(root['blower'], 'blower');
    const rawIntake = parseStrictNonNegativeInt(root['intakefan'] ?? root['intake_fan'], 'intakefan', false);
    const rawExhaust = parseStrictNonNegativeInt(root['exhaustfan'] ?? root['exhaust_fan'], 'exhaustfan', false);
    const rawLampu1 = parseStrictBool(root['lampu1'] ?? root['lampu'], 'lampu1');
    const rawLampu2 = parseStrictBool(root['lampu2'], 'lampu2');
    const rawLampu3 = parseStrictBool(root['lampu3'], 'lampu3');
    const rawLampu4 = parseStrictBool(root['lampu4'], 'lampu4');
    const rawLampu5 = parseStrictBool(root['lampu5'], 'lampu5');

    actuatorFeedback = {
      mistMakerState: rawMist ?? false,
      blowerState: rawBlower ?? false,
      intakeFanSpeed: rawIntake !== null ? Math.min(100, rawIntake) : 0,
      exhaustFanSpeed: rawExhaust !== null ? Math.min(100, rawExhaust) : 0,
      lampu1State: rawLampu1 ?? false,
      lampu2State: rawLampu2 ?? false,
      lampu3State: rawLampu3 ?? false,
      lampu4State: rawLampu4 ?? false,
      lampu5State: rawLampu5 ?? false,
    };
  }

  return {
    slaveKey: targetSlaveKey,
    sensor: {
      suhu1,
      suhu2,
      suhuAvg,
      kelembaban1,
      kelembaban2,
      kelembabanAvg,
      cahayaRawClear: clearChannel,
      waterLevel: waterLevel !== null ? Math.round(waterLevel) : null,
    },
    spectral: {
      f1_415nm: f1,
      f2_445nm: f2,
      f3_480nm: f3,
      f4_515nm: f4,
      f5_555nm: f5,
      f6_590nm: f6,
      f7_630nm: f7,
      f8_680nm: f8,
      clearChannel,
      nirChannel,
    },
    actuator: actuatorFeedback,
  };
}

function parseStrictDouble(val: unknown, fieldName: string, isRequired = false): number | null {
  if (val === null || val === undefined) {
    if (isRequired) {
      throw new Error(`Field '${fieldName}' wajib diisi`);
    }
    return null;
  }
  if (typeof val !== 'number' || !Number.isFinite(val)) {
    throw new Error(`Field '${fieldName}' harus berupa angka numerik valid (diterima: ${JSON.stringify(val)})`);
  }
  return val;
}

function parseStrictInt(val: unknown, fieldName: string, isRequired = false): number | null {
  const d = parseStrictDouble(val, fieldName, isRequired);
  if (d === null) return null;
  return Math.round(d);
}

function parseStrictNonNegativeInt(val: unknown, fieldName: string, isRequired = false): number | null {
  const n = parseStrictInt(val, fieldName, isRequired);
  if (n === null) return null;
  if (n < 0) {
    throw new Error(`Field '${fieldName}' tidak boleh bernilai negatif (diterima: ${n})`);
  }
  return n;
}

function parseStrictBool(val: unknown, fieldName: string): boolean | null {
  if (val === null || val === undefined) return null;
  if (typeof val === 'boolean') return val;
  if (val === 1) return true;
  if (val === 0) return false;
  throw new Error(`Field '${fieldName}' harus berupa boolean atau 0/1 (diterima: ${JSON.stringify(val)})`);
}

function computeAverage(
  explicitAvg: number | null,
  val1: number | null,
  val2: number | null,
): number | null {
  if (explicitAvg !== null) {
    return roundToOneDecimal(explicitAvg);
  }
  if (val1 !== null && val2 !== null) {
    const sumTimesTen = Math.round(val1 * 10) + Math.round(val2 * 10);
    const avg = sumTimesTen / 20;
    return Number(Math.round(Number(avg + 'e1')) + 'e-1');
  }
  if (val1 !== null) {
    return roundToOneDecimal(val1);
  }
  if (val2 !== null) {
    return roundToOneDecimal(val2);
  }
  return null;
}

function roundToOneDecimal(n: number): number {
  return Number(Math.round(Number(n + 'e1')) + 'e-1');
}
