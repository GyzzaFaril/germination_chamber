#ifndef CHAMBER_CONFIG_H
#define CHAMBER_CONFIG_H

#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <stddef.h>
#include <stdio.h>
#include <cmath>
#include <ArduinoJson.h>

// =====================================================
// KONSTANTA & SKEMA VERSI KONFIGURASI
// =====================================================
#define CONFIG_MAGIC 0x4743484D       // ASCII "GCHM" (Germination CHaMber)
#define CURRENT_CONFIG_SCHEMA_VERSION 1
#define NVS_NAMESPACE "chamber_cfg"
#define NVS_KEY_BLOB  "config"

// Batas fisik parameter mikroklimat (sesuai backend SetpointsService)
#define MIN_TEMP_C         0.0f
#define MAX_TEMP_C         50.0f

#define MIN_HUMIDITY_PCT   0.0f
#define MAX_HUMIDITY_PCT   100.0f

#define MIN_LIGHT_LUX      0U
#define MAX_LIGHT_LUX      20000U

#define MIN_FAN_SPEED_PCT  0U
#define MAX_FAN_SPEED_PCT  100U

#define MIN_TIMING_SEC     0U
#define MAX_TIMING_SEC     3600U

// =====================================================
// ENUMERASI OPERATING MODE & STATUS KONFIRMASI
// =====================================================
enum OperatingMode : uint8_t {
  MODE_MANUAL = 0,
  MODE_AUTO   = 1
};

enum ConfigStatus : uint8_t {
  CONFIG_STATUS_DEFAULT_UNCONFIRMED = 0, // Fallback default firmware, belum dikonfirmasi dari server/pengguna
  CONFIG_STATUS_CONFIRMED           = 1  // Telah dikonfirmasi dan divalidasi dari backend/pengguna
};

// =====================================================
// STRUKTUR DATA KONFIGURASI CHAMBER (PACKED MEMORY)
// =====================================================
#pragma pack(push, 1)
struct ChamberConfig {
  uint32_t magic;          // Header magic verification (CONFIG_MAGIC)
  uint16_t schemaVersion;  // Versi skema konfigurasi untuk backward compatibility
  uint8_t  status;         // ConfigStatus (0 = DEFAULT_UNCONFIRMED, 1 = CONFIRMED)
  uint8_t  operatingMode;  // OperatingMode (0 = MANUAL, 1 = AUTO)
  uint32_t configVersion;  // Sequence / revision number dari backend (monotonik)
  uint32_t modeVersion;    // Sequence / revision number untuk mode operasi dari backend (monotonik)

  char slaveKey[16];       // Identitas chamber (misal "slave1")

  // Parameter Suhu (°C)
  float tempSetpoint;      // Target suhu mikroklimat
  float tempLower;         // Batas bawah suhu (tempLower <= tempSetpoint)
  float tempUpper;         // Batas atas suhu (tempSetpoint <= tempUpper)

  // Parameter Kelembapan (%)
  float humiditySetpoint;  // Target kelembaban mikroklimat
  float humidityLower;     // Batas bawah kelembaban (humidityLower <= humiditySetpoint)
  float humidityUpper;     // Batas atas kelembaban (humiditySetpoint <= humidityUpper)

  // Parameter Intensitas Cahaya (Lux / Raw Count)
  uint32_t lightSetpoint;  // Target intensitas cahaya
  uint32_t lightLower;     // Batas bawah cahaya (lightLower <= lightSetpoint)
  uint32_t lightUpper;     // Batas atas cahaya (lightSetpoint <= lightUpper)

  // Parameter Ventilasi / Kecepatan Kipas (%)
  uint8_t intakeFanSpeed;  // Kecepatan default kipas intake (0 - 100%)
  uint8_t exhaustFanSpeed; // Kecepatan default kipas exhaust (0 - 100%)

  // Parameter Pewaktuan Aktuator (Detik)
  uint16_t blowerDelay;    // Delay blower aktif setelah mist maker (0 - 3600 detik)
  uint16_t mistOff;        // Durasi mist maker off saat intermiten (0 - 3600 detik)

