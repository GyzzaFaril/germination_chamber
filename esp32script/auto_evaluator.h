#ifndef AUTO_EVALUATOR_H
#define AUTO_EVALUATOR_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <cmath>
#include <cstring>
#include "chamber_config.h"

// =====================================================
// ENUMERASI STATUS CONTROLLER (TELEMETRY V2)
// =====================================================
enum ControllerState : uint8_t {
  CTRL_STATE_NORMAL          = 0,
  CTRL_STATE_HEATING         = 1,
  CTRL_STATE_COOLING         = 2,
  CTRL_STATE_HUMIDIFYING     = 3,
  CTRL_STATE_COOLDOWN        = 4,
  CTRL_STATE_MANUAL          = 5,
  CTRL_STATE_SAFETY_OVERRIDE = 6,
  CTRL_STATE_FAILSAFE        = 7,
  CTRL_STATE_DEHUMIDIFYING   = 8
};

inline const char* getControllerStateName(ControllerState st) {
  switch (st) {
    case CTRL_STATE_NORMAL:          return "NORMAL";
    case CTRL_STATE_HEATING:         return "HEATING";
    case CTRL_STATE_COOLING:         return "COOLING";
    case CTRL_STATE_HUMIDIFYING:     return "HUMIDIFYING";
    case CTRL_STATE_COOLDOWN:        return "COOLDOWN";
    case CTRL_STATE_MANUAL:          return "MANUAL";
    case CTRL_STATE_SAFETY_OVERRIDE: return "SAFETY_OVERRIDE";
    case CTRL_STATE_FAILSAFE:        return "FAILSAFE";
    case CTRL_STATE_DEHUMIDIFYING:   return "DEHUMIDIFYING";
    default:                         return "FAILSAFE";
  }
}

// =====================================================
// STRUKTUR INPUT SENSOR UNTUK CONTROLLER
// =====================================================
struct AutoSensorSnapshot {
  float temperature;     // AHT20 Suhu (°C)
  bool  tempValid;       // Validitas pembacaan suhu AHT20

  float humidity;        // AHT20 Kelembapan (% RH)
  bool  humidityValid;   // Validitas pembacaan kelembapan AHT20

  float lightLux;        // BH1750 Illuminance (lux) — monitoring only
  bool  lightValid;      // Validitas pembacaan BH1750

  int   soilMoistureRaw; // Soil Moisture V1.2 ADC raw (0-4095) — monitoring only
  bool  soilValid;       // Validitas pembacaan ADC soil moisture

  uint32_t timestampMs;  // Timestamp millis() pembacaan terakhir
};

// =====================================================
// STRUKTUR TARGET AKTUATOR PROTOTYPE AKTUAL (3 OUTPUT)
// =====================================================
struct AutoActuatorTargets {
  bool    ledHeater;  // Relay CH2 (GPIO 27) — Supplemental Heater
  bool    mistMaker;  // Relay CH1 (GPIO 26) — Ultrasonic Mist Maker
  uint8_t fanSpeed;   // Shared MOSFET PWM (GPIO 18) — Intake & Exhaust Fan (0-100%)
};

// =====================================================
// STATE INTERNAL CONTROLLER (HYSTERESIS & TIMERS)
// =====================================================
struct AutoEvaluatorState {
  bool     lastLedHeater;
  bool     lastMistMaker;
  bool     coolingEngaged;       // Gabungan: tempCoolingEngaged || humVentEngaged
  bool     tempCoolingEngaged;   // Pendinginan termal aktif (T >= tempUpper)
  bool     humVentEngaged;       // Purge ventilasi kelembapan tinggi aktif (RH > humidityUpper + H_rh)
  uint8_t  lastFanSpeed;

  bool     mistOnTimerActive;
  uint32_t mistTurnedOnAt;      // millis() saat Mist Maker mulai ON

  bool     mistCooldownActive;
  uint32_t mistTurnedOffAt;     // millis() saat Mist Maker terakhir OFF

