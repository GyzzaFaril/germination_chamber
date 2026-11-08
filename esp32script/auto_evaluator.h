#ifndef AUTO_EVALUATOR_H
#define AUTO_EVALUATOR_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <cmath>
#include <cstring>
#include "chamber_config.h"

// =====================================================
// ENUMERASI STATUS KEPUTUSAN AUTO EVALUATOR
// =====================================================
enum AutoDecisionStatus : uint8_t {
  AUTO_STATUS_APPLY_CHANGES            = 0, // Ada perubahan target aktuator yang perlu diterapkan
  AUTO_STATUS_NO_OP                    = 1, // Target hasil kalkulasi identik dengan perintah aktif saat ini
  AUTO_STATUS_HOLD                     = 2, // Nilai sensor berada dalam pita deadband histeresis; status dipertahankan
  AUTO_STATUS_BYPASS_MANUAL            = 3, // Chamber dalam mode MANUAL; evaluasi AUTO dilewati
  AUTO_STATUS_FAILSAFE_STALE           = 4, // Data sensor kedaluwarsa (> 30s); aktuator masuk status aman
  AUTO_STATUS_FAILSAFE_INVALID_DATA    = 5, // Data sensor korup, null, non-finite, atau di luar batas fisik
  AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG = 6, // Setpoint belum dikonfirmasi atau konfigurasi rusak
  AUTO_STATUS_FAILSAFE_LOW_WATER       = 7, // Level air reservoir rendah (< 20%); Mist Maker dipaksa OFF
  AUTO_STATUS_FAILSAFE_MQTT_OFFLINE    = 8  // MQTT terputus dan kontrol otonom offline dinonaktifkan
};

// =====================================================
// STRUKTUR DATA INPUT SENSOR
// =====================================================
struct AutoSensorSnapshot {
  float tempAvg;        // Suhu rata-rata (°C)
  float humidityAvg;    // Kelembapan rata-rata (% RH)
  int   waterLevel;     // Level air reservoir (0 - 100%)
  uint32_t timestampMs; // Waktu pembacaan sensor (ms)
  bool  isValid;        // Status keabsahan pembacaan hardware sensor
};

// =====================================================
// STRUKTUR DATA TARGET AKTUATOR RAM
// =====================================================
struct AutoActuatorTargets {
  bool mistMaker;
  bool blower;
  uint8_t intakeFan;   // 0 - 100 %
  uint8_t exhaustFan;  // 0 - 100 %
  bool lampu1;
  bool lampu2;
  bool lampu3;
  bool lampu4;
  bool lampu5;
};

// =====================================================
// STRUKTUR DATA STATE & HISTESIS EVALUATOR
// =====================================================
struct AutoEvaluatorState {
  bool lastMistDecision;
  bool lastBlowerDecision;
  uint8_t lastIntakeFan;
  uint8_t lastExhaustFan;
  uint32_t mistTurnedOffAt; // Timestamp saat mist maker terakhir dimatikan (ms)
  uint32_t mistTurnedOnAt;  // Timestamp saat mist maker terakhir dinyalakan (ms)
  uint8_t previousOperatingMode; // Mode operasi pada iterasi sebelumnya
  bool isInitialized;
};

// =====================================================
// STRUKTUR KONFIGURASI ATURAN DETERMINISTIK
// =====================================================
struct AutoEvaluatorConfig {
  float hysteresisTemp;          // Toleransi histeresis suhu (°C, default 0.5)
  float hysteresisHumidity;      // Toleransi histeresis kelembapan (% RH, default 2.0)
  int dryRunWaterLevelThreshold; // Ambang batas minimum level air (%, default 20)
  uint32_t staleTelemetryTimeoutMs; // Waktu kadaluarsa telemetri (ms, default 30000 = 30 detik)
  uint8_t overheatFanSpeed;      // Kecepatan kipas kondisi overheat (%, default 100)
  uint8_t undercoolFanSpeed;     // Kecepatan kipas kondisi undercool / failsafe (%, default 20)
  float validTempMin;            // Batas minimal fisik suhu (°C, default 0.0)
  float validTempMax;            // Batas maksimal fisik suhu (°C, default 60.0)
  float validHumidityMin;        // Batas minimal fisik kelembapan (% RH, default 0.0)
  float validHumidityMax;        // Batas maksimal fisik kelembapan (% RH, default 100.0)
  bool allowControlWhenMqttDisconnected; // Tetap kontrol lokal jika MQTT putus (default true)
};

