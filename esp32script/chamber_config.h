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
// KONSTANTA & SKEMA VERSI KONFIGURASI (SCHEMA V2)
// =====================================================
#define CONFIG_MAGIC 0x4743484D        // ASCII "GCHM" (Germination CHaMber)
#define CURRENT_CONFIG_SCHEMA_VERSION 2
#define NVS_NAMESPACE "chamber_cfg"
#define NVS_KEY_BLOB  "config_v2"

// Batas fisik parameter mikroklimat & safety
#define MIN_TEMP_C              0.0f
#define MAX_TEMP_C              50.0f

#define MIN_HUMIDITY_PCT        0.0f
#define MAX_HUMIDITY_PCT        100.0f

#define MIN_FAN_SPEED_PCT       0U
#define MAX_FAN_SPEED_PCT       100U

#define MIN_MIST_MAX_ON_SEC     5U     // Minimal 5 detik
#define MAX_MIST_MAX_ON_SEC     600U   // Maksimal 10 menit ON kontinu demi keamanan ultrasonik
#define MIN_MIST_COOLDOWN_SEC   0U
#define MAX_MIST_COOLDOWN_SEC   3600U  // Maksimal 1 jam cooldown

// =====================================================
// ENUMERASI OPERATING MODE & STATUS KONFIRMASI
// =====================================================
enum OperatingMode : uint8_t {
  MODE_MANUAL = 0,
  MODE_AUTO   = 1
};

enum ConfigStatus : uint8_t {
  CONFIG_STATUS_DEFAULT_UNCONFIRMED = 0, // Fallback default firmware, belum dikonfirmasi server
  CONFIG_STATUS_CONFIRMED           = 1  // Telah dikonfirmasi dan divalidasi dari backend/user
};

// =====================================================
// STRUKTUR DATA KONFIGURASI CHAMBER (PACKED MEMORY NVS)
// =====================================================
#pragma pack(push, 1)
struct ChamberConfig {
  uint32_t magic;                // Header magic verification (CONFIG_MAGIC)
  uint16_t schemaVersion;        // Versi skema konfigurasi (v2)
  uint8_t  status;               // ConfigStatus (0 = DEFAULT_UNCONFIRMED, 1 = CONFIRMED)
  uint8_t  operatingMode;        // Summary/legacy OperatingMode (AUTO jika semua AUTO, MANUAL jika ada MANUAL)
  uint8_t  mistMakerMode;        // OperatingMode independen Mist Maker (0 = MANUAL, 1 = AUTO)
  uint8_t  ledHeaterMode;        // OperatingMode independen LED Heater (0 = MANUAL, 1 = AUTO)
  uint8_t  fanMode;              // OperatingMode independen Fan Group PWM (0 = MANUAL, 1 = AUTO)
  uint32_t configVersion;        // Revision number setpoint dari backend (monotonik)
  uint32_t modeVersion;          // Revision number mode operasi dari backend (monotonik)

  char slaveKey[16];             // Identitas chamber (misal "slave1")

  // Parameter Suhu (°C)
  float tempSetpoint;            // Target suhu mikroklimat
  float tempLower;               // Batas bawah suhu (trigger LED heater ON)
  float tempUpper;               // Batas atas suhu (trigger fan cooling / heater OFF)

  // Parameter Kelembapan (% RH)
  float humiditySetpoint;        // Target kelembapan mikroklimat
  float humidityLower;           // Batas bawah kelembapan (trigger Mist Maker ON)
  float humidityUpper;           // Batas atas kelembapan (trigger Mist Maker OFF)

  // Parameter Ventilasi Fan Grup Tunggal (Shared PWM GPIO18, 0 - 100%)
  uint8_t fanVentilationSpeed;   // Kecepatan normal sirkulasi AUTO (0 - 100%)
  uint8_t fanCoolingSpeed;       // Kecepatan pendinginan/overtemp (0 - 100%)

  // Parameter Proteksi Mist Maker (Detik)
  uint16_t mistMaxOnDurationSec; // Durasi maksimal ON terus-menerus (5 - 600 detik)
  uint16_t mistCooldownSec;      // Durasi istirahat/cooldown setelah OFF (0 - 3600 detik)

  uint32_t checksum;             // CRC32 IEEE 802.3 atas seluruh field sebelum checksum
};
#pragma pack(pop)

// =====================================================
// STRUKTUR PERINTAH MANUAL TERVALIDASI (MQTT /control)
// =====================================================
enum ManualActuatorTarget : uint8_t {
  ACTUATOR_NONE       = 0,
  ACTUATOR_LED_HEATER = 1,
  ACTUATOR_MIST_MAKER = 2,
  ACTUATOR_FAN        = 3
};

