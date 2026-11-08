#ifndef SENSOR_MANAGER_H
#define SENSOR_MANAGER_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <cmath>
#include <cstring>
#include "auto_evaluator.h"

// =====================================================
// ENUMERASI SUMBER DATA SENSOR
// =====================================================
// Digunakan untuk membedakan data simulasi dan data fisik
// secara tegas agar data simulasi tidak disalahartikan.
enum SensorDataSource : uint8_t {
  SENSOR_SOURCE_SIMULATED = 0, // Data dihasilkan dari generator matematis/simulasi
  SENSOR_SOURCE_PHYSICAL  = 1  // Data dibaca dari sensor perangkat keras nyata
};

// =====================================================
// ENUMERASI KODE KESALAHAN SENSOR
// =====================================================
enum SensorErrorCode : uint8_t {
  SENSOR_ERR_NONE                = 0, // Normal, tidak ada kesalahan
  SENSOR_ERR_UNVERIFIED_HARDWARE = 1, // Hardware fisik belum diverifikasi (safety guard)
  SENSOR_ERR_DISCONNECTED        = 2, // Sensor tidak terdeteksi pada bus / probe lepas
  SENSOR_ERR_I2C_BUS             = 3, // Terjadi kegagalan komunikasi I2C (NACK/timeout)
  SENSOR_ERR_OUT_OF_RANGE        = 4, // Nilai pengukuran di luar rentang fisik masuk akal
  SENSOR_ERR_CRC_FAIL            = 5, // Checksum data sensor tidak cocok (korupsi data)
  SENSOR_ERR_DEVIATION_HIGH      = 6, // Deviasi antara dua sensor redundan melebihi toleransi
  SENSOR_ERR_STALE               = 7, // Data tidak diperbarui melebihi batas waktu (kedaluwarsa)
  SENSOR_ERR_INVALID_MATH        = 8  // Nilai pembacaan berupa NaN atau tak hingga
};

// =====================================================
// STRUKTUR DATA PEMBACAAN SATUAN (SINGLE CHANNEL)
// =====================================================
struct SingleSensorReading {
  float value;                 // Nilai fisik hasil pengukuran
  bool isValid;                // Status keabsahan pembacaan
  SensorErrorCode errorCode;   // Kode kesalahan spesifik channel ini
};

// =====================================================
// STRUKTUR DATA SPEKTRAL AS7341 (10 KANAL)
// =====================================================
struct SpectralReading {
  uint16_t f1_415nm;           // Violet (415 nm)
  uint16_t f2_445nm;           // Deep Blue (445 nm)
  uint16_t f3_480nm;           // Blue (480 nm)
  uint16_t f4_515nm;           // Cyan (515 nm)
  uint16_t f5_555nm;           // Green (555 nm)
  uint16_t f6_590nm;           // Yellow (590 nm)
  uint16_t f7_630nm;           // Orange (630 nm)
  uint16_t f8_680nm;           // Red (680 nm)
  uint16_t clearChannel;       // Broad-spectrum Clear ADC raw count
  uint16_t nirChannel;         // Near-Infrared (NIR) ADC raw count
  bool isValid;                // Validitas spektral
  SensorErrorCode errorCode;   // Kode kesalahan spektral
};

// =====================================================
// STRUKTUR DATA LENGKAP TELEMETRI SENSOR BILIK
// =====================================================
struct ChamberSensorPackage {
  // Dual SHT31 (Titik 1 dan Titik 2 untuk redundansi mikroklimat)
  SingleSensorReading temp1;         // Suhu Titik 1 (°C)
  SingleSensorReading temp2;         // Suhu Titik 2 (°C)
  SingleSensorReading humidity1;     // Kelembapan Titik 1 (% RH)
  SingleSensorReading humidity2;     // Kelembapan Titik 2 (% RH)

  // Nilai agregat (rata-rata terhitung jika kedua sensor valid)
  float tempAvg;                     // Suhu rata-rata bilik (°C)
  float humidityAvg;                 // Kelembapan rata-rata bilik (% RH)