  uint8_t  previousOperatingMode;
  bool     isInitialized;
};

// =====================================================
// KONFIGURASI SAFETY & HYSTERESIS DETERMINISTIK
// =====================================================
struct AutoEvaluatorConfig {
  float    hysteresisTempC;          // Histeresis pelepasan cooling suhu (°C, default 0.5)
  float    hysteresisHumidityPct;    // Histeresis ventilasi kelembapan tinggi (% RH, default 2.0)
  float    overtempMarginC;          // Margin di atas tempUpper untuk safety overtemp (°C, default 2.0)
  float    absoluteMaxTempC;         // Batas keras absolut overtemperature (°C, default 40.0)
  uint8_t  safetyCoolingFanSpeed;    // Kecepatan fan saat safety overtemp (%, default 100)
  uint8_t  failsafeVentilationSpeed; // Kecepatan fan aman saat sensor gagal (%, default 30)
  uint32_t staleTelemetryTimeoutMs;  // Batas kedaluwarsa sensor (ms, default 30000 = 30 detik)
  float    validTempMin;             // Batas fisik minimum suhu (°C, default 0.0)
  float    validTempMax;             // Batas fisik maksimum suhu (°C, default 60.0)
  float    validHumidityMin;         // Batas fisik minimum RH (%, default 0.0)
  float    validHumidityMax;         // Batas fisik maksimum RH (%, default 100.0)
};

// =====================================================
// HASIL KEPUTUSAN CONTROLLER + SAFETY
// =====================================================
struct AutoDecisionResult {
  AutoActuatorTargets targets;
  ControllerState     controllerState;
  bool                safetyOverride;
  bool                hasChanges;
  bool                manualMistTargetReset; // DEF-04: true saat Mist Maker mencapai max ON di MANUAL -> caller wajib reset manualTargets.mistMaker = false
  char                reason[160];
};

// =====================================================
// NILAI DEFAULT
// =====================================================
inline AutoEvaluatorConfig getDefaultAutoEvaluatorConfig() {
  AutoEvaluatorConfig cfg;
  cfg.hysteresisTempC          = 0.5f;
  cfg.hysteresisHumidityPct    = 2.0f;
  cfg.overtempMarginC          = 2.0f;
  cfg.absoluteMaxTempC         = 40.0f;
  cfg.safetyCoolingFanSpeed    = 100;
  cfg.failsafeVentilationSpeed = 30;
  cfg.staleTelemetryTimeoutMs  = 30000U;
  cfg.validTempMin             = 0.0f;
  cfg.validTempMax             = 60.0f;
  cfg.validHumidityMin         = 0.0f;
  cfg.validHumidityMax         = 100.0f;
  return cfg;
}

inline AutoEvaluatorState getDefaultAutoEvaluatorState() {
  AutoEvaluatorState st;
  memset(&st, 0, sizeof(st));
  st.previousOperatingMode = MODE_AUTO;
  st.isInitialized = false;
  return st;
}

inline AutoActuatorTargets getDefaultSafeActuatorTargets() {
  AutoActuatorTargets t;
  t.ledHeater = false;
  t.mistMaker = false;
  t.fanSpeed  = 0;
  return t;
}

inline uint8_t resolveRelayGpioLevel(bool logicalOn, bool activeLow) {
  return activeLow ? (logicalOn ? 0 : 1) : (logicalOn ? 1 : 0);
}

inline uint8_t resolveSafeRelayOffLevel(bool activeLow) {
  return resolveRelayGpioLevel(false, activeLow); // Active-LOW: HIGH (1) = OFF
}

inline uint8_t resolveSafeFanOffLevel() {
  return 0; // MOSFET Active-HIGH: LOW (0) = 0% OFF
}

inline uint8_t computeFanPwmDuty(uint8_t speedPercent) {
  if (speedPercent == 0) return 0;
  if (speedPercent >= 100) return 255;
  return (uint8_t)(((uint32_t)speedPercent * 255U + 50U) / 100U);
}