// =====================================================
// STRUKTUR HASIL KEPUTUSAN EVALUATOR
// =====================================================
struct AutoDecisionResult {
  AutoActuatorTargets targets;
  AutoDecisionStatus status;
  bool hasChanges;
  char reason[128];
};

// =====================================================
// NILAI DEFAULT KONFIGURASI DAN STATE
// =====================================================
inline AutoEvaluatorConfig getDefaultAutoEvaluatorConfig() {
  AutoEvaluatorConfig cfg;
  cfg.hysteresisTemp = 0.5f;
  cfg.hysteresisHumidity = 2.0f;
  cfg.dryRunWaterLevelThreshold = 20;
  cfg.staleTelemetryTimeoutMs = 30000U;
  cfg.overheatFanSpeed = 100;
  cfg.undercoolFanSpeed = 20;
  cfg.validTempMin = 0.0f;
  cfg.validTempMax = 60.0f;
  cfg.validHumidityMin = 0.0f;
  cfg.validHumidityMax = 100.0f;
  cfg.allowControlWhenMqttDisconnected = true;
  return cfg;
}

inline AutoEvaluatorState getDefaultAutoEvaluatorState() {
  AutoEvaluatorState st;
  st.lastMistDecision = false;
  st.lastBlowerDecision = false;
  st.lastIntakeFan = 0;
  st.lastExhaustFan = 0;
  st.mistTurnedOffAt = 0;
  st.mistTurnedOnAt = 0;
  st.previousOperatingMode = MODE_MANUAL;
  st.isInitialized = false;
  return st;
}

// =====================================================
// HELPER PERBANDINGAN DAN SAFE STATE
// =====================================================
inline bool haveActuatorTargetsChanged(const AutoActuatorTargets& a, const AutoActuatorTargets& b) {
  return (a.mistMaker != b.mistMaker) ||
         (a.blower != b.blower) ||
         (a.intakeFan != b.intakeFan) ||
         (a.exhaustFan != b.exhaustFan) ||
         (a.lampu1 != b.lampu1) ||
         (a.lampu2 != b.lampu2) ||
         (a.lampu3 != b.lampu3) ||
         (a.lampu4 != b.lampu4) ||
         (a.lampu5 != b.lampu5);
}

inline AutoActuatorTargets getSafeActuatorTargets(
    const AutoActuatorTargets& current,
    const AutoEvaluatorConfig& cfg
) {
  AutoActuatorTargets safe = current;
  safe.mistMaker = false;
  safe.blower = false;
  safe.intakeFan = cfg.undercoolFanSpeed;  // Kipas pada kecepatan sirkulasi minimum aman (20%)
  safe.exhaustFan = cfg.undercoolFanSpeed; // Kipas pada kecepatan sirkulasi minimum aman (20%)
  // Lampu 1-5 selalu dipertahankan sesuai status manual pengguna
  return safe;
}

// =====================================================
// INTI EVALUATOR KONTROL AUTO (DETERMINISTIK MURNI)
// =====================================================
/**
 * Mengevaluasi parameter lingkungan mikro terhadap setpoint chamber.
 * Fungsi ini murni beroperasi pada memori RAM, bebas side-effect hardware.
 */