// Kontrak lintas layer command_id: panjang valid 1..39 karakter (+1 byte null terminator '\0' = buffer 40 byte)
#define MAX_COMMAND_ID_LEN 39U

struct ValidatedManualCommand {
  char commandId[MAX_COMMAND_ID_LEN + 1];
  ManualActuatorTarget target;
  bool boolValue;    // Untuk led_heater dan mist_maker
  uint8_t fanSpeed;  // Untuk fan (0 - 100)
};

struct ValidatedModeCommand {
  char commandId[MAX_COMMAND_ID_LEN + 1];
  ManualActuatorTarget target; // ACTUATOR_NONE jika global mode; spesifik jika per aktuator
  uint8_t mode;                // MODE_AUTO atau MODE_MANUAL
  uint32_t version;
  bool isGlobal;
};

inline const char* getActuatorTargetName(ManualActuatorTarget target) {
  switch (target) {
    case ACTUATOR_LED_HEATER: return "led_heater";
    case ACTUATOR_MIST_MAKER: return "mist_maker";
    case ACTUATOR_FAN:        return "fan";
    default:                  return "all";
  }
}

inline void syncDerivedOperatingMode(ChamberConfig& cfg) {
  cfg.operatingMode =
      (cfg.mistMakerMode == MODE_AUTO &&
       cfg.ledHeaterMode == MODE_AUTO &&
       cfg.fanMode == MODE_AUTO)
          ? MODE_AUTO
          : MODE_MANUAL;
}

inline void setAllActuatorModes(ChamberConfig& cfg, uint8_t mode) {
  cfg.mistMakerMode = mode;
  cfg.ledHeaterMode = mode;
  cfg.fanMode       = mode;
  cfg.operatingMode = mode;
}

// =====================================================
// DEDUPLIKASI COMMAND_ID (RING BUFFER)
// =====================================================
#define COMMAND_HISTORY_SIZE 16

struct CommandDeduplicator {
  char ids[COMMAND_HISTORY_SIZE][MAX_COMMAND_ID_LEN + 1];
  uint8_t writeIndex;
  uint8_t count;

  void reset() {
    memset(ids, 0, sizeof(ids));
    writeIndex = 0;
    count = 0;
  }

  bool isDuplicate(const char* commandId) const {
    if (commandId == NULL || commandId[0] == '\0') return false;
    const size_t len = strlen(commandId);
    if (len > MAX_COMMAND_ID_LEN) return false;
    for (uint8_t i = 0; i < count; i++) {
      if (strcmp(ids[i], commandId) == 0) {
        return true;
      }
    }
    return false;
  }

  void record(const char* commandId) {
    if (commandId == NULL || commandId[0] == '\0') return;
    const size_t len = strlen(commandId);
    if (len > MAX_COMMAND_ID_LEN) return;
    memcpy(ids[writeIndex], commandId, len);
    ids[writeIndex][len] = '\0';
    writeIndex = (writeIndex + 1) % COMMAND_HISTORY_SIZE;
    if (count < COMMAND_HISTORY_SIZE) {
      count++;
    }
  }
};