inline uint8_t getEffectiveActuatorMode(
    const ChamberConfig& config,
    ManualActuatorTarget target) {
  bool anyIndividualManual = (config.mistMakerMode == MODE_MANUAL) ||
                             (config.ledHeaterMode == MODE_MANUAL) ||
                             (config.fanMode == MODE_MANUAL);
  if (!anyIndividualManual && config.operatingMode == MODE_MANUAL) {
    return MODE_MANUAL;
  }
  switch (target) {
    case ACTUATOR_MIST_MAKER: return config.mistMakerMode;
    case ACTUATOR_LED_HEATER: return config.ledHeaterMode;
    case ACTUATOR_FAN:        return config.fanMode;
    default:                  return config.operatingMode;
  }
}

inline void resetActuatorForModeTransition(
    ManualActuatorTarget target,
    uint8_t newMode,
    AutoActuatorTargets& manualTargets,
    AutoEvaluatorState& evalState) {
  if (target == ACTUATOR_FAN) {
    manualTargets.fanSpeed = 0; // Eksplisit: Fan AUTO -> MANUAL selalu mulai 0%
    if (newMode == MODE_AUTO) {
      evalState.tempCoolingEngaged = false;
      evalState.humVentEngaged     = false;
      evalState.coolingEngaged     = false;
    }
  } else if (target == ACTUATOR_MIST_MAKER) {
    manualTargets.mistMaker = false;
    if (newMode == MODE_AUTO) {
      evalState.lastMistMaker = false;
    }
  } else if (target == ACTUATOR_LED_HEATER) {
    manualTargets.ledHeater = false;
    if (newMode == MODE_AUTO) {
      evalState.lastLedHeater = false;
    }
  }
}

inline AutoActuatorTargets resolveAppliedActuators(
    const AutoActuatorTargets& requested,
    bool physicalOutputsEnabled) {
  if (!physicalOutputsEnabled) {
    return getDefaultSafeActuatorTargets();
  }
  return requested;
}

inline void resetStateForModeTransition(
    uint8_t newMode,
    AutoActuatorTargets& manualTargets,
    AutoEvaluatorState& evalState) {
  // Baik AUTO->MANUAL maupun MANUAL->AUTO tidak boleh mewarisi output ON lama
  manualTargets = getDefaultSafeActuatorTargets();
  if (newMode == MODE_AUTO) {
    // Reset latch kontrol AUTO agar tidak membawa state lama; timer safety Mist Maker tetap dipertahankan!
    evalState.tempCoolingEngaged = false;
    evalState.humVentEngaged     = false;
    evalState.coolingEngaged     = false;
    evalState.lastLedHeater      = false;
    evalState.lastMistMaker      = false;
  }
}

inline bool haveActuatorTargetsChanged(const AutoActuatorTargets& a, const AutoActuatorTargets& b) {
  return (a.ledHeater != b.ledHeater) ||
         (a.mistMaker != b.mistMaker) ||
         (a.fanSpeed  != b.fanSpeed);
}

// =====================================================
// HELPER VALIDASI SENSOR LOKAL
// =====================================================
inline bool isTemperatureHealthy(
    const AutoSensorSnapshot& sensor,
    uint32_t currentMillis,
    const AutoEvaluatorConfig& evalCfg) {
  if (!sensor.tempValid) return false;
  if (std::isnan(sensor.temperature) || std::isinf(sensor.temperature)) return false;
  if (sensor.temperature < evalCfg.validTempMin || sensor.temperature > evalCfg.validTempMax) return false;
  if ((currentMillis - sensor.timestampMs) > evalCfg.staleTelemetryTimeoutMs) return false;
  return true;
}