inline AutoDecisionResult evaluateAutoControl(
    const ChamberConfig& config,
    const AutoSensorSnapshot& sensor,
    const AutoActuatorTargets& currentActuators,
    AutoEvaluatorState& state,
    uint32_t currentMillis,
    bool isMqttConnected = true,
    const AutoEvaluatorConfig& evalCfg = getDefaultAutoEvaluatorConfig()
) {
  AutoDecisionResult res;
  memset(&res, 0, sizeof(res));

  // ===================================================
  // 1. PEMERIKSAAN BYPASS MODE MANUAL
  // ===================================================
  if (config.operatingMode == MODE_MANUAL) {
    state.previousOperatingMode = MODE_MANUAL;
    res.targets = currentActuators; // Pertahankan status manual saat ini
    res.status = AUTO_STATUS_BYPASS_MANUAL;
    res.hasChanges = false;
    snprintf(res.reason, sizeof(res.reason), "BYPASS_MANUAL: Mode operasi chamber adalah MANUAL");
    return res;
  }

  // Deteksi transisi dari MANUAL ke AUTO
  if (state.previousOperatingMode == MODE_MANUAL) {
    state.previousOperatingMode = MODE_AUTO;
    if (!state.isInitialized) {
      state.lastMistDecision = currentActuators.mistMaker;
      state.lastBlowerDecision = currentActuators.blower;
      state.lastIntakeFan = currentActuators.intakeFan;
      state.lastExhaustFan = currentActuators.exhaustFan;
      state.mistTurnedOffAt = 0; // 0 menandakan belum pernah ada siklus turn-off aktif (tidak terkunci cooldown awal)
      state.mistTurnedOnAt = 0;
      state.isInitialized = true;
    }
  }

  // ===================================================
  // 2. VALIDASI KEABSAHAN & STATUS SETPOINT
  // ===================================================
  // Setpoint wajib berstatus CONFIRMED (bukan DEFAULT_UNCONFIRMED)
  if (config.status != CONFIG_STATUS_CONFIRMED) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_UNCONFIRMED_CFG: Setpoint belum dikonfirmasi dari server (status=%u)",
             config.status);
    return res;
  }

  // Validasi integritas header konfigurasi
  if (config.magic != CONFIG_MAGIC || config.schemaVersion != CURRENT_CONFIG_SCHEMA_VERSION) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason), "FAILSAFE_INVALID_CONFIG: Magic atau skema versi korup");
    return res;
  }

  // Validasi relasi rentang setpoint (lower <= setpoint <= upper)
  if (config.tempLower > config.tempSetpoint || config.tempSetpoint > config.tempUpper ||
      config.humidityLower > config.humiditySetpoint || config.humiditySetpoint > config.humidityUpper) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason), "FAILSAFE_INVALID_CONFIG: Rentang setpoint terbalik");
    return res;
  }

  // ===================================================
  // 3. PEMERIKSAAN KONEKSI MQTT (OTONOMI OFFLINE)
  // ===================================================
  if (!isMqttConnected && !evalCfg.allowControlWhenMqttDisconnected) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_MQTT_OFFLINE;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason), "FAILSAFE_MQTT_OFFLINE: Broker terputus dan kontrol offline dinonaktifkan");
    return res;
  }

  // ===================================================
  // 4. PEMERIKSAAN INTEGRITAS & KESEHATAN SENSOR
  // ===================================================
  // Flag keabsahan pembacaan hardware
  if (!sensor.isValid) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_INVALID_DATA;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason), "FAILSAFE_INVALID_DATA: Flag pembacaan sensor hardware tidak valid");
    return res;
  }

  // Pemeriksaan telemetri kedaluwarsa (stale telemetry) dengan unsigned arithmetic (aman terhadap roll-over millis)
  uint32_t elapsedSensorMs = currentMillis - sensor.timestampMs;
  if (elapsedSensorMs > evalCfg.staleTelemetryTimeoutMs) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_STALE;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_STALE: Data sensor kedaluwarsa (%u ms > %u ms)",
             elapsedSensorMs, evalCfg.staleTelemetryTimeoutMs);
    return res;
  }

  // Pemeriksaan nilai non-finite (NaN / Inf)
  if (std::isnan(sensor.tempAvg) || std::isinf(sensor.tempAvg) ||
      std::isnan(sensor.humidityAvg) || std::isinf(sensor.humidityAvg)) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_INVALID_DATA;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason), "FAILSAFE_INVALID_DATA: Nilai sensor non-finite (NaN/Inf)");
    return res;
  }

  // Pemeriksaan rentang fisik suhu
  if (sensor.tempAvg < evalCfg.validTempMin || sensor.tempAvg > evalCfg.validTempMax) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_INVALID_DATA;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_INVALID_DATA: Suhu (%.1f C) di luar rentang valid (%.1f - %.1f C)",
             sensor.tempAvg, evalCfg.validTempMin, evalCfg.validTempMax);
    return res;
  }

  // Pemeriksaan rentang fisik kelembapan
  if (sensor.humidityAvg < evalCfg.validHumidityMin || sensor.humidityAvg > evalCfg.validHumidityMax) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_INVALID_DATA;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_INVALID_DATA: Kelembapan (%.1f %%) di luar rentang valid (%.1f - %.1f %%)",
             sensor.humidityAvg, evalCfg.validHumidityMin, evalCfg.validHumidityMax);
    return res;
  }

  // Pemeriksaan rentang level air
  if (sensor.waterLevel < 0 || sensor.waterLevel > 100) {
    res.targets = getSafeActuatorTargets(currentActuators, evalCfg);
    res.status = AUTO_STATUS_FAILSAFE_INVALID_DATA;
    res.hasChanges = haveActuatorTargetsChanged(currentActuators, res.targets);
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_INVALID_DATA: Level air (%d %%) di luar rentang valid (0 - 100 %%)",
             sensor.waterLevel);
    return res;
  }

  // ===================================================
  // 5. EVALUASI MIKROKLIMAT DETERMINISTIK
  // ===================================================
  AutoActuatorTargets proposed = currentActuators;

  // --- A. Lampu (1..5): Selalu Manual Only ---
  proposed.lampu1 = currentActuators.lampu1;
  proposed.lampu2 = currentActuators.lampu2;
  proposed.lampu3 = currentActuators.lampu3;
  proposed.lampu4 = currentActuators.lampu4;
  proposed.lampu5 = currentActuators.lampu5;

  // --- B. Proteksi Air Kering & Kelembapan (Mist Maker & Blower) ---
  bool isWaterLow = (sensor.waterLevel < evalCfg.dryRunWaterLevelThreshold);
  bool isHoldingDeadband = false;

  if (isWaterLow) {
    // Interlock Keras: Air rendah -> Mist Maker WAJIB OFF
    if (state.lastMistDecision) {
      state.mistTurnedOffAt = currentMillis;
    }
    proposed.mistMaker = false;
    state.lastMistDecision = false;

    // Evaluasi post-purge blower jika mist baru saja mati
    uint32_t blowerDelayMs = (uint32_t)config.blowerDelay * 1000U;
    if (blowerDelayMs > 0 && (state.mistTurnedOffAt > 0) &&
        ((currentMillis - state.mistTurnedOffAt) < blowerDelayMs)) {
      proposed.blower = true;
      state.lastBlowerDecision = true;
    } else {
      proposed.blower = false;
      state.lastBlowerDecision = false;
    }
  } else {
    // Air cukup: evaluasi kelembaban mikroklimat
    float humLowThreshold = config.humidityLower - evalCfg.hysteresisHumidity;
    float humTargetThreshold = config.humiditySetpoint + evalCfg.hysteresisHumidity;

    if (sensor.humidityAvg < humLowThreshold) {
      // Kelembapan rendah: kandidat Mist ON
      // Periksa cooldown mistOff sebelum menyalakan piezoelektrik
      uint32_t mistOffMs = (uint32_t)config.mistOff * 1000U;
      if (mistOffMs > 0 && !state.lastMistDecision && (state.mistTurnedOffAt > 0) &&
          ((currentMillis - state.mistTurnedOffAt) < mistOffMs)) {
        // Masih dalam periode cooldown istirahat mist maker
        proposed.mistMaker = false;
        state.lastMistDecision = false;

        // Blower post-purge tetap diizinkan selama delay
        uint32_t blowerDelayMs = (uint32_t)config.blowerDelay * 1000U;
        if (blowerDelayMs > 0 && (state.mistTurnedOffAt > 0) &&
            ((currentMillis - state.mistTurnedOffAt) < blowerDelayMs)) {
          proposed.blower = true;
          state.lastBlowerDecision = true;
        } else {
          proposed.blower = false;
          state.lastBlowerDecision = false;
        }
      } else {
        // Cooldown lolos: Mist Maker dinyalakan
        proposed.mistMaker = true;
        state.lastMistDecision = true;
        state.mistTurnedOnAt = currentMillis;

        // Blower langsung aktif sinkron dengan Mist Maker
        proposed.blower = true;
        state.lastBlowerDecision = true;
      }
    } else if (sensor.humidityAvg >= humTargetThreshold) {
      // Kelembapan telah mencapai target batas atas: Mist Maker dimatikan
      if (state.lastMistDecision) {
        state.mistTurnedOffAt = currentMillis;
      }
      proposed.mistMaker = false;
      state.lastMistDecision = false;

      // Evaluasi post-purge blower selama blowerDelay detik
      uint32_t blowerDelayMs = (uint32_t)config.blowerDelay * 1000U;
      if (blowerDelayMs > 0 && (state.mistTurnedOffAt > 0) &&
          ((currentMillis - state.mistTurnedOffAt) < blowerDelayMs)) {
        proposed.blower = true;
        state.lastBlowerDecision = true;
      } else {
        proposed.blower = false;
        state.lastBlowerDecision = false;
      }
    } else {
      // Berada di dalam deadband histeresis [humLowThreshold, humTargetThreshold)
      isHoldingDeadband = true;
      proposed.mistMaker = state.lastMistDecision;

      if (proposed.mistMaker) {
        proposed.blower = true;
        state.lastBlowerDecision = true;
      } else {
        uint32_t blowerDelayMs = (uint32_t)config.blowerDelay * 1000U;
        if (blowerDelayMs > 0 && (state.mistTurnedOffAt > 0) &&
            ((currentMillis - state.mistTurnedOffAt) < blowerDelayMs)) {
          proposed.blower = true;
          state.lastBlowerDecision = true;
        } else {
          proposed.blower = false;
          state.lastBlowerDecision = false;
        }
      }
    }
  }

  // --- C. Suhu & Kontrol Kecepatan Kipas Intake / Exhaust (dengan Ambang Pelepasan Histeresis) ---
  float tempHighThreshold = config.tempUpper + evalCfg.hysteresisTemp;
  float tempLowThreshold = config.tempLower - evalCfg.hysteresisTemp;

  bool isOverheatEngaged = (sensor.tempAvg > tempHighThreshold);
  bool isUndercoolEngaged = (sensor.tempAvg < tempLowThreshold);
  bool wasOverheat = (state.lastIntakeFan >= evalCfg.overheatFanSpeed);
  bool wasUndercool = (state.lastIntakeFan <= evalCfg.undercoolFanSpeed && state.lastIntakeFan > 0);

  if (isOverheatEngaged || (wasOverheat && sensor.tempAvg > config.tempUpper)) {
    // Overheat aktif atau ditahan hingga suhu turun ke <= tempUpper (ambang pelepasan)
    proposed.intakeFan = evalCfg.overheatFanSpeed;
    proposed.exhaustFan = evalCfg.overheatFanSpeed;
  } else if (isUndercoolEngaged || (wasUndercool && sensor.tempAvg < config.tempLower)) {
    // Undercool aktif atau ditahan hingga suhu naik ke >= tempLower (ambang pelepasan)
    proposed.intakeFan = evalCfg.undercoolFanSpeed;
    proposed.exhaustFan = evalCfg.undercoolFanSpeed;
  } else {
    // Kondisi Normal: Kipas beroperasi pada kecepatan setpoint default pengguna
    proposed.intakeFan = config.intakeFanSpeed;
    proposed.exhaustFan = config.exhaustFanSpeed;
  }

  state.lastIntakeFan = proposed.intakeFan;
  state.lastExhaustFan = proposed.exhaustFan;

  // ===================================================
  // 6. DETEKSI PERUBAHAN PERINTAH & ALASAN
  // ===================================================
  bool hasChanges = haveActuatorTargetsChanged(currentActuators, proposed);
  res.targets = proposed;
  res.hasChanges = hasChanges;

  if (isWaterLow) {
    res.status = AUTO_STATUS_FAILSAFE_LOW_WATER;
    snprintf(res.reason, sizeof(res.reason),
             "FAILSAFE_LOW_WATER: Level air (%d %%) di bawah ambang batas keselamatan (< %d %%)",
             sensor.waterLevel, evalCfg.dryRunWaterLevelThreshold);
  } else if (hasChanges) {
    res.status = AUTO_STATUS_APPLY_CHANGES;
    snprintf(res.reason, sizeof(res.reason),
             "APPLY_CHANGES: Target aktuator berubah (Mist=%s, Blower=%s, InFan=%u%%, ExFan=%u%%)",
             proposed.mistMaker ? "ON" : "OFF",
             proposed.blower ? "ON" : "OFF",
             proposed.intakeFan, proposed.exhaustFan);
  } else if (isHoldingDeadband) {
    res.status = AUTO_STATUS_HOLD;
    snprintf(res.reason, sizeof(res.reason),
             "HOLD: Parameter kelembapan (%.1f %%) berada dalam pita deadband toleransi histeresis",
             sensor.humidityAvg);
  } else {
    res.status = AUTO_STATUS_NO_OP;
    snprintf(res.reason, sizeof(res.reason),
             "NO_OP: Status seluruh target aktuator identik dengan status perintah aktif");
  }

  return res;
}

#endif // AUTO_EVALUATOR_H