// =====================================================
// UTILITAS CRC32 (IEEE 802.3 STANDARD)
// =====================================================
inline uint32_t calculateConfigCRC32(const ChamberConfig* cfg) {
  if (cfg == NULL) return 0;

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
// HELPER STRING CASE-INSENSITIVE
// =====================================================
inline bool strEqualsIgnoreCase(const char* a, const char* b) {
  if (!a || !b) return false;
  while (*a && *b) {
    char ca = (*a >= 'A' && *a <= 'Z') ? (*a + ('a' - 'A')) : *a;
    char cb = (*b >= 'A' && *b <= 'Z') ? (*b + ('a' - 'A')) : *b;
    if (ca != cb) return false;
    a++;
    b++;
  }
  return (*a == '\0' && *b == '\0');
}

// =====================================================
// KONFIGURASI DEFAULT EKSPLISIT (SAFE FALLBACK)
// =====================================================
inline ChamberConfig getDefaultChamberConfig() {
  ChamberConfig cfg;
  memset(&cfg, 0, sizeof(ChamberConfig));

  cfg.magic = CONFIG_MAGIC;
  cfg.schemaVersion = CURRENT_CONFIG_SCHEMA_VERSION;
  cfg.status = CONFIG_STATUS_DEFAULT_UNCONFIRMED;
  cfg.operatingMode = MODE_AUTO; // Default otonom aman dengan safety guard lokal
  cfg.mistMakerMode = MODE_AUTO;
  cfg.ledHeaterMode = MODE_AUTO;
  cfg.fanMode       = MODE_AUTO;
  cfg.configVersion = 0;
  cfg.modeVersion = 0;

  strncpy(cfg.slaveKey, "slave1", sizeof(cfg.slaveKey) - 1);
  cfg.slaveKey[sizeof(cfg.slaveKey) - 1] = '\0';

  // Default konservatif germinasi
  cfg.tempSetpoint = 28.0f;
  cfg.tempLower = 26.0f;
  cfg.tempUpper = 30.0f;

  cfg.humiditySetpoint = 85.0f;
  cfg.humidityLower = 80.0f;
  cfg.humidityUpper = 90.0f;

  // Fan grup tunggal (GPIO 18)
  cfg.fanVentilationSpeed = 30;
  cfg.fanCoolingSpeed = 100;

  // Proteksi Mist Maker (GPIO 26)
  cfg.mistMaxOnDurationSec = 60;
  cfg.mistCooldownSec = 120;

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

  // 1. Header Magic & Schema Version
  if (cfg.magic != CONFIG_MAGIC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Magic header invalid (expected 0x%08X, got 0x%08X)", CONFIG_MAGIC, cfg.magic);
    return false;
  }
  if (cfg.schemaVersion != CURRENT_CONFIG_SCHEMA_VERSION) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi skema tidak didukung (expected v%d, got v%d)", CURRENT_CONFIG_SCHEMA_VERSION, cfg.schemaVersion);
    return false;
  }

  // 2. Status & Operating Mode
  if (cfg.status != CONFIG_STATUS_DEFAULT_UNCONFIRMED && cfg.status != CONFIG_STATUS_CONFIRMED) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "ConfigStatus invalid: %d", cfg.status);
    return false;
  }
  if (cfg.operatingMode != MODE_MANUAL && cfg.operatingMode != MODE_AUTO) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "OperatingMode invalid: %d", cfg.operatingMode);
    return false;
  }
  if (cfg.mistMakerMode != MODE_MANUAL && cfg.mistMakerMode != MODE_AUTO) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "mistMakerMode invalid: %d", cfg.mistMakerMode);
    return false;
  }
  if (cfg.ledHeaterMode != MODE_MANUAL && cfg.ledHeaterMode != MODE_AUTO) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "ledHeaterMode invalid: %d", cfg.ledHeaterMode);
    return false;
  }
  if (cfg.fanMode != MODE_MANUAL && cfg.fanMode != MODE_AUTO) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "fanMode invalid: %d", cfg.fanMode);
    return false;
  }

  // 3. slaveKey
  if (strlen(cfg.slaveKey) == 0 || strncmp(cfg.slaveKey, "slave", 5) != 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey invalid (wajib diawali 'slave'): '%s'", cfg.slaveKey);
    return false;
  }

  // 4. Suhu: finite, rentang [0.0, 50.0], dan lower <= target <= upper
  if (std::isnan(cfg.tempSetpoint) || std::isinf(cfg.tempSetpoint) ||
      std::isnan(cfg.tempLower) || std::isinf(cfg.tempLower) ||
      std::isnan(cfg.tempUpper) || std::isinf(cfg.tempUpper)) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter suhu memuat NaN/Infinity");
    return false;
  }
  if (cfg.tempSetpoint < MIN_TEMP_C || cfg.tempSetpoint > MAX_TEMP_C ||
      cfg.tempLower < MIN_TEMP_C || cfg.tempLower > MAX_TEMP_C ||
      cfg.tempUpper < MIN_TEMP_C || cfg.tempUpper > MAX_TEMP_C) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter suhu di luar rentang [%.1f - %.1f]", MIN_TEMP_C, MAX_TEMP_C);
    return false;
  }
  if (cfg.tempLower > cfg.tempSetpoint || cfg.tempSetpoint > cfg.tempUpper) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Rentang suhu tidak konsisten (lower=%.1f, target=%.1f, upper=%.1f)", cfg.tempLower, cfg.tempSetpoint, cfg.tempUpper);
    return false;
  }

  // 5. Kelembapan: finite, rentang [0.0, 100.0], dan lower <= target <= upper
  if (std::isnan(cfg.humiditySetpoint) || std::isinf(cfg.humiditySetpoint) ||
      std::isnan(cfg.humidityLower) || std::isinf(cfg.humidityLower) ||
      std::isnan(cfg.humidityUpper) || std::isinf(cfg.humidityUpper)) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter kelembapan memuat NaN/Infinity");
    return false;
  }
  if (cfg.humiditySetpoint < MIN_HUMIDITY_PCT || cfg.humiditySetpoint > MAX_HUMIDITY_PCT ||
      cfg.humidityLower < MIN_HUMIDITY_PCT || cfg.humidityLower > MAX_HUMIDITY_PCT ||
      cfg.humidityUpper < MIN_HUMIDITY_PCT || cfg.humidityUpper > MAX_HUMIDITY_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter kelembapan di luar rentang [%.1f - %.1f]", MIN_HUMIDITY_PCT, MAX_HUMIDITY_PCT);
    return false;
  }
  if (cfg.humidityLower > cfg.humiditySetpoint || cfg.humiditySetpoint > cfg.humidityUpper) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Rentang kelembapan tidak konsisten (lower=%.1f, target=%.1f, upper=%.1f)", cfg.humidityLower, cfg.humiditySetpoint, cfg.humidityUpper);
    return false;
  }

  // 6. Ventilasi Fan (0 - 100%)
  if (cfg.fanVentilationSpeed > MAX_FAN_SPEED_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "fanVentilationSpeed di luar rentang [0 - 100]: %u", cfg.fanVentilationSpeed);
    return false;
  }
  if (cfg.fanCoolingSpeed > MAX_FAN_SPEED_PCT) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "fanCoolingSpeed di luar rentang [0 - 100]: %u", cfg.fanCoolingSpeed);
    return false;
  }
  if (cfg.fanCoolingSpeed < cfg.fanVentilationSpeed) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "fanCoolingSpeed (%u) tidak boleh lebih rendah dari fanVentilationSpeed (%u)", cfg.fanCoolingSpeed, cfg.fanVentilationSpeed);
    return false;
  }

  // 7. Proteksi Mist Maker
  if (cfg.mistMaxOnDurationSec < MIN_MIST_MAX_ON_SEC || cfg.mistMaxOnDurationSec > MAX_MIST_MAX_ON_SEC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "mistMaxOnDurationSec di luar rentang [%u - %u]: %u", MIN_MIST_MAX_ON_SEC, MAX_MIST_MAX_ON_SEC, cfg.mistMaxOnDurationSec);
    return false;
  }
  if (cfg.mistCooldownSec > MAX_MIST_COOLDOWN_SEC) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "mistCooldownSec di luar rentang [0 - %u]: %u", MAX_MIST_COOLDOWN_SEC, cfg.mistCooldownSec);
    return false;
  }

  return true;
}