inline bool isHumidityHealthy(
    const AutoSensorSnapshot& sensor,
    uint32_t currentMillis,
    const AutoEvaluatorConfig& evalCfg) {
  if (!sensor.humidityValid) return false;
  if (std::isnan(sensor.humidity) || std::isinf(sensor.humidity)) return false;
  if (sensor.humidity < evalCfg.validHumidityMin || sensor.humidity > evalCfg.validHumidityMax) return false;
  if ((currentMillis - sensor.timestampMs) > evalCfg.staleTelemetryTimeoutMs) return false;
  return true;
}

inline bool isOvertemperature(
    const ChamberConfig& config,
    const AutoSensorSnapshot& sensor,
    uint32_t currentMillis,
    const AutoEvaluatorConfig& evalCfg) {
  if (!isTemperatureHealthy(sensor, currentMillis, evalCfg)) return false;
  float dynamicOvertemp = config.tempUpper + evalCfg.overtempMarginC;
  return (sensor.temperature >= dynamicOvertemp) || (sensor.temperature >= evalCfg.absoluteMaxTempC);
}

inline bool isMistCooldownActive(
    const ChamberConfig& config,
    AutoEvaluatorState& state,
    uint32_t currentMillis) {
  if (!state.mistCooldownActive) return false;
  uint32_t cooldownMs = (uint32_t)config.mistCooldownSec * 1000U;
  if (cooldownMs == 0 || (currentMillis - state.mistTurnedOffAt) >= cooldownMs) {
    state.mistCooldownActive = false;
    return false;
  }
  return true;
}

inline uint16_t getMistCooldownRemainingSec(
    const ChamberConfig& config,
    const AutoEvaluatorState& state,
    uint32_t currentMillis) {
  if (!state.mistCooldownActive || config.mistCooldownSec == 0) return 0;
  uint32_t cooldownMs = (uint32_t)config.mistCooldownSec * 1000U;
  uint32_t elapsedMs  = currentMillis - state.mistTurnedOffAt;
  if (elapsedMs >= cooldownMs) return 0;
  uint32_t remainingMs = cooldownMs - elapsedMs;
  return (uint16_t)((remainingMs + 999U) / 1000U);
}

inline uint16_t getMistOnElapsedSec(
    const AutoEvaluatorState& state,
    uint32_t currentMillis) {
  if (!state.lastMistMaker || !state.mistOnTimerActive) return 0;
  uint32_t elapsedMs = currentMillis - state.mistTurnedOnAt;
  return (uint16_t)(elapsedMs / 1000U);
}

