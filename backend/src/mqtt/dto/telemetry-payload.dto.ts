/**
 * Tipe data dan fungsi validasi untuk payload telemetri MQTT dari ESP32
 */

export interface ValidatedSensorData {
  suhu1: number;
  suhu2: number;
  suhuAvg: number;
  kelembaban1: number;
  kelembaban2: number;
  kelembabanAvg: number;
  cahayaRawClear: number;
  waterLevel: number;
}

export interface ValidatedSpectralData {
  f1_415nm: number;
  f2_445nm: number;
  f3_480nm: number;
  f4_515nm: number;
  f5_555nm: number;
  f6_590nm: number;
  f7_630nm: number;
  f8_680nm: number;
  clearChannel: number;
  nirChannel: number;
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
}

export interface ValidatedTelemetry {
  slaveKey: string;
  sensor: ValidatedSensorData;
  spectral: ValidatedSpectralData;
  actuator?: ValidatedActuatorFeedback;
}

/**
 * Validasi dan parse payload telemetri MQTT.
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
  const chamberGroup = root['GerminationChamber'];
  if (!chamberGroup || typeof chamberGroup !== 'object' || Array.isArray(chamberGroup)) {
    throw new Error("Payload tidak memiliki root object 'GerminationChamber'");
  }

  const chamberMap = chamberGroup as Record<string, unknown>;
  const slaveKeys = Object.keys(chamberMap);
  if (slaveKeys.length === 0) {
    throw new Error("Objek 'GerminationChamber' kosong");
  }

  // Tentukan slaveKey yang diekstrak
  let slaveKey = expectedSlaveKey;
  if (!slaveKey) {
    slaveKey = slaveKeys[0];
  }

  const slaveData = chamberMap[slaveKey];
  if (!slaveData || typeof slaveData !== 'object' || Array.isArray(slaveData)) {
    throw new Error(`Data untuk slaveKey '${slaveKey}' tidak ditemukan dalam payload`);
  }

  // Validasi format slaveKey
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

  // Validasi nilai sensor suhu & kelembaban
  const suhu1 = parseNumeric(s['suhu1'], 'sensor.suhu1');
  const suhu2 = parseNumeric(s['suhu2'], 'sensor.suhu2');
  const kelembaban1 = parseNumeric(s['kelembaban1'], 'sensor.kelembaban1');
  const kelembaban2 = parseNumeric(s['kelembaban2'], 'sensor.kelembaban2');
  const waterLevel = parseNumeric(s['water_level'], 'sensor.water_level');

  if (waterLevel < 0 || waterLevel > 100) {
    throw new Error(`sensor.water_level (${waterLevel}) berada di luar rentang 0-100%`);
  }

  // Hitung rata-rata dengan pembulatan 1 desimal sesuai DECIMAL(4,1)
  const suhuAvg = calculateAverage(suhu1, suhu2);
  const kelembabanAvg = calculateAverage(kelembaban1, kelembaban2);

  // Validasi cahaya & spektral AS7341
  const cahayaObj = s['cahaya'];
  if (!cahayaObj || typeof cahayaObj !== 'object' || Array.isArray(cahayaObj)) {
    throw new Error("Bagian 'sensor.cahaya' hilang atau tidak valid");
  }
  const c = cahayaObj as Record<string, unknown>;

  const clearChannel = parseNonNegativeInt(c['clear'], 'sensor.cahaya.clear');
  const nirChannel = parseNonNegativeInt(c['nir'], 'sensor.cahaya.nir');
  const f1 = parseNonNegativeInt(c['F1_415nm'] ?? c['f1_415nm'], 'sensor.cahaya.F1_415nm');
  const f2 = parseNonNegativeInt(c['F2_445nm'] ?? c['f2_445nm'], 'sensor.cahaya.F2_445nm');
  const f3 = parseNonNegativeInt(c['F3_480nm'] ?? c['f3_480nm'], 'sensor.cahaya.F3_480nm');
  const f4 = parseNonNegativeInt(c['F4_515nm'] ?? c['f4_515nm'], 'sensor.cahaya.F4_515nm');
  const f5 = parseNonNegativeInt(c['F5_555nm'] ?? c['f5_555nm'], 'sensor.cahaya.F5_555nm');
  const f6 = parseNonNegativeInt(c['F6_590nm'] ?? c['f6_590nm'], 'sensor.cahaya.F6_590nm');
  const f7 = parseNonNegativeInt(c['F7_630nm'] ?? c['f7_630nm'], 'sensor.cahaya.F7_630nm');
  const f8 = parseNonNegativeInt(c['F8_680nm'] ?? c['f8_680nm'], 'sensor.cahaya.F8_680nm');

  // Validasi feedback aktuator fisik (opsional, jika dilaporkan ESP32)
  let actuatorFeedback: ValidatedActuatorFeedback | undefined;
  const actuatorRaw = slaveObj['aktuator'] ?? slaveObj['actuator'];
  if (actuatorRaw && typeof actuatorRaw === 'object' && !Array.isArray(actuatorRaw)) {
    const act = actuatorRaw as Record<string, unknown>;
    const intakeFan = act['intakefan'] ?? act['intake_fan'] ?? 0;
    const exhaustFan = act['exhaustfan'] ?? act['exhaust_fan'] ?? 0;

    actuatorFeedback = {
      mistMakerState: Boolean(act['mist_maker']),
      blowerState: Boolean(act['blower']),
      intakeFanSpeed: Math.min(100, Math.max(0, parseNonNegativeInt(intakeFan, 'aktuator.intakefan'))),
      exhaustFanSpeed: Math.min(100, Math.max(0, parseNonNegativeInt(exhaustFan, 'aktuator.exhaustfan'))),
      lampu1State: Boolean(act['lampu1'] ?? act['lampu']),
      lampu2State: Boolean(act['lampu2']),
      lampu3State: Boolean(act['lampu3']),
      lampu4State: Boolean(act['lampu4']),
      lampu5State: Boolean(act['lampu5']),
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
      waterLevel: Math.round(waterLevel),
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

function parseNumeric(val: unknown, fieldName: string): number {
  if (val === null || val === undefined) {
    throw new Error(`Field '${fieldName}' wajib diisi`);
  }
  const n = typeof val === 'number' ? val : Number(val);
  if (!Number.isFinite(n)) {
    throw new Error(`Field '${fieldName}' harus berupa angka numerik valid (diterima: ${String(val)})`);
  }
  return n;
}

function parseNonNegativeInt(val: unknown, fieldName: string): number {
  const n = parseNumeric(val, fieldName);
  if (n < 0) {
    throw new Error(`Field '${fieldName}' tidak boleh bernilai negatif (diterima: ${n})`);
  }
  return Math.round(n);
}

function calculateAverage(a: number, b: number): number {
  const sumTimesTen = Math.round(a * 10) + Math.round(b * 10);
  const avg = sumTimesTen / 20;
  return Number(Math.round(Number(avg + 'e1')) + 'e-1');
}


