#ifndef SENSOR_MANAGER_H
#define SENSOR_MANAGER_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <cmath>
#include <cstring>
#include "auto_evaluator.h"

#if defined(ARDUINO)
#include <Wire.h>
#include <Adafruit_AHTX0.h>
#include <BH1750.h>
#endif

// =====================================================
// ENUMERASI SUMBER DATA SENSOR
// =====================================================
enum SensorDataSource : uint8_t {
  SENSOR_SOURCE_SIMULATED = 0, // Data dihasilkan dari simulasi/pengujian software
  SENSOR_SOURCE_PHYSICAL  = 1  // Data dibaca dari sensor fisik nyata (AHT20, BH1750, Soil V1.2)
};

// =====================================================
// ENUMERASI KODE KESALAHAN SENSOR
// =====================================================
enum SensorErrorCode : uint8_t {
  SENSOR_ERR_NONE                = 0,
  SENSOR_ERR_UNVERIFIED_HARDWARE = 1,
  SENSOR_ERR_DISCONNECTED        = 2,
  SENSOR_ERR_I2C_BUS             = 3,
  SENSOR_ERR_OUT_OF_RANGE        = 4,
  SENSOR_ERR_STALE               = 5,
  SENSOR_ERR_INVALID_MATH        = 6
};

// =====================================================
// STRUKTUR PEMBACAAN SENSOR PROTOTYPE AKTUAL
// =====================================================
struct SingleSensorReading {
  float value;
  bool isValid;
  SensorErrorCode errorCode;
};

struct SoilMoistureReading {
  int rawAdc;              // 12-bit ADC ESP32 (0 - 4095)
  float percent;           // 0.0 - 100.0 jika terkalibrasi; NAN jika uncalibrated
  bool isValid;            // Validitas pembacaan pin ADC
  bool isCalibrated;       // False sampai kalibrasi kering/basah ditetapkan
  SensorErrorCode errorCode;
};

struct LightLuxReading {
  float lux;               // BH1750 Illuminance (lux, mendukung desimal misal 1.67)
  bool isValid;
  SensorErrorCode errorCode;
};

struct ChamberSensorPackage {
  SensorDataSource dataSource;
  SingleSensorReading temperature;  // AHT20 Suhu (°C)
  SingleSensorReading humidity;     // AHT20 Kelembapan (% RH)
  LightLuxReading light;            // BH1750 Illuminance (lux)
  SoilMoistureReading soilMoisture; // Capacitive Soil Moisture V1.2 (GPIO 34)
  uint32_t timestampMs;
  bool aht20Valid;                  // temperature.isValid && humidity.isValid
  bool bh1750Valid;                 // light.isValid
  bool soilValid;                   // soilMoisture.isValid
  SensorErrorCode overallError;
};

// =====================================================
// KONFIGURASI HARDWARE SENSOR (PROTOTYPE AKTUAL)
// =====================================================
struct HardwareSensorConfig {
  bool isHardwareConfigVerified;
  int8_t i2cSdaPin;              // GPIO 21
  int8_t i2cSclPin;              // GPIO 22
  uint32_t i2cClockHz;           // 100000 Hz
  uint8_t aht20Addr;             // 0x38
  uint8_t bh1750Addr;            // 0x23
  int8_t soilMoisturePin;        // GPIO 34 (ADC1, Wi-Fi safe)
  bool soilCalibrationEnabled;   // Default false (uncalibrated)
  int soilDryAdc;                // Referensi ADC kering (misal 3200)
  int soilWetAdc;                // Referensi ADC basah (misal 1300)
};

inline HardwareSensorConfig getDefaultHardwareSensorConfig() {
  HardwareSensorConfig cfg;
  cfg.isHardwareConfigVerified = false;
  cfg.i2cSdaPin = -1;
  cfg.i2cSclPin = -1;
  cfg.i2cClockHz = 100000U;
  cfg.aht20Addr = 0x38;
  cfg.bh1750Addr = 0x23;
  cfg.soilMoisturePin = -1;
  cfg.soilCalibrationEnabled = false;
  cfg.soilDryAdc = 3200;
  cfg.soilWetAdc = 1300;
  return cfg;
}

// =====================================================
// HELPER NAMA ENUM
// =====================================================
inline const char* getSensorDataSourceName(SensorDataSource src) {
  return (src == SENSOR_SOURCE_PHYSICAL) ? "PHYSICAL" : "SIMULATED";
}

inline const char* getSensorErrorCodeName(SensorErrorCode err) {
  switch (err) {
    case SENSOR_ERR_NONE:                return "NONE";
    case SENSOR_ERR_UNVERIFIED_HARDWARE: return "UNVERIFIED_HARDWARE";
    case SENSOR_ERR_DISCONNECTED:        return "DISCONNECTED";
    case SENSOR_ERR_I2C_BUS:             return "I2C_BUS_ERROR";
    case SENSOR_ERR_OUT_OF_RANGE:        return "OUT_OF_RANGE";
    case SENSOR_ERR_STALE:               return "STALE";
    case SENSOR_ERR_INVALID_MATH:        return "INVALID_MATH";
    default:                             return "UNKNOWN";
  }
}