// =====================================================
// INTI CONTROLLER AUTO/MANUAL + SAFETY OVERRIDE LOKAL
// Berjalan 100% lokal di ESP32 tanpa ketergantungan MQTT/Backend/Flutter.
// Safety override selalu memiliki prioritas lebih tinggi dari AUTO maupun MANUAL.
// =====================================================
inline AutoDecisionResult evaluateChamberControl(
    const ChamberConfig& config,
    const AutoSensorSnapshot& sensor,
    const AutoActuatorTargets& currentActuators,
    const AutoActuatorTargets& manualTargets,
    AutoEvaluatorState& state,
    uint32_t currentMillis,
    const AutoEvaluatorConfig& evalCfg = getDefaultAutoEvaluatorConfig()
) {
  AutoDecisionResult res;
  memset(&res, 0, sizeof(res));

  if (!state.isInitialized) {
    state.lastLedHeater = currentActuators.ledHeater;
    state.lastMistMaker = currentActuators.mistMaker;
    state.lastFanSpeed  = currentActuators.fanSpeed;
    state.previousOperatingMode = config.operatingMode;
    state.isInitialized = true;
  }

  // Validasi integritas konfigurasi sebelum digunakan
  char cfgErr[96] = {0};
  bool configValid = validateChamberConfig(config, cfgErr, sizeof(cfgErr));

  bool tempOk   = isTemperatureHealthy(sensor, currentMillis, evalCfg);
  bool humOk    = isHumidityHealthy(sensor, currentMillis, evalCfg);
  bool overtemp = configValid ? isOvertemperature(config, sensor, currentMillis, evalCfg)
                              : (tempOk && sensor.temperature >= evalCfg.absoluteMaxTempC);

  // Perbarui status cooldown Mist Maker
  bool inCooldown = configValid ? isMistCooldownActive(config, state, currentMillis) : false;

  // Periksa batas waktu maksimal Mist Maker ON kontinu (berlaku di AUTO & MANUAL)
  bool mistTimeoutTriggered = false;
  if (state.lastMistMaker && state.mistOnTimerActive && configValid) {
    uint32_t maxOnMs = (uint32_t)config.mistMaxOnDurationSec * 1000U;
    if ((currentMillis - state.mistTurnedOnAt) >= maxOnMs) {
      mistTimeoutTriggered = true;
      state.mistOnTimerActive = false;
      state.mistCooldownActive = true;
      state.mistTurnedOffAt = currentMillis;
      inCooldown = (config.mistCooldownSec > 0);
    }
  }

  AutoActuatorTargets proposed = currentActuators;
  bool safetyOverride = false;
  ControllerState ctrlState = CTRL_STATE_NORMAL;
  char reasonBuf[160] = {0};

  const uint8_t effMistMode = getEffectiveActuatorMode(config, ACTUATOR_MIST_MAKER);
  const uint8_t effLedMode  = getEffectiveActuatorMode(config, ACTUATOR_LED_HEATER);
  const uint8_t effFanMode  = getEffectiveActuatorMode(config, ACTUATOR_FAN);
  const bool allManual = (effMistMode == MODE_MANUAL && effLedMode == MODE_MANUAL && effFanMode == MODE_MANUAL);
  const bool anyManual = (effMistMode == MODE_MANUAL || effLedMode == MODE_MANUAL || effFanMode == MODE_MANUAL);

  state.previousOperatingMode = anyManual ? MODE_MANUAL : MODE_AUTO;

  if (!configValid) {
    proposed.ledHeater = false;
    proposed.mistMaker = false;
    proposed.fanSpeed  = evalCfg.failsafeVentilationSpeed;
    state.tempCoolingEngaged = false;
    state.humVentEngaged = false;
    state.coolingEngaged = false;
    safetyOverride = true;
    ctrlState = CTRL_STATE_FAILSAFE;
    snprintf(reasonBuf, sizeof(reasonBuf), "FAILSAFE: Konfigurasi setpoint tidak valid (%s)", cfgErr);
  } else {
    if (overtemp) {
      state.tempCoolingEngaged = true;
      state.humVentEngaged = false;
      state.coolingEngaged = true;
    } else if (!tempOk) {
      state.tempCoolingEngaged = false;
      state.humVentEngaged = false;
      state.coolingEngaged = false;
    } else {
      bool needTempCooling    = (sensor.temperature >= config.tempUpper);
      bool releaseTempCooling = (sensor.temperature <= (config.tempUpper - evalCfg.hysteresisTempC));
      if (needTempCooling) {
        state.tempCoolingEngaged = true;
      } else if (state.tempCoolingEngaged && releaseTempCooling) {
        state.tempCoolingEngaged = false;
      }

      bool needHumVent    = humOk && (sensor.humidity > (config.humidityUpper + evalCfg.hysteresisHumidityPct));
      bool releaseHumVent = !humOk || (sensor.humidity <= config.humidityUpper);
      if (needHumVent) {
        state.humVentEngaged = true;
      } else if (state.humVentEngaged && releaseHumVent) {
        state.humVentEngaged = false;
      }

      state.coolingEngaged = (state.tempCoolingEngaged || state.humVentEngaged);
    }

    // A. FAN GROUP (GPIO 18) — Independen AUTO / MANUAL + Global Safety
    uint8_t clampedManualFan = (manualTargets.fanSpeed > 100) ? 100 : manualTargets.fanSpeed;
    if (overtemp) {
      uint8_t safetyFan = (config.fanCoolingSpeed > evalCfg.safetyCoolingFanSpeed)
                              ? config.fanCoolingSpeed
                              : evalCfg.safetyCoolingFanSpeed;
      proposed.fanSpeed = (effFanMode == MODE_MANUAL)
                              ? ((clampedManualFan < evalCfg.safetyCoolingFanSpeed)
                                     ? evalCfg.safetyCoolingFanSpeed
                                     : clampedManualFan)
                              : safetyFan;
      safetyOverride = true;
    } else if (effFanMode == MODE_MANUAL) {
      proposed.fanSpeed = clampedManualFan;
    } else if (!tempOk) {
      proposed.fanSpeed = evalCfg.failsafeVentilationSpeed;
      safetyOverride = true;
    } else {
      proposed.fanSpeed = state.coolingEngaged
                              ? config.fanCoolingSpeed
                              : config.fanVentilationSpeed;
    }

    // B. LED HEATER (GPIO 27) — Independen AUTO / MANUAL + Interlock Cooling/Dehumidifying
    bool manualHeaterInterlocked = false;
    if (overtemp) {
      proposed.ledHeater = false;
      safetyOverride = true;
    } else if (!tempOk) {
      proposed.ledHeater = false;
      if (effLedMode == MODE_AUTO || manualTargets.ledHeater) {
        safetyOverride = true;
      }
    } else if (state.tempCoolingEngaged || state.humVentEngaged) {
      proposed.ledHeater = false;
      if (effLedMode == MODE_MANUAL && manualTargets.ledHeater) {
        safetyOverride = true;
        manualHeaterInterlocked = true;
      }
    } else if (effLedMode == MODE_MANUAL) {
      proposed.ledHeater = manualTargets.ledHeater;
    } else {
      if (sensor.temperature < config.tempLower) {
        proposed.ledHeater = true;
      } else if (sensor.temperature >= config.tempSetpoint) {
        proposed.ledHeater = false;
      } else {
        proposed.ledHeater = state.lastLedHeater;
      }
    }

    // C. MIST MAKER (GPIO 26) — Independen AUTO / MANUAL + Max-ON & Cooldown
    if (!humOk) {
      proposed.mistMaker = false;
      if (effMistMode == MODE_AUTO || manualTargets.mistMaker) {
        safetyOverride = true;
      }
    } else if (mistTimeoutTriggered) {
      proposed.mistMaker = false;
      safetyOverride = true;
      if (effMistMode == MODE_MANUAL) {
        res.manualMistTargetReset = true;
      }
    } else if (inCooldown) {
      proposed.mistMaker = false;
      if (effMistMode == MODE_MANUAL && manualTargets.mistMaker) {
        safetyOverride = true;
      }
    } else if (state.humVentEngaged) {
      proposed.mistMaker = false;
      if (effMistMode == MODE_MANUAL && manualTargets.mistMaker) {
        safetyOverride = true;
      }
    } else if (effMistMode == MODE_MANUAL) {
      proposed.mistMaker = manualTargets.mistMaker;
    } else {
      if (sensor.humidity < config.humidityLower) {
        proposed.mistMaker = true;
      } else if (sensor.humidity >= config.humiditySetpoint) {
        proposed.mistMaker = false;
      } else {
        proposed.mistMaker = state.lastMistMaker;
      }
    }

    // D. Controller State & Reason (Prioritas Deterministik)
    if (overtemp) {
      ctrlState = CTRL_STATE_SAFETY_OVERRIDE;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "SAFETY_OVERRIDE: Overtemperature (%.1f C) -> Heater OFF, Fan %u%%",
               sensor.temperature, proposed.fanSpeed);
    } else if (!allManual && !tempOk && !humOk) {
      ctrlState = CTRL_STATE_FAILSAFE;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "FAILSAFE: Sensor AHT20 (suhu & kelembapan) gagal/stale -> Heater & Mist OFF, Fan %u%%",
               proposed.fanSpeed);
    } else if (safetyOverride && (!tempOk || !humOk)) {
      ctrlState = CTRL_STATE_SAFETY_OVERRIDE;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "SAFETY_OVERRIDE: Sensor AHT20 tidak valid/stale -> Aktuator terdampak dipaksa OFF");
    } else if (manualHeaterInterlocked) {
      ctrlState = CTRL_STATE_SAFETY_OVERRIDE;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "SAFETY_OVERRIDE: Interlock cooling/dehumidifying aktif -> LED Heater dipaksa OFF");
    } else if (mistTimeoutTriggered) {
      ctrlState = (effMistMode == MODE_MANUAL) ? CTRL_STATE_SAFETY_OVERRIDE : CTRL_STATE_COOLDOWN;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "COOLDOWN: Mist Maker mencapai batas ON maks (%us) -> OFF & mulai cooldown %us",
               config.mistMaxOnDurationSec, config.mistCooldownSec);
    } else if (inCooldown && ((effMistMode == MODE_MANUAL && manualTargets.mistMaker) ||
                              (effMistMode == MODE_AUTO && humOk && sensor.humidity < config.humidityLower))) {
      ctrlState = (effMistMode == MODE_MANUAL && manualTargets.mistMaker)
                      ? CTRL_STATE_SAFETY_OVERRIDE
                      : CTRL_STATE_COOLDOWN;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "COOLDOWN: Mist Maker dalam masa cooldown (%us) -> ditahan OFF",
               config.mistCooldownSec);
    } else if (allManual) {
      ctrlState = CTRL_STATE_MANUAL;
      snprintf(reasonBuf, sizeof(reasonBuf), "MANUAL: Mengikuti perintah manual pengguna");
    } else if (state.tempCoolingEngaged && effFanMode == MODE_AUTO) {
      ctrlState = CTRL_STATE_COOLING;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "COOLING: Suhu tinggi %.1f C (>= %.1f C) -> Heater OFF, Fan %u%%",
               sensor.temperature, config.tempUpper, proposed.fanSpeed);
    } else if (state.humVentEngaged && effFanMode == MODE_AUTO) {
      ctrlState = CTRL_STATE_DEHUMIDIFYING;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "DEHUMIDIFYING: RH tinggi %.1f%% (> %.1f%%) -> Heater OFF, Fan %u%%",
               sensor.humidity, config.humidityUpper, proposed.fanSpeed);
    } else if (proposed.ledHeater && effLedMode == MODE_AUTO) {
      ctrlState = CTRL_STATE_HEATING;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "HEATING: Suhu %.1f C < target %.1f C -> LED Heater ON, Fan %u%%",
               sensor.temperature, config.tempSetpoint, proposed.fanSpeed);
    } else if (proposed.mistMaker && effMistMode == MODE_AUTO) {
      ctrlState = CTRL_STATE_HUMIDIFYING;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "HUMIDIFYING: RH %.1f%% < target %.1f%% -> Mist Maker ON",
               sensor.humidity, config.humiditySetpoint);
    } else if (anyManual) {
      ctrlState = CTRL_STATE_MANUAL;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "MIXED/MANUAL: Suhu %.1f C, RH %.1f%%, Fan %u%%",
               sensor.temperature, sensor.humidity, proposed.fanSpeed);
    } else {
      ctrlState = CTRL_STATE_NORMAL;
      snprintf(reasonBuf, sizeof(reasonBuf),
               "NORMAL: Suhu %.1f C, RH %.1f%%, Fan %u%%",
               sensor.temperature, sensor.humidity, proposed.fanSpeed);
    }
  }

  // ===================================================
  // PERBARUI TIMER MIST MAKER BERDASARKAN TRANSISI AKTUAL
  // ===================================================
  if (proposed.mistMaker && !state.lastMistMaker) {
    // Transisi OFF -> ON
    state.mistOnTimerActive = true;
    state.mistTurnedOnAt = currentMillis;
  } else if (!proposed.mistMaker && state.lastMistMaker) {
    // Transisi ON -> OFF
    state.mistOnTimerActive = false;
    if (!mistTimeoutTriggered) {
      state.mistTurnedOffAt = currentMillis;
      if (configValid && config.mistCooldownSec > 0) {
        state.mistCooldownActive = true;
      }
    }
  }

  state.lastLedHeater = proposed.ledHeater;
  state.lastMistMaker = proposed.mistMaker;
  state.lastFanSpeed  = proposed.fanSpeed;

  res.targets = proposed;
  res.controllerState = ctrlState;
  res.safetyOverride = safetyOverride;
  res.hasChanges = haveActuatorTargetsChanged(currentActuators, proposed);
  strncpy(res.reason, reasonBuf, sizeof(res.reason) - 1);
  res.reason[sizeof(res.reason) - 1] = '\0';

  return res;
}