  uint32_t checksum;       // CRC32 checksum atas seluruh field sebelum checksum
};
#pragma pack(pop)

// =====================================================
// UTILITAS CRC32 (IEEE 802.3 STANDARD)
// =====================================================
inline uint32_t calculateConfigCRC32(const ChamberConfig* cfg) {
  if (cfg == NULL) return 0;

  // Hitung CRC32 atas seluruh isi struct hingga sebelum field checksum
  size_t length = offsetof(ChamberConfig, checksum);
  const uint8_t* p = (const uint8_t*)cfg;
  uint32_t crc = 0xFFFFFFFF;

  for (size_t i = 0; i < length; i++) {
    uint8_t byte = p[i];
    crc ^= byte;
    for (uint8_t j = 0; j < 8; j++) {
      uint32_t mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xEDB88320 & mask);
    }
  }
  return ~crc;
}

// =====================================================
// KONFIGURASI DEFAULT EKSPLISIT (DEFAULT_UNCONFIRMED)
// =====================================================
inline ChamberConfig getDefaultChamberConfig() {
  ChamberConfig cfg;
  memset(&cfg, 0, sizeof(ChamberConfig));

  cfg.magic = CONFIG_MAGIC;
  cfg.schemaVersion = CURRENT_CONFIG_SCHEMA_VERSION;
  cfg.status = CONFIG_STATUS_DEFAULT_UNCONFIRMED;
  cfg.operatingMode = MODE_MANUAL; // Default aman: MANUAL saat startup pertama
  cfg.configVersion = 0;
  cfg.modeVersion = 0;

  strncpy(cfg.slaveKey, "slave1", sizeof(cfg.slaveKey) - 1);
  cfg.slaveKey[sizeof(cfg.slaveKey) - 1] = '\0';

  // Nilai default konservatif sesuai SetpointData.initial() dan database schema
  cfg.tempSetpoint = 28.0f;
  cfg.tempLower = 26.0f;
  cfg.tempUpper = 30.0f;

  cfg.humiditySetpoint = 85.0f;
  cfg.humidityLower = 80.0f;
  cfg.humidityUpper = 90.0f;

  cfg.lightSetpoint = 7000;
  cfg.lightLower = 6000;
  cfg.lightUpper = 8000;

  cfg.intakeFanSpeed = 60;
  cfg.exhaustFanSpeed = 50;

  cfg.blowerDelay = 60;
  cfg.mistOff = 50;

  cfg.checksum = calculateConfigCRC32(&cfg);
  return cfg;
}