// =====================================================
// PENGECEKAN IDENTITAS KONFIGURASI (DIRTY CHECKING)
// =====================================================
inline bool isConfigEqual(const ChamberConfig& a, const ChamberConfig& b) {
  if (a.schemaVersion != b.schemaVersion) return false;
  if (a.status != b.status) return false;
  if (a.operatingMode != b.operatingMode) return false;
  if (a.mistMakerMode != b.mistMakerMode) return false;
  if (a.ledHeaterMode != b.ledHeaterMode) return false;
  if (a.fanMode != b.fanMode) return false;
  if (a.configVersion != b.configVersion) return false;
  if (a.modeVersion != b.modeVersion) return false;
  if (strncmp(a.slaveKey, b.slaveKey, sizeof(a.slaveKey)) != 0) return false;

  if (a.tempSetpoint != b.tempSetpoint) return false;
  if (a.tempLower != b.tempLower) return false;
  if (a.tempUpper != b.tempUpper) return false;

  if (a.humiditySetpoint != b.humiditySetpoint) return false;
  if (a.humidityLower != b.humidityLower) return false;
  if (a.humidityUpper != b.humidityUpper) return false;

  if (a.fanVentilationSpeed != b.fanVentilationSpeed) return false;
  if (a.fanCoolingSpeed != b.fanCoolingSpeed) return false;

  if (a.mistMaxOnDurationSec != b.mistMaxOnDurationSec) return false;
  if (a.mistCooldownSec != b.mistCooldownSec) return false;

  return true;
}