// =====================================================
// SAFETY GUARD PIN ADC1 ESP32 (WIFI SAFE)
// =====================================================
inline bool isSafeAdcPin(int8_t pin) {
  return (pin == 32 || pin == 33 || pin == 34 || pin == 35 || pin == 36 || pin == 39);
}

// =====================================================
// VALIDASI PEMBACAAN INDIVIDUAL
// =====================================================
inline bool validateTemperatureReading(float rawTemp, SingleSensorReading& out) {
  if (std::isnan(rawTemp) || std::isinf(rawTemp)) {
    out.value = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (rawTemp < 0.0f || rawTemp > 60.0f) {
    out.value = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  out.value = std::round(rawTemp * 10.0f) / 10.0f;
  out.isValid = true;
  out.errorCode = SENSOR_ERR_NONE;
  return true;
}

inline bool validateHumidityReading(float rawHum, SingleSensorReading& out) {
  if (std::isnan(rawHum) || std::isinf(rawHum)) {
    out.value = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (rawHum < 0.0f || rawHum > 100.0f) {
    out.value = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  out.value = std::round(rawHum * 10.0f) / 10.0f;
  out.isValid = true;
  out.errorCode = SENSOR_ERR_NONE;
  return true;
}

inline bool validateLightLuxReading(float rawLux, LightLuxReading& out) {
  if (std::isnan(rawLux) || std::isinf(rawLux)) {
    out.lux = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (rawLux < 0.0f || rawLux > 120000.0f) {
    out.lux = NAN;
    out.isValid = false;
    out.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  // Presisi 2 angka di belakang koma (misal 1.67 lux)
  out.lux = std::round(rawLux * 100.0f) / 100.0f;
  out.isValid = true;
  out.errorCode = SENSOR_ERR_NONE;
  return true;
}

inline bool validateSoilMoistureReading(
    int rawAdc,
    bool calibrationEnabled,
    int dryAdc,
    int wetAdc,
    SoilMoistureReading& out) {
  if (rawAdc < 0 || rawAdc > 4095) {
    out.rawAdc = -1;
    out.percent = NAN;
    out.isValid = false;
    out.isCalibrated = false;
    out.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }

  out.rawAdc = rawAdc;
  out.isValid = true;
  out.errorCode = SENSOR_ERR_NONE;

  if (calibrationEnabled && dryAdc != wetAdc) {
    float pct = (float)(dryAdc - rawAdc) * 100.0f / (float)(dryAdc - wetAdc);
    if (pct < 0.0f) pct = 0.0f;
    if (pct > 100.0f) pct = 100.0f;
    out.percent = std::round(pct * 10.0f) / 10.0f;
    out.isCalibrated = true;
  } else {
    out.percent = NAN;
    out.isCalibrated = false;
  }
  return true;
}

// =====================================================
// GENERATOR SIMULASI (DRY-RUN / SOFTWARE TESTING)
// =====================================================
inline ChamberSensorPackage generateSimulatedReading(
    float rawTemp,
    float rawHum,
    float rawLux,
    int rawSoilAdc,
    uint32_t currentMillis,
    bool soilCalibrated = false,
    int dryAdc = 3200,
    int wetAdc = 1300) {
  ChamberSensorPackage pkg;
  pkg.dataSource = SENSOR_SOURCE_SIMULATED;
  pkg.timestampMs = currentMillis;

  validateTemperatureReading(rawTemp, pkg.temperature);
  validateHumidityReading(rawHum, pkg.humidity);
  validateLightLuxReading(rawLux, pkg.light);
  validateSoilMoistureReading(rawSoilAdc, soilCalibrated, dryAdc, wetAdc, pkg.soilMoisture);

  pkg.aht20Valid  = pkg.temperature.isValid && pkg.humidity.isValid;
  pkg.bh1750Valid = pkg.light.isValid;
  pkg.soilValid   = pkg.soilMoisture.isValid;

  if (!pkg.aht20Valid) {
    pkg.overallError = !pkg.temperature.isValid ? pkg.temperature.errorCode : pkg.humidity.errorCode;
  } else {
    pkg.overallError = SENSOR_ERR_NONE;
  }

  return pkg;
}

// =====================================================
// PEMBACAAN SENSOR FISIK (AHT20, BH1750, SOIL MOISTURE V1.2)
// Tidak pernah mengganti data invalid dengan angka 0 seolah valid!
// =====================================================
inline ChamberSensorPackage readPhysicalSensorsSafely(
    uint32_t currentMillis,
    const HardwareSensorConfig& hwCfg = getDefaultHardwareSensorConfig()
#if defined(ARDUINO)
    , Adafruit_AHTX0* aht20 = nullptr
    , bool aht20Ready = false
    , BH1750* bh1750 = nullptr
    , bool bh1750Ready = false
#endif
) {
  ChamberSensorPackage pkg;
  pkg.dataSource = SENSOR_SOURCE_PHYSICAL;
  pkg.timestampMs = currentMillis;

  // Inisialisasi default aman (invalid, bukan 0 seolah valid)
  pkg.temperature = { NAN, false, SENSOR_ERR_DISCONNECTED };
  pkg.humidity    = { NAN, false, SENSOR_ERR_DISCONNECTED };
  pkg.light       = { NAN, false, SENSOR_ERR_DISCONNECTED };
  pkg.soilMoisture = { -1, NAN, false, false, SENSOR_ERR_DISCONNECTED };
  pkg.aht20Valid  = false;
  pkg.bh1750Valid = false;
  pkg.soilValid   = false;
  pkg.overallError = SENSOR_ERR_DISCONNECTED;

  // SAFETY GUARD 1: Konfigurasi hardware belum diverifikasi
  if (!hwCfg.isHardwareConfigVerified || hwCfg.i2cSdaPin < 0 || hwCfg.i2cSclPin < 0) {
    pkg.temperature.errorCode  = SENSOR_ERR_UNVERIFIED_HARDWARE;
    pkg.humidity.errorCode     = SENSOR_ERR_UNVERIFIED_HARDWARE;
    pkg.light.errorCode        = SENSOR_ERR_UNVERIFIED_HARDWARE;
    pkg.soilMoisture.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
    pkg.overallError           = SENSOR_ERR_UNVERIFIED_HARDWARE;
    return pkg;
  }

  // SAFETY GUARD 2: Pin ADC Soil Moisture harus berada di ADC1 (Wi-Fi safe)
  if (hwCfg.soilMoisturePin >= 0 && !isSafeAdcPin(hwCfg.soilMoisturePin)) {
    pkg.soilMoisture.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    pkg.overallError = SENSOR_ERR_OUT_OF_RANGE;
    return pkg;
  }

#if defined(ARDUINO)
  // 1. AHT20 (Temperature & Relative Humidity)
  if (aht20 != nullptr && aht20Ready) {
    sensors_event_t humEvent, tempEvent;
    if (aht20->getEvent(&humEvent, &tempEvent)) {
      validateTemperatureReading(tempEvent.temperature, pkg.temperature);
      validateHumidityReading(humEvent.relative_humidity, pkg.humidity);
    } else {
      pkg.temperature = { NAN, false, SENSOR_ERR_I2C_BUS };
      pkg.humidity    = { NAN, false, SENSOR_ERR_I2C_BUS };
    }
  } else {
    pkg.temperature = { NAN, false, SENSOR_ERR_DISCONNECTED };
    pkg.humidity    = { NAN, false, SENSOR_ERR_DISCONNECTED };
  }
  pkg.aht20Valid = pkg.temperature.isValid && pkg.humidity.isValid;

  // 2. BH1750 (Illuminance in Lux — monitoring only)
  if (bh1750 != nullptr && bh1750Ready) {
    float lux = bh1750->readLightLevel();
    if (lux >= 0.0f) {
      validateLightLuxReading(lux, pkg.light);
    } else {
      pkg.light = { NAN, false, SENSOR_ERR_I2C_BUS };
    }
  } else {
    pkg.light = { NAN, false, SENSOR_ERR_DISCONNECTED };
  }
  pkg.bh1750Valid = pkg.light.isValid;

  // 3. Soil Moisture Sensor V1.2 (GPIO 34 ADC1 — monitoring only)
  if (hwCfg.soilMoisturePin >= 0 && isSafeAdcPin(hwCfg.soilMoisturePin)) {
    int raw = analogRead(hwCfg.soilMoisturePin);
    validateSoilMoistureReading(
        raw,
        hwCfg.soilCalibrationEnabled,
        hwCfg.soilDryAdc,
        hwCfg.soilWetAdc,
        pkg.soilMoisture);
  } else {
    pkg.soilMoisture = { -1, NAN, false, false, SENSOR_ERR_DISCONNECTED };
  }
  pkg.soilValid = pkg.soilMoisture.isValid;

  if (!pkg.aht20Valid) {
    pkg.overallError = !pkg.temperature.isValid ? pkg.temperature.errorCode : pkg.humidity.errorCode;
  } else {
    pkg.overallError = SENSOR_ERR_NONE;
  }
#endif

  return pkg;
}

// =====================================================
// BRIDGE KE AUTO EVALUATOR SNAPSHOT
// =====================================================
inline AutoSensorSnapshot bridgeToAutoSnapshot(const ChamberSensorPackage& pkg) {
  AutoSensorSnapshot snap;
  snap.temperature     = pkg.temperature.value;
  snap.tempValid       = pkg.temperature.isValid;
  snap.humidity        = pkg.humidity.value;
  snap.humidityValid   = pkg.humidity.isValid;
  snap.lightLux        = pkg.light.lux;
  snap.lightValid      = pkg.light.isValid;
  snap.soilMoistureRaw = pkg.soilMoisture.rawAdc;
  snap.soilValid       = pkg.soilMoisture.isValid;
  snap.timestampMs     = pkg.timestampMs;
  return snap;
}

#endif // SENSOR_MANAGER_H