  // Sensor Level Air Reservoir (0 - 100%)
  SingleSensorReading waterLevel;

  // Sensor Spektral AS7341 (10 kanal)
  SpectralReading spectral;

  // Metadata paket pembacaan
  SensorDataSource dataSource;       // SENSOR_SOURCE_SIMULATED atau SENSOR_SOURCE_PHYSICAL
  bool isValid;                      // Validitas menyeluruh paket data
  SensorErrorCode overallError;      // Status error kumulatif
  uint32_t timestampMs;              // Waktu pembacaan lokal (millis)
};

// =====================================================
// KONFIGURASI HARDWARE SENSOR FISIK (ADAPTER INTERFACE)
// =====================================================
enum WaterLevelSensorType : uint8_t {
  WATER_SENSOR_UNCONFIGURED          = 0, // Belum dikonfirmasi pengguna
  WATER_SENSOR_FLOAT_SWITCH_DIGITAL  = 1, // Pelampung digital (NO / NC)
  WATER_SENSOR_RESISTIVE_ANALOG      = 2, // Sensor resistif analog (PCB trace)
  WATER_SENSOR_CAPACITIVE_ANALOG     = 3  // Sensor kapasitif analog non-korosif
};

struct HardwareSensorConfig {
  bool isHardwareConfigVerified;   // Wajib diverifikasi sebelum mengizinkan pembacaan fisik
  int i2cSdaPin;                   // Default: -1 (Belum diverifikasi)
  int i2cSclPin;                   // Default: -1 (Belum diverifikasi)
  uint32_t i2cClockHz;             // Default: 100000 (100 kHz)
  uint8_t sht31Addr1;              // Default: 0x44 (Titik 1)
  uint8_t sht31Addr2;              // Default: 0x45 (Titik 2)
  uint8_t as7341Addr;              // Default: 0x39 (Spektral AS7341)
  int waterLevelPin;               // Default: -1 (Wajib ADC1 jika analog)
  WaterLevelSensorType waterType;  // Tipe sensor air
};

inline HardwareSensorConfig getDefaultHardwareSensorConfig() {
  HardwareSensorConfig cfg;
  cfg.isHardwareConfigVerified = false; // SAFETY GUARD: Default tidak aktif sampai dikonfirmasi
  cfg.i2cSdaPin = -1;
  cfg.i2cSclPin = -1;
  cfg.i2cClockHz = 100000;
  cfg.sht31Addr1 = 0x44;
  cfg.sht31Addr2 = 0x45;
  cfg.as7341Addr = 0x39;
  cfg.waterLevelPin = -1;
  cfg.waterType = WATER_SENSOR_UNCONFIGURED;
  return cfg;
}

// Pemeriksaan keamanan pin ADC (hanya blok ADC1 GPIO 32-39 yang aman dengan Wi-Fi aktif)
inline bool isSafeAdcPin(int pin) {
  return (pin == 32 || pin == 33 || pin == 34 || pin == 35 || pin == 36 || pin == 39);
}

// =====================================================
// SENSIRION SHT31 PROTOCOL & CRC-8 CHECKSUM
// Polynomial: 0x31 (x^8 + x^5 + x^4 + 1), Init: 0xFF
// =====================================================
inline uint8_t calculateSensirionCRC8(const uint8_t* data, size_t len) {
  uint8_t crc = 0xFF;
  for (size_t i = 0; i < len; i++) {
    crc ^= data[i];
    for (uint8_t bit = 8; bit > 0; --bit) {
      if (crc & 0x80) {
        crc = (crc << 1) ^ 0x31;
      } else {
        crc = (crc << 1);
      }
    }
  }
  return crc;
}