// =====================================================
// DESERIALISASI & VALIDASI PAYLOAD SETPOINT MQTT
// Mendukung kontrak v2 & kompatibilitas alias v1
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

  if (!doc.is<JsonObject>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Root payload harus berupa JSON object");
    return false;
  }

  // 1. Verifikasi version & slaveKey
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

  // 2. Proteksi Versi Monotonik
  if (currentActive.status == CONFIG_STATUS_CONFIRMED && incomingVersion < currentActive.configVersion) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi kedaluwarsa (incoming v%u < active v%u)", incomingVersion, currentActive.configVersion);
    return false;
  }

  // 3. Suhu (wajib)
  float tTarget, tLower, tUpper;
  if (!doc["temperature"].isNull()) {
    if (doc["temperature"]["target"].isNull() || doc["temperature"]["lower"].isNull() || doc["temperature"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field temperature (target/lower/upper) tidak lengkap");
      return false;
    }
    tTarget = (float)doc["temperature"]["target"];
    tLower  = (float)doc["temperature"]["lower"];
    tUpper  = (float)doc["temperature"]["upper"];
  } else if (!doc["temp"].isNull()) {
    if (doc["temp"]["target"].isNull() || doc["temp"]["lower"].isNull() || doc["temp"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field temp (target/lower/upper) tidak lengkap");
      return false;
    }
    tTarget = (float)doc["temp"]["target"];
    tLower  = (float)doc["temp"]["lower"];
    tUpper  = (float)doc["temp"]["upper"];
  } else if (!doc["tempSetpoint"].isNull() && !doc["tempLower"].isNull() && !doc["tempUpper"].isNull()) {
    tTarget = (float)doc["tempSetpoint"];
    tLower  = (float)doc["tempLower"];
    tUpper  = (float)doc["tempUpper"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter suhu tidak lengkap atau tidak ditemukan");
    return false;
  }

  // 4. Kelembapan (wajib)
  float hTarget, hLower, hUpper;
  if (!doc["humidity"].isNull()) {
    if (doc["humidity"]["target"].isNull() || doc["humidity"]["lower"].isNull() || doc["humidity"]["upper"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field humidity (target/lower/upper) tidak lengkap");
      return false;
    }
    hTarget = (float)doc["humidity"]["target"];
    hLower  = (float)doc["humidity"]["lower"];
    hUpper  = (float)doc["humidity"]["upper"];
  } else if (!doc["humiditySetpoint"].isNull() && !doc["humidityLower"].isNull() && !doc["humidityUpper"].isNull()) {
    hTarget = (float)doc["humiditySetpoint"];
    hLower  = (float)doc["humidityLower"];
    hUpper  = (float)doc["humidityUpper"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter kelembapan tidak lengkap atau tidak ditemukan");
    return false;
  }

  // 5. Ventilasi Fan Grup Tunggal (v2 atau alias v1)
  int fanVent = -1;
  int fanCool = -1;
  if (!doc["ventilation"].isNull()) {
    if (!doc["ventilation"]["fan_ventilation_speed"].isNull() && !doc["ventilation"]["fan_cooling_speed"].isNull()) {
      fanVent = (int)doc["ventilation"]["fan_ventilation_speed"];
      fanCool = (int)doc["ventilation"]["fan_cooling_speed"];
    } else if (!doc["ventilation"]["intakeFanSpeed"].isNull() && !doc["ventilation"]["exhaustFanSpeed"].isNull()) {
      // Kompatibilitas transisi v1: gunakan kecepatan terendah sebagai ventilation dan maksimal 100 sebagai cooling
      int inSpd = (int)doc["ventilation"]["intakeFanSpeed"];
      int exSpd = (int)doc["ventilation"]["exhaustFanSpeed"];
      fanVent = (inSpd > exSpd) ? inSpd : exSpd;
      fanCool = (fanVent > 100) ? fanVent : 100;
    } else {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field ventilation tidak lengkap");
      return false;
    }
  } else if (!doc["fan_ventilation_speed"].isNull() && !doc["fan_cooling_speed"].isNull()) {
    fanVent = (int)doc["fan_ventilation_speed"];
    fanCool = (int)doc["fan_cooling_speed"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter ventilasi tidak lengkap atau tidak ditemukan");
    return false;
  }

  if (fanVent < 0 || fanVent > 100 || fanCool < 0 || fanCool > 100) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Kecepatan fan di luar rentang [0 - 100]");
    return false;
  }

  // 6. Proteksi Mist Maker (v2 atau alias v1 timing)
  int maxOnSec = -1;
  int cooldownSec = -1;
  if (!doc["mist_maker"].isNull()) {
    if (doc["mist_maker"]["max_on_duration_seconds"].isNull() || doc["mist_maker"]["cooldown_seconds"].isNull()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Sub-field mist_maker (max_on_duration_seconds/cooldown_seconds) tidak lengkap");
      return false;
    }
    maxOnSec    = (int)doc["mist_maker"]["max_on_duration_seconds"];
    cooldownSec = (int)doc["mist_maker"]["cooldown_seconds"];
  } else if (!doc["timing"].isNull() && !doc["timing"]["mistOff"].isNull()) {
    // Kompatibilitas transisi v1
    maxOnSec    = currentActive.mistMaxOnDurationSec > 0 ? currentActive.mistMaxOnDurationSec : 60;
    cooldownSec = (int)doc["timing"]["mistOff"];
  } else if (!doc["max_on_duration_seconds"].isNull() && !doc["cooldown_seconds"].isNull()) {
    maxOnSec    = (int)doc["max_on_duration_seconds"];
    cooldownSec = (int)doc["cooldown_seconds"];
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter mist_maker (max_on_duration_seconds/cooldown_seconds) tidak lengkap");
    return false;
  }

  if (maxOnSec < 0 || cooldownSec < 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Parameter durasi mist_maker tidak boleh negatif");
    return false;
  }

  // 7. Bangun kandidat konfigurasi lengkap
  ChamberConfig candidate = currentActive;
  candidate.magic = CONFIG_MAGIC;
  candidate.schemaVersion = CURRENT_CONFIG_SCHEMA_VERSION;
  candidate.status = CONFIG_STATUS_CONFIRMED;
  candidate.configVersion = incomingVersion;
  strncpy(candidate.slaveKey, currentActive.slaveKey, sizeof(candidate.slaveKey) - 1);
  candidate.slaveKey[sizeof(candidate.slaveKey) - 1] = '\0';

  candidate.tempSetpoint = tTarget;
  candidate.tempLower = tLower;
  candidate.tempUpper = tUpper;

  candidate.humiditySetpoint = hTarget;
  candidate.humidityLower = hLower;
  candidate.humidityUpper = hUpper;

  candidate.fanVentilationSpeed = (uint8_t)fanVent;
  candidate.fanCoolingSpeed = (uint8_t)fanCool;

  candidate.mistMaxOnDurationSec = (uint16_t)maxOnSec;
  candidate.mistCooldownSec = (uint16_t)cooldownSec;

  // 8. Validasi fisik & relasional
  if (!validateChamberConfig(candidate, errorReason, maxErrorLen)) {
    return false;
  }

  // 9. Proteksi konflik versi sama
  if (currentActive.status == CONFIG_STATUS_CONFIRMED && incomingVersion == currentActive.configVersion) {
    if (!isConfigEqual(candidate, currentActive)) {
      if (errorReason) {
        snprintf(errorReason, maxErrorLen, "Konflik versi: v%u sudah aktif dengan parameter berbeda", incomingVersion);
      }
      return false;
    }
  }

  candidate.checksum = calculateConfigCRC32(&candidate);
  outConfig = candidate;
  return true;
}

// =====================================================
// PARSER & VALIDASI PAYLOAD MQTT OPERATING MODE
// Topik: GerminationChamber/{slaveKey}/mode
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

  if (strlen(jsonStr) > maxPayloadBytes) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Ukuran payload melebihi batas %u bytes", (unsigned int)maxPayloadBytes);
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
  if (doc["slaveKey"].isNull() || !doc["slaveKey"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'slaveKey' wajib diisi");
    return false;
  }
  const char* incomingSlave = doc["slaveKey"];
  if (strcmp(incomingSlave, currentActive.slaveKey) != 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey mismatch: aktif '%s' vs payload '%s'", currentActive.slaveKey, incomingSlave);
    return false;
  }

  // 2. Validasi mode ("AUTO" atau "MANUAL", case-insensitive)
  if (doc["mode"].isNull() || !doc["mode"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'mode' wajib diisi ('AUTO' atau 'MANUAL')");
    return false;
  }
  const char* modeStr = doc["mode"];
  uint8_t candidateMode = MODE_MANUAL;
  if (strEqualsIgnoreCase(modeStr, "auto")) {
    candidateMode = MODE_AUTO;
  } else if (strEqualsIgnoreCase(modeStr, "manual")) {
    candidateMode = MODE_MANUAL;
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Mode '%s' tidak dikenal. Hanya 'AUTO' atau 'MANUAL'", modeStr);
    return false;
  }

  // 3. Validasi version (> 0)
  if (doc["version"].isNull() || !doc["version"].is<unsigned long>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'version' wajib integer positif");
    return false;
  }
  uint32_t incomingVersion = (uint32_t)doc["version"];
  if (incomingVersion == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi mode harus positif (> 0)");
    return false;
  }

  // 4. Monotonic versioning
  if (currentActive.modeVersion > 0 && incomingVersion < currentActive.modeVersion) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Versi lama ditolak (incoming v%u < active v%u)", incomingVersion, currentActive.modeVersion);
    outVersion = incomingVersion;
    return false;
  }

  // 5. Idempoten vs Konflik versi sama
  if (currentActive.modeVersion > 0 && incomingVersion == currentActive.modeVersion) {
    if (candidateMode == currentActive.operatingMode) {
      outIsIdempotentSame = true;
      outMode = candidateMode;
      outVersion = incomingVersion;
      return true;
    } else {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Konflik versi: v%u sudah aktif dengan mode berbeda", incomingVersion);
      outVersion = incomingVersion;
      return false;
    }
  }

  outMode = candidateMode;
  outVersion = incomingVersion;
  outIsIdempotentSame = false;
  return true;
}

inline bool parseAndValidateActuatorModePayload(
    const char* jsonStr,
    const ChamberConfig& currentActive,
    ValidatedModeCommand& outCmd,
    bool& outIsIdempotentSame,
    char* errorReason,
    size_t maxErrorLen,
    size_t maxPayloadBytes = 1024) {

  memset(&outCmd, 0, sizeof(outCmd));
  outIsIdempotentSame = false;
  if (errorReason != NULL && maxErrorLen > 0) errorReason[0] = '\0';

  if (jsonStr == NULL || strlen(jsonStr) == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload mode kosong");
    return false;
  }
  if (strlen(jsonStr) > maxPayloadBytes) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Ukuran payload melebihi batas %u bytes", (unsigned int)maxPayloadBytes);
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

  if (!doc["slaveKey"].isNull()) {
    if (!doc["slaveKey"].is<const char*>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'slaveKey' harus string");
      return false;
    }
    const char* incomingSlave = doc["slaveKey"];
    if (strcmp(incomingSlave, currentActive.slaveKey) != 0) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "slaveKey mismatch: aktif '%s' vs payload '%s'", currentActive.slaveKey, incomingSlave);
      return false;
    }
  }

  if (!doc["command_id"].isNull()) {
    if (!doc["command_id"].is<const char*>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'command_id' harus string");
      return false;
    }
    const char* cid = doc["command_id"];
    const size_t cidLen = strlen(cid);
    if (cidLen == 0 || cidLen > MAX_COMMAND_ID_LEN) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Panjang 'command_id' tidak valid (wajib 1-39 karakter)");
      return false;
    }
    memcpy(outCmd.commandId, cid, cidLen);
    outCmd.commandId[cidLen] = '\0';
  }

  if (doc["mode"].isNull() || !doc["mode"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'mode' wajib diisi ('AUTO' atau 'MANUAL')");
    return false;
  }
  const char* modeStr = doc["mode"];
  if (strEqualsIgnoreCase(modeStr, "auto")) {
    outCmd.mode = MODE_AUTO;
  } else if (strEqualsIgnoreCase(modeStr, "manual")) {
    outCmd.mode = MODE_MANUAL;
  } else {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Mode '%s' tidak dikenal. Hanya 'AUTO' atau 'MANUAL'", modeStr);
    return false;
  }

  outCmd.isGlobal = true;
  outCmd.target = ACTUATOR_NONE;
  if (!doc["actuator"].isNull()) {
    if (!doc["actuator"].is<const char*>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'actuator' harus string");
      return false;
    }
    const char* actStr = doc["actuator"];
    if (strEqualsIgnoreCase(actStr, "mist_maker")) {
      outCmd.target = ACTUATOR_MIST_MAKER;
      outCmd.isGlobal = false;
    } else if (strEqualsIgnoreCase(actStr, "led_heater")) {
      outCmd.target = ACTUATOR_LED_HEATER;
      outCmd.isGlobal = false;
    } else if (strEqualsIgnoreCase(actStr, "fan") || strEqualsIgnoreCase(actStr, "fan_group")) {
      outCmd.target = ACTUATOR_FAN;
      outCmd.isGlobal = false;
    } else if (strEqualsIgnoreCase(actStr, "all") || strEqualsIgnoreCase(actStr, "operating_mode")) {
      outCmd.target = ACTUATOR_NONE;
      outCmd.isGlobal = true;
    } else {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Aktuator mode '%s' tidak didukung (hanya mist_maker, led_heater, fan)", actStr);
      return false;
    }
  }

  if (!doc["version"].isNull()) {
    if (!doc["version"].is<unsigned long>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'version' wajib integer positif");
      return false;
    }
    uint32_t incomingVersion = (uint32_t)doc["version"];
    if (incomingVersion == 0) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Versi mode harus positif (> 0)");
      return false;
    }
    outCmd.version = incomingVersion;

    if (currentActive.modeVersion > 0 && incomingVersion < currentActive.modeVersion) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Versi lama ditolak (incoming v%u < active v%u)", incomingVersion, currentActive.modeVersion);
      return false;
    }

    uint8_t currentTargetMode = currentActive.operatingMode;
    if (!outCmd.isGlobal) {
      if (outCmd.target == ACTUATOR_MIST_MAKER) currentTargetMode = currentActive.mistMakerMode;
      else if (outCmd.target == ACTUATOR_LED_HEATER) currentTargetMode = currentActive.ledHeaterMode;
      else if (outCmd.target == ACTUATOR_FAN) currentTargetMode = currentActive.fanMode;
    }

    if (currentActive.modeVersion > 0 && incomingVersion == currentActive.modeVersion) {
      if (outCmd.mode == currentTargetMode) {
        outIsIdempotentSame = true;
        return true;
      } else {
        if (errorReason) snprintf(errorReason, maxErrorLen, "Konflik versi: v%u sudah aktif dengan mode berbeda", incomingVersion);
        return false;
      }
    }
  } else if (outCmd.commandId[0] == '\0') {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload mode wajib menyertakan 'version' atau 'command_id'");
    return false;
  }

  return true;
}