// =====================================================
// VALIDASI PARAMETER & ATURAN RELASIONAL KONFIGURASI
// =====================================================
inline bool validateChamberConfig(const ChamberConfig& cfg, char* errorReason, size_t maxErrorLen) {
  if (errorReason != NULL && maxErrorLen > 0) {
    errorReason[0] = '\0';
  }

  // 1. Verifikasi Header Magic & Versi Skema
  if (cfg.magic != CONFIG_MAGIC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Magic header invalid (expected 0x%08X, got 0x%08X)", CONFIG_MAGIC, cfg.magic);
    return false;
  }
  if (cfg.schemaVersion != CURRENT_CONFIG_SCHEMA_VERSION) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi skema tidak didukung (expected v%d, got v%d)", CURRENT_CONFIG_SCHEMA_VERSION, cfg.schemaVersion);
    return false;
  }

  // 2. Verifikasi Status & Mode Operasi
  if (cfg.status != CONFIG_STATUS_DEFAULT_UNCONFIRMED && cfg.status != CONFIG_STATUS_CONFIRMED) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "ConfigStatus invalid: %d", cfg.status);
    return false;
  }
  if (cfg.operatingMode != MODE_MANUAL && cfg.operatingMode != MODE_AUTO) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "OperatingMode invalid: %d", cfg.operatingMode);
    return false;
  }

  // 3. Verifikasi Identitas Chamber (slaveKey)
  if (strlen(cfg.slaveKey) == 0 || strncmp(cfg.slaveKey, "slave", 5) != 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey invalid (wajib diawali 'slave'): '%s'", cfg.slaveKey);
    return false;
  }

  // 4. Verifikasi Rentang Individual Suhu (0.0 - 50.0 °C)
  if (cfg.tempSetpoint < MIN_TEMP_C || cfg.tempSetpoint > MAX_TEMP_C) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "tempSetpoint di luar rentang [%.1f - %.1f]: %.2f", MIN_TEMP_C, MAX_TEMP_C, cfg.tempSetpoint);
    return false;
  }
  if (cfg.tempLower < MIN_TEMP_C || cfg.tempLower > MAX_TEMP_C) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "tempLower di luar rentang [%.1f - %.1f]: %.2f", MIN_TEMP_C, MAX_TEMP_C, cfg.tempLower);
    return false;
  }
  if (cfg.tempUpper < MIN_TEMP_C || cfg.tempUpper > MAX_TEMP_C) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "tempUpper di luar rentang [%.1f - %.1f]: %.2f", MIN_TEMP_C, MAX_TEMP_C, cfg.tempUpper);
    return false;
  }

  // 5. Verifikasi Relasional Suhu (tempLower <= tempSetpoint <= tempUpper)
  if (cfg.tempLower > cfg.tempSetpoint) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "tempLower (%.2f) > tempSetpoint (%.2f)", cfg.tempLower, cfg.tempSetpoint);
    return false;
  }
  if (cfg.tempSetpoint > cfg.tempUpper) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "tempSetpoint (%.2f) > tempUpper (%.2f)", cfg.tempSetpoint, cfg.tempUpper);
    return false;
  }

  // 6. Verifikasi Rentang Individual Kelembapan (0.0 - 100.0 %)
  if (cfg.humiditySetpoint < MIN_HUMIDITY_PCT || cfg.humiditySetpoint > MAX_HUMIDITY_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "humiditySetpoint di luar rentang [%.1f - %.1f]: %.2f", MIN_HUMIDITY_PCT, MAX_HUMIDITY_PCT, cfg.humiditySetpoint);
    return false;
  }
  if (cfg.humidityLower < MIN_HUMIDITY_PCT || cfg.humidityLower > MAX_HUMIDITY_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "humidityLower di luar rentang [%.1f - %.1f]: %.2f", MIN_HUMIDITY_PCT, MAX_HUMIDITY_PCT, cfg.humidityLower);
    return false;
  }
  if (cfg.humidityUpper < MIN_HUMIDITY_PCT || cfg.humidityUpper > MAX_HUMIDITY_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "humidityUpper di luar rentang [%.1f - %.1f]: %.2f", MIN_HUMIDITY_PCT, MAX_HUMIDITY_PCT, cfg.humidityUpper);
    return false;
  }

  // 7. Verifikasi Relasional Kelembapan (humidityLower <= humiditySetpoint <= humidityUpper)
  if (cfg.humidityLower > cfg.humiditySetpoint) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "humidityLower (%.2f) > humiditySetpoint (%.2f)", cfg.humidityLower, cfg.humiditySetpoint);
    return false;
  }
  if (cfg.humiditySetpoint > cfg.humidityUpper) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "humiditySetpoint (%.2f) > humidityUpper (%.2f)", cfg.humiditySetpoint, cfg.humidityUpper);
    return false;
  }

  // 8. Verifikasi Rentang Individual Cahaya (0 - 20000 Lux)
  if (cfg.lightSetpoint > MAX_LIGHT_LUX) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "lightSetpoint di luar rentang [0 - %u]: %u", MAX_LIGHT_LUX, cfg.lightSetpoint);
    return false;
  }
  if (cfg.lightLower > MAX_LIGHT_LUX) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "lightLower di luar rentang [0 - %u]: %u", MAX_LIGHT_LUX, cfg.lightLower);
    return false;
  }
  if (cfg.lightUpper > MAX_LIGHT_LUX) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "lightUpper di luar rentang [0 - %u]: %u", MAX_LIGHT_LUX, cfg.lightUpper);
    return false;
  }

  // 9. Verifikasi Relasional Cahaya (lightLower <= lightSetpoint <= lightUpper)
  if (cfg.lightLower > cfg.lightSetpoint) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "lightLower (%u) > lightSetpoint (%u)", cfg.lightLower, cfg.lightSetpoint);
    return false;
  }
  if (cfg.lightSetpoint > cfg.lightUpper) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "lightSetpoint (%u) > lightUpper (%u)", cfg.lightSetpoint, cfg.lightUpper);
    return false;
  }

  // 10. Verifikasi Kecepatan Kipas (0 - 100 %)
  if (cfg.intakeFanSpeed > MAX_FAN_SPEED_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "intakeFanSpeed di luar rentang [0 - %u]: %u", MAX_FAN_SPEED_PCT, cfg.intakeFanSpeed);
    return false;
  }
  if (cfg.exhaustFanSpeed > MAX_FAN_SPEED_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "exhaustFanSpeed di luar rentang [0 - %u]: %u", MAX_FAN_SPEED_PCT, cfg.exhaustFanSpeed);
    return false;
  }

  // 11. Verifikasi Pewaktuan (0 - 3600 detik)
  if (cfg.blowerDelay > MAX_TIMING_SEC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "blowerDelay di luar rentang [0 - %u]: %u", MAX_TIMING_SEC, cfg.blowerDelay);
    return false;
  }
  if (cfg.mistOff > MAX_TIMING_SEC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "mistOff di luar rentang [0 - %u]: %u", MAX_TIMING_SEC, cfg.mistOff);
    return false;
  }

  return true;
}