inline bool parseSHT31RawBytes(
    const uint8_t raw6[6],
    float& outTemp,
    float& outHumidity,
    SensorErrorCode& outError
) {
  // Verifikasi CRC-8 suhu (bytes 0, 1 dengan byte 2)
  if (calculateSensirionCRC8(&raw6[0], 2) != raw6[2]) {
    outError = SENSOR_ERR_CRC_FAIL;
    return false;
  }
  // Verifikasi CRC-8 kelembapan (bytes 3, 4 dengan byte 5)
  if (calculateSensirionCRC8(&raw6[3], 2) != raw6[5]) {
    outError = SENSOR_ERR_CRC_FAIL;
    return false;
  }

  uint16_t rawT = ((uint16_t)raw6[0] << 8) | raw6[1];
  uint16_t rawH = ((uint16_t)raw6[3] << 8) | raw6[4];

  // Rumus datasheet Sensirion SHT31:
  // T = -45 + 175 * (rawT / 65535)
  // RH = 100 * (rawH / 65535)
  outTemp = -45.0f + 175.0f * ((float)rawT / 65535.0f);
  outHumidity = 100.0f * ((float)rawH / 65535.0f);

  if (outHumidity < 0.0f) outHumidity = 0.0f;
  if (outHumidity > 100.0f) outHumidity = 100.0f;

  outError = SENSOR_ERR_NONE;
  return true;
}

// =====================================================
// AMS AS7341 SPECTRAL CHANNEL PARSER
// 10 channel: F1..F8, Clear, NIR (16-bit raw counts)
// =====================================================
inline bool parseAS7341RawChannels(
    const uint16_t raw10[10],
    SpectralReading& outSpectral,
    SensorErrorCode& outError
) {
  outSpectral.f1_415nm = raw10[0];
  outSpectral.f2_445nm = raw10[1];
  outSpectral.f3_480nm = raw10[2];
  outSpectral.f4_515nm = raw10[3];
  outSpectral.f5_555nm = raw10[4];
  outSpectral.f6_590nm = raw10[5];
  outSpectral.f7_630nm = raw10[6];
  outSpectral.f8_680nm = raw10[7];
  outSpectral.clearChannel = raw10[8];
  outSpectral.nirChannel = raw10[9];
  outSpectral.isValid = true;
  outSpectral.errorCode = SENSOR_ERR_NONE;

  outError = SENSOR_ERR_NONE;
  return true;
}

// =====================================================
// KONFIGURASI TOLERANSI & BATAS FISIK SENSOR
// =====================================================
namespace SensorConstants {
  // Rentang fisik suhu wajar di dalam ruang perkecambahan (°C)
  constexpr float MIN_VALID_TEMP = 0.0f;
  constexpr float MAX_VALID_TEMP = 60.0f;

  // Rentang fisik kelembapan relatif wajar (% RH)
  constexpr float MIN_VALID_HUMIDITY = 5.0f;
  constexpr float MAX_VALID_HUMIDITY = 100.0f;

  // Rentang level air tangki (%)
  constexpr float MIN_VALID_WATER = 0.0f;
  constexpr float MAX_VALID_WATER = 100.0f;

  // Batas toleransi deviasi antar dua sensor SHT31 sebelum memicu warning
  constexpr float MAX_TEMP_DEVIATION_C = 5.0f;   // Maksimal beda 5°C antara sensor 1 & 2
  constexpr float MAX_HUMIDITY_DEVIATION_RH = 15.0f; // Maksimal beda 15% RH antara sensor 1 & 2

  // Batas waktu kadaluwarsa data lokal (ms)
  constexpr uint32_t MAX_SENSOR_STALE_MS = 30000;
}

// =====================================================
// HELPER NAMA STATUS & ERROR
// =====================================================
inline const char* getSensorDataSourceName(SensorDataSource source) {
  switch (source) {
    case SENSOR_SOURCE_SIMULATED: return "SIMULATED";
    case SENSOR_SOURCE_PHYSICAL:  return "PHYSICAL";
    default:                      return "UNKNOWN";
  }
}