// =====================================================
// PARSER & VALIDASI PERINTAH MANUAL MQTT (/control)
// Kontrak v2:
//   { "command_id": "cmd-001", "actuator": "led_heater"|"mist_maker"|"fan", "value": true|50 }
// =====================================================
inline bool parseAndValidateCommandPayload(
    const char* jsonStr,
    ValidatedManualCommand& outCmd,
    char* errorReason,
    size_t maxErrorLen) {

  memset(&outCmd, 0, sizeof(outCmd));
  if (errorReason && maxErrorLen > 0) errorReason[0] = '\0';

  if (jsonStr == NULL || strlen(jsonStr) == 0) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload kontrol kosong");
    return false;
  }

  if (strlen(jsonStr) > 512) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload kontrol melebihi batas 512 bytes");
    return false;
  }

  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, jsonStr);
  if (err) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "JSON parse error: %s", err.c_str());
    return false;
  }

  if (!doc.is<JsonObject>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Payload kontrol harus berupa JSON object");
    return false;
  }

  // 1. Validasi command_id (wajib untuk tracking ACK & deduplikasi)
  if (doc["command_id"].isNull() || !doc["command_id"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'command_id' wajib diisi berupa string");
    return false;
  }
  const char* cmdId = doc["command_id"];
  const size_t cmdIdLen = strlen(cmdId);
  if (cmdIdLen == 0 || cmdIdLen > MAX_COMMAND_ID_LEN) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Panjang 'command_id' tidak valid (wajib 1-39 karakter)");
    return false;
  }
  memcpy(outCmd.commandId, cmdId, cmdIdLen);
  outCmd.commandId[cmdIdLen] = '\0';

  // 2. Validasi actuator
  if (doc["actuator"].isNull() || !doc["actuator"].is<const char*>()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'actuator' wajib diisi");
    return false;
  }
  const char* actName = doc["actuator"];

  if (doc["value"].isNull()) {
    if (errorReason) snprintf(errorReason, maxErrorLen, "Field 'value' wajib diisi");
    return false;
  }

  if (strcmp(actName, "led_heater") == 0) {
    if (!doc["value"].is<bool>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Value untuk 'led_heater' harus boolean (true/false)");
      return false;
    }
    outCmd.target = ACTUATOR_LED_HEATER;
    outCmd.boolValue = doc["value"].as<bool>();
    return true;
  }

  if (strcmp(actName, "mist_maker") == 0) {
    if (!doc["value"].is<bool>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Value untuk 'mist_maker' harus boolean (true/false)");
      return false;
    }
    outCmd.target = ACTUATOR_MIST_MAKER;
    outCmd.boolValue = doc["value"].as<bool>();
    return true;
  }

  if (strcmp(actName, "fan") == 0) {
    if (doc["value"].is<bool>() || !doc["value"].is<int>()) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Value untuk 'fan' harus integer (0-100)");
      return false;
    }
    int spd = doc["value"].as<int>();
    if (spd < 0 || spd > 100) {
      if (errorReason) snprintf(errorReason, maxErrorLen, "Value untuk 'fan' di luar rentang 0-100 (%d)", spd);
      return false;
    }
    outCmd.target = ACTUATOR_FAN;
    outCmd.fanSpeed = (uint8_t)spd;
    return true;
  }

  if (errorReason) snprintf(errorReason, maxErrorLen, "Aktuator '%s' tidak didukung (hanya led_heater, mist_maker, fan)", actName);
  return false;
}

#endif // CHAMBER_CONFIG_H