// =====================================================
// PENGECEKAN IDENTITAS KONFIGURASI (DIRTY CHECKING)
// =====================================================
inline bool isConfigEqual(const ChamberConfig& a, const ChamberConfig& b) {
  // Bandingkan seluruh parameter fungsionalitas
  if (a.schemaVersion != b.schemaVersion) return false;
  if (a.status != b.status) return false;
  if (a.operatingMode != b.operatingMode) return false;
  if (a.configVersion != b.configVersion) return false;
  if (a.modeVersion != b.modeVersion) return false;
  if (strncmp(a.slaveKey, b.slaveKey, sizeof(a.slaveKey)) != 0) return false;

  if (a.tempSetpoint != b.tempSetpoint) return false;
  if (a.tempLower != b.tempLower) return false;
  if (a.tempUpper != b.tempUpper) return false;

  if (a.humiditySetpoint != b.humiditySetpoint) return false;
  if (a.humidityLower != b.humidityLower) return false;
  if (a.humidityUpper != b.humidityUpper) return false;

  if (a.lightSetpoint != b.lightSetpoint) return false;
  if (a.lightLower != b.lightLower) return false;
  if (a.lightUpper != b.lightUpper) return false;

  if (a.intakeFanSpeed != b.intakeFanSpeed) return false;
  if (a.exhaustFanSpeed != b.exhaustFanSpeed) return false;

  if (a.blowerDelay != b.blowerDelay) return false;
  if (a.mistOff != b.mistOff) return false;

  return true;
}