// =====================================================
// VALIDASI EKSEKUSI PERINTAH MANUAL TERHADAP MODE & SAFETY
// Digunakan oleh handler MQTT /control sebelum menerbitkan COMMAND_ACK
// =====================================================
inline bool evaluateManualCommandPolicy(
    const ChamberConfig& config,
    const ValidatedManualCommand& cmd,
    const AutoSensorSnapshot& sensor,
    AutoEvaluatorState& state,
    uint32_t currentMillis,
    char* rejectReason,
    size_t maxReasonLen,
    const AutoEvaluatorConfig& evalCfg = getDefaultAutoEvaluatorConfig()
) {
  if (rejectReason && maxReasonLen > 0) rejectReason[0] = '\0';

  // 1. Tolak perintah manual jika mode aktuator target masih AUTO
  if (getEffectiveActuatorMode(config, cmd.target) != MODE_MANUAL) {
    if (rejectReason) {
      snprintf(rejectReason, maxReasonLen,
               "Perintah manual ditolak: Aktuator '%s' dalam mode AUTO",
               getActuatorTargetName(cmd.target));
    }
    return false;
  }

  bool tempOk   = isTemperatureHealthy(sensor, currentMillis, evalCfg);
  bool humOk    = isHumidityHealthy(sensor, currentMillis, evalCfg);
  bool overtemp = isOvertemperature(config, sensor, currentMillis, evalCfg);
  bool cooldown = isMistCooldownActive(config, state, currentMillis);

  // 2. Safety override atas perintah LED Heater ON
  if (cmd.target == ACTUATOR_LED_HEATER && cmd.boolValue) {
    if (overtemp) {
      if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety override: Overtemperature aktif, LED Heater tidak boleh ON");
      return false;
    }
    if (!tempOk) {
      if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety override: Sensor suhu AHT20 tidak valid/stale, LED Heater ditolak");
      return false;
    }
    if (state.tempCoolingEngaged || state.humVentEngaged) {
      if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety interlock: Cooling/Dehumidifying aktif, LED Heater ditolak");
      return false;
    }
  }

  // 3. Safety override atas perintah Mist Maker ON
  if (cmd.target == ACTUATOR_MIST_MAKER && cmd.boolValue) {
    if (!humOk) {
      if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety override: Sensor kelembapan AHT20 tidak valid/stale, Mist Maker ditolak");
      return false;
    }
    if (cooldown) {
      if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety override: Mist Maker sedang dalam masa cooldown (%us)", config.mistCooldownSec);
      return false;
    }
  }

  // 4. Safety override atas perintah Fan saat overtemperature
  if (cmd.target == ACTUATOR_FAN && overtemp && cmd.fanSpeed < evalCfg.safetyCoolingFanSpeed) {
    if (rejectReason) snprintf(rejectReason, maxReasonLen, "Safety override: Overtemperature aktif, Fan tidak boleh di bawah %u%%", evalCfg.safetyCoolingFanSpeed);
    return false;
  }

  return true;
}

#endif // AUTO_EVALUATOR_H