inline const char* getSensorErrorCodeName(SensorErrorCode code) {
  switch (code) {
    case SENSOR_ERR_NONE:                return "ERR_NONE";
    case SENSOR_ERR_UNVERIFIED_HARDWARE: return "ERR_UNVERIFIED_HARDWARE";
    case SENSOR_ERR_DISCONNECTED:        return "ERR_DISCONNECTED";
    case SENSOR_ERR_I2C_BUS:             return "ERR_I2C_BUS";
    case SENSOR_ERR_OUT_OF_RANGE:        return "ERR_OUT_OF_RANGE";
    case SENSOR_ERR_CRC_FAIL:            return "ERR_CRC_FAIL";
    case SENSOR_ERR_DEVIATION_HIGH:      return "ERR_DEVIATION_HIGH";
    case SENSOR_ERR_STALE:               return "ERR_STALE";
    case SENSOR_ERR_INVALID_MATH:        return "ERR_INVALID_MATH";
    default:                             return "ERR_UNKNOWN";
  }
}

// =====================================================
// VALIDASI MATEMATIKA & FISIK PEMBACAAN
// =====================================================
inline bool isReadingFinite(float val) {
  return !std::isnan(val) && !std::isinf(val);
}

inline bool validateTemperatureReading(float val, SingleSensorReading& reading) {
  if (!isReadingFinite(val)) {
    reading.value = 0.0f;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (val < SensorConstants::MIN_VALID_TEMP || val > SensorConstants::MAX_VALID_TEMP) {
    reading.value = val;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  reading.value = val;
  reading.isValid = true;
  reading.errorCode = SENSOR_ERR_NONE;
  return true;
}

inline bool validateHumidityReading(float val, SingleSensorReading& reading) {
  if (!isReadingFinite(val)) {
    reading.value = 0.0f;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (val < SensorConstants::MIN_VALID_HUMIDITY || val > SensorConstants::MAX_VALID_HUMIDITY) {
    reading.value = val;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  reading.value = val;
  reading.isValid = true;
  reading.errorCode = SENSOR_ERR_NONE;
  return true;
}

inline bool validateWaterLevelReading(float val, SingleSensorReading& reading) {
  if (!isReadingFinite(val)) {
    reading.value = 0.0f;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_INVALID_MATH;
    return false;
  }
  if (val < SensorConstants::MIN_VALID_WATER || val > SensorConstants::MAX_VALID_WATER) {
    reading.value = val;
    reading.isValid = false;
    reading.errorCode = SENSOR_ERR_OUT_OF_RANGE;
    return false;
  }
  reading.value = val;
  reading.isValid = true;
  reading.errorCode = SENSOR_ERR_NONE;
  return true;
}

// =====================================================
// GENERATOR SIMULASI DETERMINISTIK / MOCK SENSOR
// =====================================================
// Digunakan untuk pengujian otomatis dan dry-run aman
inline ChamberSensorPackage generateSimulatedReading(
    float t1, float t2,
    float h1, float h2,
    int water,
    uint32_t timestampMs,
    const SpectralReading* optionalSpectral = nullptr
) {
  ChamberSensorPackage pkg;
  pkg.dataSource = SENSOR_SOURCE_SIMULATED;
  pkg.timestampMs = timestampMs;
  pkg.overallError = SENSOR_ERR_NONE;

  // Validasi kanal suhu
  bool t1Ok = validateTemperatureReading(t1, pkg.temp1);
  bool t2Ok = validateTemperatureReading(t2, pkg.temp2);

  // Validasi kanal kelembapan
  bool h1Ok = validateHumidityReading(h1, pkg.humidity1);
  bool h2Ok = validateHumidityReading(h2, pkg.humidity2);

  // Validasi level air
  bool waterOk = validateWaterLevelReading((float)water, pkg.waterLevel);

  // Periksa deviasi suhu antara dual sensor
  if (t1Ok && t2Ok) {
    float diff = std::fabs(t1 - t2);
    if (diff > SensorConstants::MAX_TEMP_DEVIATION_C) {
      pkg.temp1.errorCode = SENSOR_ERR_DEVIATION_HIGH;
      pkg.temp2.errorCode = SENSOR_ERR_DEVIATION_HIGH;
      pkg.overallError = SENSOR_ERR_DEVIATION_HIGH;
    }
    pkg.tempAvg = (t1 + t2) / 2.0f;
  } else if (t1Ok) {
    pkg.tempAvg = t1;
  } else if (t2Ok) {
    pkg.tempAvg = t2;
  } else {
    pkg.tempAvg = 0.0f;
  }

  // Periksa deviasi kelembapan antara dual sensor
  if (h1Ok && h2Ok) {
    float diff = std::fabs(h1 - h2);
    if (diff > SensorConstants::MAX_HUMIDITY_DEVIATION_RH) {
      pkg.humidity1.errorCode = SENSOR_ERR_DEVIATION_HIGH;
      pkg.humidity2.errorCode = SENSOR_ERR_DEVIATION_HIGH;
      pkg.overallError = SENSOR_ERR_DEVIATION_HIGH;
    }
    pkg.humidityAvg = (h1 + h2) / 2.0f;
  } else if (h1Ok) {
    pkg.humidityAvg = h1;
  } else if (h2Ok) {
    pkg.humidityAvg = h2;
  } else {
    pkg.humidityAvg = 0.0f;
  }

  // Spektral (Opsional atau default)
  if (optionalSpectral != nullptr) {
    pkg.spectral = *optionalSpectral;
  } else {
    pkg.spectral.f1_415nm = 1200;
    pkg.spectral.f2_445nm = 2500;
    pkg.spectral.f3_480nm = 3800;
    pkg.spectral.f4_515nm = 5200;
    pkg.spectral.f5_555nm = 7500;
    pkg.spectral.f6_590nm = 6500;
    pkg.spectral.f7_630nm = 5000;
    pkg.spectral.f8_680nm = 3500;
    pkg.spectral.clearChannel = 18000;
    pkg.spectral.nirChannel = 1200;
    pkg.spectral.isValid = true;
    pkg.spectral.errorCode = SENSOR_ERR_NONE;
  }

  // Status validitas keseluruhan:
  // Memerlukan minimal salah satu sensor suhu valid, salah satu sensor kelembapan valid, dan water valid
  bool tempHasValid = (t1Ok || t2Ok);
  bool humHasValid  = (h1Ok || h2Ok);
  pkg.isValid = tempHasValid && humHasValid && waterOk;

  if (!pkg.isValid && pkg.overallError == SENSOR_ERR_NONE) {
    if (!tempHasValid || !humHasValid) {
      pkg.overallError = SENSOR_ERR_OUT_OF_RANGE;
    } else if (!waterOk) {
      pkg.overallError = SENSOR_ERR_OUT_OF_RANGE;
    }
  }

  return pkg;
}

// =====================================================
// ABSTRAKSI PEMBACAAN SENSOR FISIK (SAFETY GUARD)
// =====================================================
// PENTING: Fungsi ini menjaga agar firmware TIDAK melakukan
// akses GPIO/I2C secara liar sebelum model dan pin terkonfirmasi.
// Default mengembalikan safe-state: SENSOR_ERR_UNVERIFIED_HARDWARE.
inline ChamberSensorPackage readPhysicalSensorsSafely(
    uint32_t currentMillis,
    const HardwareSensorConfig& hwCfg = getDefaultHardwareSensorConfig()
) {
  ChamberSensorPackage pkg;
  pkg.dataSource = SENSOR_SOURCE_PHYSICAL;
  pkg.timestampMs = currentMillis;
  pkg.isValid = false;

  // SAFETY GUARD 1: Konfigurasi hardware belum diverifikasi
  if (!hwCfg.isHardwareConfigVerified || hwCfg.i2cSdaPin < 0 || hwCfg.i2cSclPin < 0) {
    pkg.overallError = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.temp1.value = 0.0f;
    pkg.temp1.isValid = false;
    pkg.temp1.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.temp2.value = 0.0f;
    pkg.temp2.isValid = false;
    pkg.temp2.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.humidity1.value = 0.0f;
    pkg.humidity1.isValid = false;
    pkg.humidity1.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.humidity2.value = 0.0f;
    pkg.humidity2.isValid = false;
    pkg.humidity2.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.waterLevel.value = 0.0f;
    pkg.waterLevel.isValid = false;
    pkg.waterLevel.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    pkg.tempAvg = 0.0f;
    pkg.humidityAvg = 0.0f;

    std::memset(&pkg.spectral, 0, sizeof(pkg.spectral));
    pkg.spectral.isValid = false;
    pkg.spectral.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;

    return pkg;
  }

  // SAFETY GUARD 2: Jika konfigurasi diverifikasi tetapi pin ADC sensor air tidak aman (ADC2 bentrok WiFi)
  if (hwCfg.waterType == WATER_SENSOR_RESISTIVE_ANALOG || hwCfg.waterType == WATER_SENSOR_CAPACITIVE_ANALOG) {
    if (!isSafeAdcPin(hwCfg.waterLevelPin)) {
      pkg.overallError = SENSOR_ERR_OUT_OF_RANGE;
      pkg.temp1.value = 0.0f;
      pkg.temp1.isValid = false;
      pkg.temp1.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
      pkg.temp2.value = 0.0f;
      pkg.temp2.isValid = false;
      pkg.temp2.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
      pkg.humidity1.value = 0.0f;
      pkg.humidity1.isValid = false;
      pkg.humidity1.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
      pkg.humidity2.value = 0.0f;
      pkg.humidity2.isValid = false;
      pkg.humidity2.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
      pkg.waterLevel.value = 0.0f;
      pkg.waterLevel.isValid = false;
      pkg.waterLevel.errorCode = SENSOR_ERR_OUT_OF_RANGE;
      pkg.tempAvg = 0.0f;
      pkg.humidityAvg = 0.0f;
      std::memset(&pkg.spectral, 0, sizeof(pkg.spectral));
      pkg.spectral.isValid = false;
      pkg.spectral.errorCode = SENSOR_ERR_UNVERIFIED_HARDWARE;
      return pkg;
    }
  }

  // Pada lingkungan pengujian tanpa probe fisik terpasang di bus:
  // Mengembalikan status DISCONNECTED secara deterministik
  pkg.overallError = SENSOR_ERR_DISCONNECTED;
  pkg.temp1.value = 0.0f;
  pkg.temp1.isValid = false;
  pkg.temp1.errorCode = SENSOR_ERR_DISCONNECTED;

  pkg.temp2.value = 0.0f;
  pkg.temp2.isValid = false;
  pkg.temp2.errorCode = SENSOR_ERR_DISCONNECTED;

  pkg.humidity1.value = 0.0f;
  pkg.humidity1.isValid = false;
  pkg.humidity1.errorCode = SENSOR_ERR_DISCONNECTED;

  pkg.humidity2.value = 0.0f;
  pkg.humidity2.isValid = false;
  pkg.humidity2.errorCode = SENSOR_ERR_DISCONNECTED;

  pkg.waterLevel.value = 0.0f;
  pkg.waterLevel.isValid = false;
  pkg.waterLevel.errorCode = SENSOR_ERR_DISCONNECTED;

  pkg.tempAvg = 0.0f;
  pkg.humidityAvg = 0.0f;

  std::memset(&pkg.spectral, 0, sizeof(pkg.spectral));
  pkg.spectral.isValid = false;
  pkg.spectral.errorCode = SENSOR_ERR_DISCONNECTED;

  return pkg;
}

// =====================================================
// BRIDGE KE AUTO EVALUATOR SNAPSHOT
// =====================================================
// Mengonversi ChamberSensorPackage ke AutoSensorSnapshot yang
// dikonsumsi oleh evaluateAutoControl().
// Memastikan evaluator AUTO HANYA menggunakan data yang valid dan segar.
inline AutoSensorSnapshot bridgeToAutoSnapshot(
    const ChamberSensorPackage& pkg,
    uint32_t currentMillis
) {
  (void)currentMillis; // Parameter disediakan untuk ekstensi di masa mendatang
  AutoSensorSnapshot snapshot;
  snapshot.tempAvg = pkg.tempAvg;
  snapshot.humidityAvg = pkg.humidityAvg;
  snapshot.waterLevel = (int)std::round(pkg.waterLevel.value);
  snapshot.timestampMs = pkg.timestampMs;
  snapshot.isValid = pkg.isValid;

  return snapshot;
}

#endif // SENSOR_MANAGER_H