// =====================================================
// DESERIALISASI & VALIDASI PAYLOAD SETPOINT MQTT
// =====================================================
inline bool parseAndValidateSetpointPayload(
  const char* jsonStr,
  const ChamberConfig& currentActive,
  ChamberConfig& outConfig,
  char* errorReason,
  size_t maxErrorLen,
  uint32_t& outVersion
) {
  if (errorReason && maxErrorLen > 0) errorReason[0] = '\0';
  outVersion = 0;

  if (jsonStr == NULL || strlen(jsonStr) == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload JSON kosong");
    return false;
  }

  if (strlen(jsonStr) > 2048) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload JSON melebihi batas ukuran (maksimal 2048 bytes)");
    return false;
  }

  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, jsonStr);
  if (err) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "JSON parse error: %s", err.c_str());
    return false;
  }

  // 1. Verifikasi field wajib tingkat root: version, slaveKey
  if (doc["version"].isNull()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'version' wajib ada");
    return false;
  }
  uint32_t incomingVersion = (uint32_t)doc["version"];
  outVersion = incomingVersion;

  if (doc["slaveKey"].isNull()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'slaveKey' wajib ada");
    return false;
  }
  const char* incomingSlaveKey = (const char*)doc["slaveKey"];
  if (incomingSlaveKey == NULL || strcmp(incomingSlaveKey, currentActive.slaveKey) != 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey tidak cocok (expected '%s', got '%s')", currentActive.slaveKey, incomingSlaveKey ? incomingSlaveKey : "null");
    return false;
  }

  // 2. Proteksi Versi Monotonik (Mencegah rollback konfigurasi dari pesan MQTT basi)
  // Jika konfigurasi saat ini sudah CONFIRMED, tolak pesan jika versi lebih rendah dari yang sudah tersimpan
  if (currentActive.status == CONFIG_STATUS_CONFIRMED && incomingVersion < currentActive.configVersion) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi kedaluwarsa (incoming v%u < active v%u)", incomingVersion, currentActive.configVersion);
    return false;
  }

  // 3. Verifikasi ketersediaan seluruh parameter wajib (Mencegah konfigurasi parsial)
  // Suhu
  float tTarget, tLower, tUpper;
  if (!doc["temp"].isNull()) {
    if (doc["temp"]["target"].isNull() || doc["temp"]["lower"].isNull() || doc["temp"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field temp (target/lower/upper) tidak lengkap");
      return false;
    }
    tTarget = (float)doc["temp"]["target"];
    tLower = (float)doc["temp"]["lower"];
    tUpper = (float)doc["temp"]["upper"];
  } else if (!doc["tempSetpoint"].isNull() && !doc["tempLower"].isNull() && !doc["tempUpper"].isNull()) {
    tTarget = (float)doc["tempSetpoint"];
    tLower = (float)doc["tempLower"];
    tUpper = (float)doc["tempUpper"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter suhu tidak lengkap atau tidak ditemukan");
    return false;
  }

  if (std::isnan(tTarget) || std::isinf(tTarget) || std::isnan(tLower) || std::isinf(tLower) || std::isnan(tUpper) || std::isinf(tUpper)) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter suhu memuat nilai NaN atau Infinity");
    return false;
  }

  // Kelembapan
  float hTarget, hLower, hUpper;
  if (!doc["humidity"].isNull()) {
    if (doc["humidity"]["target"].isNull() || doc["humidity"]["lower"].isNull() || doc["humidity"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field humidity (target/lower/upper) tidak lengkap");
      return false;
    }
    hTarget = (float)doc["humidity"]["target"];
    hLower = (float)doc["humidity"]["lower"];
    hUpper = (float)doc["humidity"]["upper"];
  } else if (!doc["humiditySetpoint"].isNull() && !doc["humidityLower"].isNull() && !doc["humidityUpper"].isNull()) {
    hTarget = (float)doc["humiditySetpoint"];
    hLower = (float)doc["humidityLower"];
    hUpper = (float)doc["humidityUpper"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter kelembapan tidak lengkap atau tidak ditemukan");
    return false;
  }

  if (std::isnan(hTarget) || std::isinf(hTarget) || std::isnan(hLower) || std::isinf(hLower) || std::isnan(hUpper) || std::isinf(hUpper)) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter kelembapan memuat nilai NaN atau Infinity");
    return false;
  }

  // Cahaya
  uint32_t lTarget, lLower, lUpper;
  if (!doc["light"].isNull()) {
    if (doc["light"]["target"].isNull() || doc["light"]["lower"].isNull() || doc["light"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field light (target/lower/upper) tidak lengkap");
      return false;
    }
    lTarget = (uint32_t)doc["light"]["target"];
    lLower = (uint32_t)doc["light"]["lower"];
    lUpper = (uint32_t)doc["light"]["upper"];
  } else if (!doc["lightSetpoint"].isNull() && !doc["lightLower"].isNull() && !doc["lightUpper"].isNull()) {
    lTarget = (uint32_t)doc["lightSetpoint"];
    lLower = (uint32_t)doc["lightLower"];
    lUpper = (uint32_t)doc["lightUpper"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter cahaya tidak lengkap atau tidak ditemukan");
    return false;
  }

  // Ventilasi
  uint8_t inFan, exFan;
  if (!doc["ventilation"].isNull()) {
    if (doc["ventilation"]["intakeFanSpeed"].isNull() || doc["ventilation"]["exhaustFanSpeed"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field ventilation (intakeFanSpeed/exhaustFanSpeed) tidak lengkap");
      return false;
    }
    inFan = (uint8_t)(int)doc["ventilation"]["intakeFanSpeed"];
    exFan = (uint8_t)(int)doc["ventilation"]["exhaustFanSpeed"];
  } else if (!doc["intakeFanSpeed"].isNull() && !doc["exhaustFanSpeed"].isNull()) {
    inFan = (uint8_t)(int)doc["intakeFanSpeed"];
    exFan = (uint8_t)(int)doc["exhaustFanSpeed"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter ventilasi tidak lengkap atau tidak ditemukan");
    return false;
  }

  // Pewaktuan
  uint16_t bDelay, mOff;
  if (!doc["timing"].isNull()) {
    if (doc["timing"]["blowerDelay"].isNull() || doc["timing"]["mistOff"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field timing (blowerDelay/mistOff) tidak lengkap");
      return false;
    }
    bDelay = (uint16_t)(int)doc["timing"]["blowerDelay"];
    mOff = (uint16_t)(int)doc["timing"]["mistOff"];
  } else if (!doc["blowerDelay"].isNull() && !doc["mistOff"].isNull()) {
    bDelay = (uint16_t)(int)doc["blowerDelay"];
    mOff = (uint16_t)(int)doc["mistOff"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter pewaktuan tidak lengkap atau tidak ditemukan");
    return false;
  }

  // 4. Bangun kandidat konfigurasi lengkap
  ChamberConfig candidate = currentActive;
  candidate.magic = CONFIG_MAGIC;
  candidate.schemaVersion = CURRENT_CONFIG_SCHEMA_VERSION;
  candidate.status = CONFIG_STATUS_CONFIRMED; // Status resmi terkonfirmasi dari backend
  candidate.configVersion = incomingVersion;
  strncpy(candidate.slaveKey, currentActive.slaveKey, sizeof(candidate.slaveKey) - 1);
  candidate.slaveKey[sizeof(candidate.slaveKey) - 1] = '\0';

  candidate.tempSetpoint = tTarget;
  candidate.tempLower = tLower;
  candidate.tempUpper = tUpper;

  candidate.humiditySetpoint = hTarget;
  candidate.humidityLower = hLower;
  candidate.humidityUpper = hUpper;

  candidate.lightSetpoint = lTarget;
  candidate.lightLower = lLower;
  candidate.lightUpper = lUpper;

  candidate.intakeFanSpeed = inFan;
  candidate.exhaustFanSpeed = exFan;

  candidate.blowerDelay = bDelay;
  candidate.mistOff = mOff;

  // 5. Validasi batas rentang fisik dan relasi batas (lower <= target <= upper)
  if (!validateChamberConfig(candidate, errorReason, maxErrorLen)) {
    return false;
  }

  // 6. Hardening: Cek jika versi sama persis dengan konfigurasi aktif yang sudah CONFIRMED
  if (currentActive.status == CONFIG_STATUS_CONFIRMED && incomingVersion == currentActive.configVersion) {
    if (!isConfigEqual(candidate, currentActive)) {
      if (errorReason) {
        snprintf(errorReason, maxErrorLen, "Konflik versi: v%u sudah aktif dengan parameter berbeda", incomingVersion);
      }
      return false;
    }
  }

  outConfig = candidate;
  return true;
}

// =====================================================
// PARSER & VALIDASI PAYLOAD MQTT OPERATING MODE (TAHAP 4)
// Topik: GerminationChamber/{slaveKey}/mode
// Kontrak:
//   - slaveKey: string (harus cocok dengan slaveKey lokal)
//   - mode: string ('auto' atau 'manual', tidak case-sensitive)
//   - version: unsigned integer > 0 (monotonik)
//   - timestamp: number (opsional metadata waktu)
// =====================================================
inline bool parseAndValidateModePayload(
    const char* jsonStr,
    const ChamberConfig& currentActive,
    uint8_t& outMode,
    uint32_t& outVersion,
    bool& outIsIdempotentSame,
    char* errorReason,
    size_t maxErrorLen,
    size_t maxPayloadBytes = 1024) {

  if (errorReason != NULL && maxErrorLen > 0) {
    errorReason[0] = '\0';
  }
  outIsIdempotentSame = false;

  if (jsonStr == NULL || strlen(jsonStr) == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload mode kosong");
    return false;
  }

  // Hardening: Batasi ukuran maksimum payload JSON
  if (strlen(jsonStr) > maxPayloadBytes) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Ukuran payload melebihi batas %u bytes (%u bytes)", (unsigned int)maxPayloadBytes, (unsigned int)strlen(jsonStr));
    return false;
  }

  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, jsonStr);
  if (err) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "JSON parse error: %s", err.c_str());
    return false;
  }

  if (!doc.is<JsonObject>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Root payload harus berupa JSON object");
    return false;
  }

  // 1. Validasi slaveKey
  if (doc["slaveKey"].isNull()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'slaveKey' wajib diisi");
    return false;
  }
  const char* incomingSlave = doc["slaveKey"];
  if (strcmp(incomingSlave, currentActive.slaveKey) != 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey mismatch: topik/aktif '%s' vs payload '%s'", currentActive.slaveKey, incomingSlave);
    return false;
  }

  // 2. Validasi mode ("auto" atau "manual")
  if (doc["mode"].isNull() || !doc["mode"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'mode' wajib diisi berupa string ('auto' atau 'manual')");
    return false;
  }
  const char* modeStr = doc["mode"];
  uint8_t candidateMode = MODE_MANUAL;
  auto equalsIgnoreCase = [](const char* a, const char* b) -> bool {
    if (!a || !b) return false;
    while (*a && *b) {
      char ca = (*a >= 'A' && *a <= 'Z') ? (*a + ('a' - 'A')) : *a;
      char cb = (*b >= 'A' && *b <= 'Z') ? (*b + ('a' - 'A')) : *b;
      if (ca != cb) return false;
      a++;
      b++;
    }
    return (*a == '\0' && *b == '\0');
  };

  if (equalsIgnoreCase(modeStr, "auto")) {
    candidateMode = MODE_AUTO;
  } else if (equalsIgnoreCase(modeStr, "manual")) {
    candidateMode = MODE_MANUAL;
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Mode '%s' tidak dikenal. Hanya 'auto' atau 'manual' yang didukung", modeStr);
    return false;
  }

  // 3. Validasi version
  if (doc["version"].isNull() || !doc["version"].is<unsigned long>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'version' wajib diisi berupa integer positif");
    return false;
  }
  uint32_t incomingVersion = (uint32_t)doc["version"];
  if (incomingVersion == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi mode harus positif (> 0)");
    return false;
  }

  // 4. Periksa monotonic versioning
  if (currentActive.modeVersion > 0 && incomingVersion < currentActive.modeVersion) {
    if (errorReason) {
      snprintf(errorReason, maxErrorLen, "Versi lama ditolak (incoming v%u < active v%u)", incomingVersion, currentActive.modeVersion);
    }
    outVersion = incomingVersion;
    return false;
  }

  // 5. Cek idempoten vs konflik jika versi sama
  if (currentActive.modeVersion > 0 && incomingVersion == currentActive.modeVersion) {
    if (candidateMode == currentActive.operatingMode) {
      // Idempoten: versi sama dan mode sama persis
      outIsIdempotentSame = true;
      outMode = candidateMode;
      outVersion = incomingVersion;
      return true;
    } else {
      // Konflik: versi sama tetapi mode berbeda
      if (errorReason) {
        snprintf(errorReason, maxErrorLen, "Konflik versi: v%u sudah aktif dengan mode '%s'", incomingVersion, currentActive.operatingMode == MODE_AUTO ? "auto" : "manual");
      }
      outVersion = incomingVersion;
      return false;
    }
  }

  outMode = candidateMode;
  outVersion = incomingVersion;
  outIsIdempotentSame = false;
  return true;
}

#endif // CHAMBER_CONFIG_H
