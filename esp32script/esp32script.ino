// ==============================================================================
// GERMINATION CHAMBER — ESP32 FIRMWARE (PROTOTYPE HARDWARE V2)
// ==============================================================================
// Hardware Prototype Aktual:
//   - I2C Bus (GPIO 21 SDA, GPIO 22 SCL) : AHT20 (Temp/RH) & BH1750 (Lux)
//   - Analog ADC1 (GPIO 34)              : Capacitive Soil Moisture V1.2
//   - Relay CH1 (GPIO 26)                : DIY Mist Maker / Humidifier
//   - Relay CH2 (GPIO 27)                : LED Lamp (Supplemental Heater)
//   - Shared PWM MOSFET (GPIO 18)        : Intake + Exhaust Fan (Single Group)
//
// Arsitektur Modular:
//   - esp32script.ino  : Seluruh konfigurasi terpusat, hardware GPIO/PWM, setup(), loop()
//   - mqtt_manager.h   : Wi-Fi non-blocking, MQTT client, pub/sub, ACK, backoff
//   - sensor_manager.h : Driver AHT20, BH1750, Soil Moisture V1.2 & validasi
//   - auto_evaluator.h : Controller AUTO/MANUAL + Safety Override lokal
//   - chamber_config.h : Skema NVS v2, CRC32, validasi setpoint/mode/command
// ==============================================================================

// ==============================================================================
// 1. KONFIGURASI WI-FI & KREDENSIAL (TERISOLASI DI secrets.h — TIDAK MASUK GIT)
// ==============================================================================
#if __has_include("secrets.h")
#include "secrets.h"
#else
#include "secrets.example.h"
#endif

const char* const WIFI_SSID     = SECRET_WIFI_SSID;
const char* const WIFI_PASSWORD = SECRET_WIFI_PASSWORD;

// ==============================================================================
// 2. KONFIGURASI MQTT BROKER & TOPIK
// ==============================================================================
const char* const MQTT_BROKER   = SECRET_MQTT_BROKER;
const int         MQTT_PORT     = SECRET_MQTT_PORT;
const char* const MQTT_USERNAME = SECRET_MQTT_USERNAME;
const char* const MQTT_PASSWORD = SECRET_MQTT_PASSWORD;

const char* const TOPIC_TELEMETRY = "GerminationChamber/slave1/data";
const char* const TOPIC_CONTROL   = "GerminationChamber/slave1/control";
const char* const TOPIC_SETPOINT  = "GerminationChamber/slave1/setpoint";
const char* const TOPIC_MODE      = "GerminationChamber/slave1/mode";
const char* const TOPIC_ACK       = "GerminationChamber/slave1/ack";

// ==============================================================================
// 3. KONFIGURASI SENSOR & PIN HARDWARE
// ==============================================================================
const int PIN_I2C_SDA       = 21;  // Bus I2C SDA (AHT20 & BH1750)
const int PIN_I2C_SCL       = 22;  // Bus I2C SCL (AHT20 & BH1750)
const int PIN_SOIL_MOISTURE = 34;  // GPIO 34 (ADC1 input-only, Wi-Fi safe, 12-bit)

#define DEFAULT_SENSOR_MODE SENSOR_SOURCE_PHYSICAL

const unsigned long SENSOR_READ_INTERVAL_MS = 5000; // Interval pembacaan sensor (5 detik)

// ==============================================================================
// 4. KONFIGURASI AKTUATOR & PWM DRIVER
// ==============================================================================
// Aktifkan output GPIO fisik (set false untuk dry-run tanpa menggerakkan relay/MOSFET)
#define ENABLE_PHYSICAL_ACTUATORS false

// Polaritas Modul Relay 2-Channel 5V Optoisolator:
// true  = Active-LOW  (LOW = ON, HIGH = OFF) — standar modul relay 5V optoisolator
// false = Active-HIGH (HIGH = ON, LOW = OFF)
#define RELAY_ACTIVE_LOW true

// Pemetaan Pin Aktuator Prototype Aktual
const int PIN_MIST_MAKER = 26; // Relay CH1 — DIY Mist Maker
const int PIN_LED_HEATER = 27; // Relay CH2 — LED Supplemental Heater
const int PIN_FAN_PWM    = 18; // Dual MOSFET Trigger Switch — Shared Intake & Exhaust Fan

// Konfigurasi PWM Fan (Dual MOSFET Trigger Switch, Active-HIGH, 5 kHz, 8-bit 0..255)
const uint32_t FAN_PWM_FREQ_HZ         = 5000;
const uint8_t  FAN_PWM_RESOLUTION_BITS = 8;
const uint8_t  FAN_PWM_LEDC_CHANNEL    = 0;

// ==============================================================================
// 5. KONFIGURASI SISTEM & PEWAKTUAN (TIMING)
// ==============================================================================
const unsigned long SERIAL_BAUD_RATE      = 115200;
const unsigned long TELEMETRY_INTERVAL_MS = 5000;   // Interval pengiriman telemetri (5 detik)
const unsigned long WIFI_TIMEOUT_MS       = 15000;  // Timeout percobaan Wi-Fi (15 detik)
const unsigned long WIFI_RETRY_MS         = 10000;  // Cooldown retry Wi-Fi (10 detik)
const unsigned long MQTT_RETRY_BASE_MS    = 5000;   // Base retry MQTT (5 detik)
const unsigned long MQTT_RETRY_MAX_MS     = 60000;  // Max backoff MQTT (60 detik)

// ==============================================================================
// INCLUDES MODUL PENDUKUNG
// ==============================================================================
#include <Wire.h>
#include <Preferences.h>
#include <Adafruit_AHTX0.h>
#include <BH1750.h>
#include "chamber_config.h"
#include "auto_evaluator.h"
#include "sensor_manager.h"
#include "mqtt_manager.h"

// ==============================================================================
// DEKLARASI STATE SISTEM GLOBAL
// ==============================================================================

// Klien Jaringan (Diakses oleh mqtt_manager.h)
WiFiClient espClient;
PubSubClient mqttClient(espClient);

// Status & Timer Wi-Fi
unsigned long g_lastWiFiAttemptMillis = 0;
unsigned long g_wifiConnectStartMillis = 0;
bool g_wifiWasConnected = false;
bool g_wifiIsConnecting = false;

// Status & Timer MQTT
unsigned long g_lastMQTTAttemptMillis = 0;
unsigned long g_mqttRetryInterval = MQTT_RETRY_BASE_MS;
bool g_mqttWasConnected = false;

// Sumber data sensor & konfigurasi hardware
SensorDataSource g_sensorSourceMode = DEFAULT_SENSOR_MODE;

HardwareSensorConfig g_hardwareSensorConfig = {
  true,                // isHardwareConfigVerified
  PIN_I2C_SDA,         // i2cSdaPin (GPIO 21)
  PIN_I2C_SCL,         // i2cSclPin (GPIO 22)
  100000,              // i2cClockHz (100 kHz)
  0x38,                // AHT20 I2C address
  0x23,                // BH1750 I2C address
  PIN_SOIL_MOISTURE,   // soilMoisturePin (GPIO 34 ADC1)
  false,               // soilCalibrationEnabled (false = uncalibrated -> null percent)
  3200,                // soilDryAdc placeholder
  1300                 // soilWetAdc placeholder
};

// Driver sensor fisik
Adafruit_AHTX0 g_aht20;
BH1750 g_bh1750;
bool g_aht20Ready = false;
bool g_bh1750Ready = false;

// State controller, safety, aktuator, dan deduplikasi command
AutoEvaluatorState  g_controllerState    = getDefaultAutoEvaluatorState();
AutoDecisionResult  g_latestDecision;
AutoActuatorTargets g_activeActuators    = getDefaultSafeActuatorTargets(); // Output fisik terapan (OFF/0% saat dry-run)
AutoActuatorTargets g_requestedActuators = getDefaultSafeActuatorTargets(); // Target yang diminta controller
AutoActuatorTargets g_manualTargets      = getDefaultSafeActuatorTargets();
AutoSensorSnapshot  g_latestSensorSnap;
bool                g_hasSensorSample = false;

CommandDeduplicator g_commandDeduplicator;

// NVS & Konfigurasi Chamber Aktif
Preferences preferences;
ChamberConfig activeChamberConfig;

// Timer periodik
unsigned long previousTelemetryMillis = 0;

// ==============================================================================
// HARDWARE ACTUATOR LAYER (RELAY CH1/CH2 + SHARED FAN PWM GPIO18)
// ==============================================================================

inline uint8_t relayLevel(bool isActive) {
  return resolveRelayGpioLevel(isActive, RELAY_ACTIVE_LOW) ? HIGH : LOW;
}

inline void writeRelayPinSafe(int pin, bool logicalOn) {
  // Saat dry-run, selalu paksa level OFF agar tidak pernah mengaktifkan relay fisik
  const bool effectiveOn = ENABLE_PHYSICAL_ACTUATORS ? logicalOn : false;
  digitalWrite(pin, relayLevel(effectiveOn));
}

inline void writeFanPwmDuty(uint8_t speedPercent) {
  if (!ENABLE_PHYSICAL_ACTUATORS) {
    digitalWrite(PIN_FAN_PWM, LOW);
    return;
  }
  uint32_t duty = computeFanPwmDuty(speedPercent);
#if defined(ESP_ARDUINO_VERSION_MAJOR) && ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(PIN_FAN_PWM, duty);
#else
  ledcWrite(FAN_PWM_LEDC_CHANNEL, duty);
#endif
}

void latchSafeActuatorPinsEarly() {
  g_activeActuators    = getDefaultSafeActuatorTargets();
  g_requestedActuators = getDefaultSafeActuatorTargets();
  g_manualTargets      = getDefaultSafeActuatorTargets();

  // SELALU latch semua pin aktuator ke kondisi OFF/0% sedini mungkin (baik dry-run maupun fisik aktif)
  // untuk mencegah floating state atau glitch relay saat boot.
  // Polaritas Active-LOW: HIGH = OFF; MOSFET Fan Active-HIGH: LOW = 0% OFF.
  const uint8_t offLvl = relayLevel(false);
  digitalWrite(PIN_MIST_MAKER, offLvl);
  pinMode(PIN_MIST_MAKER, OUTPUT);
  digitalWrite(PIN_MIST_MAKER, offLvl);

  digitalWrite(PIN_LED_HEATER, offLvl);
  pinMode(PIN_LED_HEATER, OUTPUT);
  digitalWrite(PIN_LED_HEATER, offLvl);

  // Pastikan gate MOSFET Fan berada pada LOW (0%); jangan aktifkan PWM di dry-run
  digitalWrite(PIN_FAN_PWM, LOW);
  pinMode(PIN_FAN_PWM, OUTPUT);
  digitalWrite(PIN_FAN_PWM, LOW);
}

void setupSafeActuatorPins() {
  Serial.println();
  Serial.println("====================================");
  Serial.println(" INISIALISASI AKTUATOR (SAFE START)");
  Serial.println("====================================");

  latchSafeActuatorPinsEarly();

  if (!ENABLE_PHYSICAL_ACTUATORS) {
    Serial.println("Mode: DRY-RUN AMAN (ENABLE_PHYSICAL_ACTUATORS = false)");
    Serial.printf("Polaritas Relay          : %s\n", RELAY_ACTIVE_LOW ? "Active-LOW (HIGH=OFF)" : "Active-HIGH (LOW=OFF)");
    Serial.printf("GPIO %d (Mist Maker CH1) : LATCHED OFF (%s)\n", PIN_MIST_MAKER, RELAY_ACTIVE_LOW ? "HIGH" : "LOW");
    Serial.printf("GPIO %d (LED Heater CH2) : LATCHED OFF (%s)\n", PIN_LED_HEATER, RELAY_ACTIVE_LOW ? "HIGH" : "LOW");
    Serial.printf("GPIO %d (Fan Shared PWM) : LATCHED LOW (PWM DISABLED)\n", PIN_FAN_PWM);
    Serial.println("====================================");
    return;
  }

  Serial.println("Mode: FISIK AKTIF (ENABLE_PHYSICAL_ACTUATORS = true)");
  Serial.printf("Polaritas Relay : %s\n", RELAY_ACTIVE_LOW ? "Active-LOW" : "Active-HIGH");

  // Inisialisasi LEDC PWM untuk Shared Fan MOSFET (GPIO 18) pada duty 0%
#if defined(ESP_ARDUINO_VERSION_MAJOR) && ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcAttach(PIN_FAN_PWM, FAN_PWM_FREQ_HZ, FAN_PWM_RESOLUTION_BITS);
#else
  ledcSetup(FAN_PWM_LEDC_CHANNEL, FAN_PWM_FREQ_HZ, FAN_PWM_RESOLUTION_BITS);
  ledcAttachPin(PIN_FAN_PWM, FAN_PWM_LEDC_CHANNEL);
#endif
  writeFanPwmDuty(0);

  Serial.printf("GPIO %d (Mist Maker CH1) : OFF\n", PIN_MIST_MAKER);
  Serial.printf("GPIO %d (LED Heater CH2) : OFF\n", PIN_LED_HEATER);
  Serial.printf("GPIO %d (Fan Shared PWM) : 0%% (%u Hz, %u-bit)\n",
                PIN_FAN_PWM, (unsigned int)FAN_PWM_FREQ_HZ, (unsigned int)FAN_PWM_RESOLUTION_BITS);
  Serial.println("====================================");
}

void applyPhysicalOutputs(const AutoActuatorTargets& targets) {
  g_requestedActuators = targets;
  g_activeActuators    = resolveAppliedActuators(targets, ENABLE_PHYSICAL_ACTUATORS);

  // Selalu gunakan helper konsisten; saat dry-run, semua GPIO dipaksa tetap pada level aman OFF/LOW
  writeRelayPinSafe(PIN_MIST_MAKER, g_activeActuators.mistMaker);
  writeRelayPinSafe(PIN_LED_HEATER, g_activeActuators.ledHeater);
  writeFanPwmDuty(g_activeActuators.fanSpeed);
}

// ==============================================================================
// MANAJEMEN KONFIGURASI CHAMBER & PERSISTENSI NVS (CRC32)
// ==============================================================================

void printChamberConfig(const ChamberConfig& cfg) {
  Serial.println();
  Serial.println("============================================");
  Serial.println(" KONFIGURASI CHAMBER (NVS/RAM — SCHEMA V2)");
  Serial.println("============================================");
  Serial.printf("Slave Key      : %s | Schema v%u | Cfg v%u | Mode v%u\n",
                cfg.slaveKey, cfg.schemaVersion, cfg.configVersion, cfg.modeVersion);
  Serial.printf("Status         : %s\n",
                cfg.status == CONFIG_STATUS_CONFIRMED ? "CONFIRMED" : "DEFAULT_UNCONFIRMED");
  Serial.printf("Operating Mode : %s\n", cfg.operatingMode == MODE_AUTO ? "AUTO" : "MANUAL");
  Serial.printf("Temperature    : Target %.1f C | Lower %.1f C | Upper %.1f C\n",
                cfg.tempSetpoint, cfg.tempLower, cfg.tempUpper);
  Serial.printf("Humidity       : Target %.1f %% | Lower %.1f %% | Upper %.1f %%\n",
                cfg.humiditySetpoint, cfg.humidityLower, cfg.humidityUpper);
  Serial.printf("Fan (Shared)   : Ventilation %u%% | Cooling %u%%\n",
                cfg.fanVentilationSpeed, cfg.fanCoolingSpeed);
  Serial.printf("Mist Safety    : Max ON %us | Cooldown %us\n",
                cfg.mistMaxOnDurationSec, cfg.mistCooldownSec);
  Serial.printf("CRC32          : 0x%08X\n", cfg.checksum);
  Serial.println("============================================");
}

bool loadChamberConfigFromNVS(ChamberConfig& outConfig) {
  if (!preferences.begin(NVS_NAMESPACE, true)) {
    Serial.println("[NVS] Gagal buka namespace read-only. Memuat default v2.");
    outConfig = getDefaultChamberConfig();
    return false;
  }

  if (!preferences.isKey(NVS_KEY_BLOB)) {
    Serial.println("[NVS] Belum ada konfigurasi tersimpan. Memuat default v2.");
    preferences.end();
    outConfig = getDefaultChamberConfig();
    return false;
  }

  ChamberConfig loaded;
  size_t readBytes = preferences.getBytes(NVS_KEY_BLOB, &loaded, sizeof(ChamberConfig));
  preferences.end();

  if (readBytes != sizeof(ChamberConfig)) {
    Serial.printf("[NVS ERROR] Ukuran blob tidak cocok (%d vs %d bytes).\n", (int)readBytes, (int)sizeof(ChamberConfig));
    outConfig = getDefaultChamberConfig();
    return false;
  }

  uint32_t expectedCRC = calculateConfigCRC32(&loaded);
  if (expectedCRC != loaded.checksum) {
    Serial.printf("[NVS ERROR] CRC32 korup (0x%08X vs 0x%08X).\n", expectedCRC, loaded.checksum);
    outConfig = getDefaultChamberConfig();
    return false;
  }

  char errBuf[128] = {0};
  if (!validateChamberConfig(loaded, errBuf, sizeof(errBuf))) {
    Serial.printf("[NVS ERROR] Validasi gagal: %s\n", errBuf);
    outConfig = getDefaultChamberConfig();
    return false;
  }

  outConfig = loaded;
  Serial.println("[NVS] Konfigurasi v2 berhasil dimuat dan diverifikasi.");
  return true;
}

bool saveChamberConfigToNVS(const ChamberConfig& newConfig) {
  char errBuf[128] = {0};
  if (!validateChamberConfig(newConfig, errBuf, sizeof(errBuf))) {
    Serial.printf("[NVS ERROR] Penulisan dibatalkan: %s\n", errBuf);
    return false;
  }

  if (isConfigEqual(activeChamberConfig, newConfig)) {
    return true;
  }

  ChamberConfig toSave = newConfig;
  toSave.checksum = calculateConfigCRC32(&toSave);

  if (!preferences.begin(NVS_NAMESPACE, false)) {
    Serial.println("[NVS ERROR] Gagal buka namespace untuk penulisan.");
    return false;
  }

  size_t written = preferences.putBytes(NVS_KEY_BLOB, &toSave, sizeof(ChamberConfig));
  preferences.end();

  if (written != sizeof(ChamberConfig)) {
    Serial.printf("[NVS ERROR] Penulisan parsial (%d/%d bytes).\n", (int)written, (int)sizeof(ChamberConfig));
    return false;
  }

  if (preferences.begin(NVS_NAMESPACE, true)) {
    ChamberConfig verifyCfg;
    size_t vLen = preferences.getBytes(NVS_KEY_BLOB, &verifyCfg, sizeof(ChamberConfig));
    preferences.end();
    if (vLen != sizeof(ChamberConfig) || calculateConfigCRC32(&verifyCfg) != toSave.checksum) {
      Serial.println("[NVS ERROR] Verifikasi read-back gagal!");
      return false;
    }
  }

  activeChamberConfig = toSave;
  Serial.println("[NVS] Konfigurasi v2 tersimpan & terverifikasi.");
  return true;
}

bool updateChamberConfig(const ChamberConfig& candidate, String& outError) {
  char errBuf[128] = {0};
  if (!validateChamberConfig(candidate, errBuf, sizeof(errBuf))) {
    outError = String(errBuf);
    return false;
  }
  if (!saveChamberConfigToNVS(candidate)) {
    outError = "Gagal menulis atau memverifikasi ke flash NVS";
    return false;
  }
  outError = "";
  return true;
}

// ==============================================================================
// HANDLER PESAN MQTT MASUK (CONTROL, MODE, SETPOINT)
// ==============================================================================

void handleControlMessage(const String& message) {
  Serial.print("Control Payload: ");
  Serial.println(message);

  ValidatedManualCommand cmd;
  char errBuf[160] = {0};

  if (!parseAndValidateCommandPayload(message.c_str(), cmd, errBuf, sizeof(errBuf))) {
    Serial.printf("[CONTROL REJECTED] %s\n", errBuf);
    sendCommandAck(activeChamberConfig.slaveKey, cmd.commandId, false, errBuf);
    return;
  }

  // Cek duplikasi command_id
  if (g_commandDeduplicator.isDuplicate(cmd.commandId)) {
    Serial.printf("[CONTROL DUPLICATE] command_id '%s' sudah pernah diproses.\n", cmd.commandId);
    sendCommandAck(activeChamberConfig.slaveKey, cmd.commandId, false, "Duplicate command_id");
    return;
  }

  unsigned long now = millis();
  AutoSensorSnapshot snap = g_hasSensorSample ? g_latestSensorSnap : AutoSensorSnapshot{};
  if (!g_hasSensorSample) {
    snap.tempValid = false;
    snap.humidityValid = false;
    snap.timestampMs = now;
  }

  // Validasi mode MANUAL & Safety Override
  if (!evaluateManualCommandPolicy(activeChamberConfig, cmd, snap, g_controllerState, now, errBuf, sizeof(errBuf))) {
    Serial.printf("[CONTROL BLOCKED] cmd=%s -> %s\n", cmd.commandId, errBuf);
    sendCommandAck(activeChamberConfig.slaveKey, cmd.commandId, false, errBuf);
    return;
  }

  // Terapkan perintah manual yang lolos validasi
  g_commandDeduplicator.record(cmd.commandId);

  if (cmd.target == ACTUATOR_LED_HEATER) {
    g_manualTargets.ledHeater = cmd.boolValue;
  } else if (cmd.target == ACTUATOR_MIST_MAKER) {
    g_manualTargets.mistMaker = cmd.boolValue;
  } else if (cmd.target == ACTUATOR_FAN) {
    g_manualTargets.fanSpeed = cmd.fanSpeed;
  }

  // Jalankan evaluasi segera agar safety layer & hardware output tersinkron
  g_latestDecision = evaluateChamberControl(
      activeChamberConfig,
      snap,
      g_requestedActuators,
      g_manualTargets,
      g_controllerState,
      now);

  // DEF-04: Jika batas durasi ON Mist Maker tercapai di MANUAL, reset target manual ke OFF
  if (g_latestDecision.manualMistTargetReset) {
    g_manualTargets.mistMaker = false;
  }

  applyPhysicalOutputs(g_latestDecision.targets);
  if (!ENABLE_PHYSICAL_ACTUATORS) {
    Serial.printf("[CONTROL DRY-RUN] cmd=%s dicatat di target memori; output fisik TETAP OFF.\n", cmd.commandId);
  }
  sendCommandAck(activeChamberConfig.slaveKey, cmd.commandId, true, "");
}

void handleSetpointMessage(const String& message) {
  Serial.print("Setpoint Payload: ");
  Serial.println(message);

  ChamberConfig candidate = activeChamberConfig;
  char errBuf[160] = {0};
  uint32_t incomingVersion = 0;

  if (!parseAndValidateSetpointPayload(message.c_str(), activeChamberConfig, candidate, errBuf, sizeof(errBuf), incomingVersion)) {
    Serial.printf("[SETPOINT REJECTED] %s\n", errBuf);
    sendSetpointAck(activeChamberConfig.slaveKey, incomingVersion, false, false, errBuf);
    return;
  }

  String saveErr;
  if (!updateChamberConfig(candidate, saveErr)) {
    Serial.printf("[SETPOINT NVS FAIL] %s\n", saveErr.c_str());
    sendSetpointAck(activeChamberConfig.slaveKey, incomingVersion, false, false, saveErr.c_str());
    return;
  }

  Serial.printf("[SETPOINT APPLIED] v%u tersimpan di NVS.\n", candidate.configVersion);
  printChamberConfig(activeChamberConfig);

  // Re-evaluasi segera jika sudah ada sampel sensor agar setpoint baru langsung efektif
  if (g_hasSensorSample) {
    g_latestDecision = evaluateChamberControl(
        activeChamberConfig,
        g_latestSensorSnap,
        g_requestedActuators,
        g_manualTargets,
        g_controllerState,
        millis());
    if (g_latestDecision.manualMistTargetReset) {
      g_manualTargets.mistMaker = false;
    }
    applyPhysicalOutputs(g_latestDecision.targets);
  }

  sendSetpointAck(candidate.slaveKey, candidate.configVersion, true, true, "");
}

void handleModeMessage(const String& message) {
  Serial.print("Mode Payload: ");
  Serial.println(message);

  ValidatedModeCommand modeCmd;
  bool isIdempotentSame = false;
  char errBuf[160] = {0};

  if (!parseAndValidateActuatorModePayload(
          message.c_str(), activeChamberConfig, modeCmd, isIdempotentSame, errBuf, sizeof(errBuf))) {
    Serial.printf("[MODE REJECTED] %s\n", errBuf);
    const char* mStr = (modeCmd.mode == MODE_AUTO) ? "AUTO" : "MANUAL";
    const char* actStr = modeCmd.isGlobal ? "all" : getActuatorTargetName(modeCmd.target);
    sendModeAck(activeChamberConfig.slaveKey, modeCmd.version, mStr, false, false, errBuf, actStr, modeCmd.commandId);
    return;
  }

  const char* mStr   = (modeCmd.mode == MODE_AUTO) ? "AUTO" : "MANUAL";
  const char* actStr = modeCmd.isGlobal ? "all" : getActuatorTargetName(modeCmd.target);

  if (modeCmd.commandId[0] != '\0' && g_commandDeduplicator.isDuplicate(modeCmd.commandId)) {
    Serial.printf("[MODE DUPLICATE] command_id '%s' sudah pernah diproses.\n", modeCmd.commandId);
    sendModeAck(activeChamberConfig.slaveKey, modeCmd.version, mStr, true, true, "", actStr, modeCmd.commandId);
    return;
  }

  if (isIdempotentSame) {
    sendModeAck(activeChamberConfig.slaveKey, modeCmd.version, mStr, true, true, "", actStr, modeCmd.commandId);
    return;
  }

  ChamberConfig candidate = activeChamberConfig;
  if (modeCmd.isGlobal) {
    setAllActuatorModes(candidate, modeCmd.mode);
  } else {
    if (modeCmd.target == ACTUATOR_MIST_MAKER) candidate.mistMakerMode = modeCmd.mode;
    else if (modeCmd.target == ACTUATOR_LED_HEATER) candidate.ledHeaterMode = modeCmd.mode;
    else if (modeCmd.target == ACTUATOR_FAN) candidate.fanMode = modeCmd.mode;
    syncDerivedOperatingMode(candidate);
  }
  if (modeCmd.version > 0) {
    candidate.modeVersion = modeCmd.version;
  }

  String saveErr;
  if (!updateChamberConfig(candidate, saveErr)) {
    Serial.printf("[MODE NVS FAIL] %s\n", saveErr.c_str());
    sendModeAck(activeChamberConfig.slaveKey, modeCmd.version, mStr, false, false, saveErr.c_str(), actStr, modeCmd.commandId);
    return;
  }

  if (modeCmd.commandId[0] != '\0') {
    g_commandDeduplicator.record(modeCmd.commandId);
  }

  if (modeCmd.isGlobal) {
    resetStateForModeTransition(modeCmd.mode, g_manualTargets, g_controllerState);
  } else {
    resetActuatorForModeTransition(modeCmd.target, modeCmd.mode, g_manualTargets, g_controllerState);
  }

  if (g_hasSensorSample) {
    g_latestDecision = evaluateChamberControl(
        activeChamberConfig,
        g_latestSensorSnap,
        g_requestedActuators,
        g_manualTargets,
        g_controllerState,
        millis());
    if (g_latestDecision.manualMistTargetReset) {
      g_manualTargets.mistMaker = false;
    }
    applyPhysicalOutputs(g_latestDecision.targets);
  } else {
    applyPhysicalOutputs(getDefaultSafeActuatorTargets());
  }

  Serial.printf("[MODE APPLIED] Act='%s' Mode='%s' v%u tersimpan di NVS.\n", actStr, mStr, candidate.modeVersion);
  printChamberConfig(activeChamberConfig);
  sendModeAck(candidate.slaveKey, candidate.modeVersion, mStr, true, true, "", actStr, modeCmd.commandId);
}

// ==============================================================================
// SERIALISASI & PUBLISH TELEMETRI V2 (MQTT /data)
// ==============================================================================

void buildAndPublishTelemetry(unsigned long currentMillis, const ChamberSensorPackage& pkg) {
  JsonDocument doc;

  doc["schema_version"] = 2;
  doc["slaveKey"]       = activeChamberConfig.slaveKey;
  doc["timestamp"]      = (uint32_t)(currentMillis / 1000);

  // 1. Sensor readings (invalid -> explicit JSON null, tidak pernah 0 palsu)
  JsonObject sensor = doc["sensor"].to<JsonObject>();
  if (pkg.temperature.isValid) sensor["temperature"] = pkg.temperature.value;
  else                         sensor["temperature"] = nullptr;

  if (pkg.humidity.isValid)    sensor["humidity"] = pkg.humidity.value;
  else                         sensor["humidity"] = nullptr;

  if (pkg.light.isValid)       sensor["light_lux"] = pkg.light.lux;
  else                         sensor["light_lux"] = nullptr;

  if (pkg.soilMoisture.isValid) {
    sensor["soil_moisture_raw"] = pkg.soilMoisture.rawAdc;
    if (pkg.soilMoisture.isCalibrated && !std::isnan(pkg.soilMoisture.percent)) {
      sensor["soil_moisture_percent"] = pkg.soilMoisture.percent;
    } else {
      sensor["soil_moisture_percent"] = nullptr;
    }
  } else {
    sensor["soil_moisture_raw"]     = nullptr;
    sensor["soil_moisture_percent"] = nullptr;
  }

  // 2. Sensor validity flags
  JsonObject sensorValid = doc["sensor_valid"].to<JsonObject>();
  sensorValid["aht20"]         = pkg.aht20Valid;
  sensorValid["bh1750"]        = pkg.bh1750Valid;
  sensorValid["soil_moisture"] = pkg.soilValid;

  // 3. Actual physical actuator outputs (OFF/0% saat ENABLE_PHYSICAL_ACTUATORS == false)
  JsonObject actuator = doc["actuator"].to<JsonObject>();
  actuator["led_heater"] = g_activeActuators.ledHeater;
  actuator["mist_maker"] = g_activeActuators.mistMaker;
  actuator["fan_speed"]  = g_activeActuators.fanSpeed;

  // 3b. Requested controller targets (terpisah dari output fisik aktual)
  JsonObject actuatorReq = doc["actuator_requested"].to<JsonObject>();
  actuatorReq["led_heater"] = g_requestedActuators.ledHeater;
  actuatorReq["mist_maker"] = g_requestedActuators.mistMaker;
  actuatorReq["fan_speed"]  = g_requestedActuators.fanSpeed;

  // 4. Controller & safety state (termasuk mode independen per aktuator)
  JsonObject controller = doc["controller"].to<JsonObject>();
  const bool allAuto   = (activeChamberConfig.mistMakerMode == MODE_AUTO &&
                          activeChamberConfig.ledHeaterMode == MODE_AUTO &&
                          activeChamberConfig.fanMode == MODE_AUTO);
  const bool allManual = (activeChamberConfig.mistMakerMode == MODE_MANUAL &&
                          activeChamberConfig.ledHeaterMode == MODE_MANUAL &&
                          activeChamberConfig.fanMode == MODE_MANUAL);
  controller["mode"]                        = allAuto ? "AUTO" : (allManual ? "MANUAL" : "MIXED");
  controller["state"]                       = getControllerStateName(g_latestDecision.controllerState);
  controller["safety_override"]             = g_latestDecision.safetyOverride;
  controller["physical_outputs_enabled"]    = (bool)ENABLE_PHYSICAL_ACTUATORS;
  controller["mist_cooldown_remaining_sec"] = getMistCooldownRemainingSec(
      activeChamberConfig, g_controllerState, currentMillis);
  controller["mist_on_elapsed_sec"]         = getMistOnElapsedSec(
      g_controllerState, currentMillis);

  JsonObject actModes = controller["actuator_modes"].to<JsonObject>();
  actModes["mist_maker"] = (activeChamberConfig.mistMakerMode == MODE_AUTO) ? "AUTO" : "MANUAL";
  actModes["led_heater"] = (activeChamberConfig.ledHeaterMode == MODE_AUTO) ? "AUTO" : "MANUAL";
  actModes["fan"]        = (activeChamberConfig.fanMode == MODE_AUTO) ? "AUTO" : "MANUAL";

  // 5. Effective firmware configuration (DEF-10: transparansi versi & setpoint aktif di ESP32)
  JsonObject cfg = doc["config"].to<JsonObject>();
  cfg["version"]               = activeChamberConfig.configVersion;
  cfg["status"]                = (activeChamberConfig.status == CONFIG_STATUS_CONFIRMED)
                                     ? "CONFIRMED"
                                     : "DEFAULT_UNCONFIRMED";
  cfg["temp_setpoint"]         = activeChamberConfig.tempSetpoint;
  cfg["temp_lower"]            = activeChamberConfig.tempLower;
  cfg["temp_upper"]            = activeChamberConfig.tempUpper;
  cfg["humidity_setpoint"]     = activeChamberConfig.humiditySetpoint;
  cfg["humidity_lower"]        = activeChamberConfig.humidityLower;
  cfg["humidity_upper"]        = activeChamberConfig.humidityUpper;
  cfg["fan_ventilation_speed"] = activeChamberConfig.fanVentilationSpeed;
  cfg["fan_cooling_speed"]     = activeChamberConfig.fanCoolingSpeed;
  cfg["mist_max_on_sec"]       = activeChamberConfig.mistMaxOnDurationSec;
  cfg["mist_cooldown_sec"]     = activeChamberConfig.mistCooldownSec;

  char jsonBuffer[1536];
  size_t jsonLength = serializeJson(doc, jsonBuffer, sizeof(jsonBuffer));

  bool connected = isMQTTConnected();
  bool published = connected ? publishTelemetry(jsonBuffer, jsonLength) : false;

  Serial.println();
  Serial.println("============================================");
  Serial.printf(" TELEMETRY V2 | Topic: %s\n", TOPIC_TELEMETRY);
  Serial.println("============================================");
  Serial.println(jsonBuffer);
  if (connected) {
    Serial.println(published ? "STATUS : PUBLISH SUCCESS" : "STATUS : PUBLISH FAILED");
  } else {
    Serial.println("STATUS : OFFLINE (Kontrol lokal tetap berjalan)");
  }
  Serial.printf("OUTPUTS: %s\n", ENABLE_PHYSICAL_ACTUATORS
                                       ? "PHYSICAL ENABLED"
                                       : "DRY-RUN (Physical Outputs DISABLED — Relays OFF, Fan 0%)");
  Serial.printf("CTRL   : %s\n", g_latestDecision.reason);
  Serial.println("============================================");
}

// ==============================================================================
// SETUP UTAMA
// ==============================================================================
void setup() {
  // 0. Latch semua output aktuator ke kondisi OFF/0% SEGERA saat boot (sebelum delay Serial)
  latchSafeActuatorPinsEarly();

  Serial.begin(SERIAL_BAUD_RATE);
  delay(1000);

  Serial.println();
  Serial.println("============================================");
  Serial.println(" GERMINATION CHAMBER — ESP32 FIRMWARE V2");
  Serial.println(" AHT20 + BH1750 + SOIL V1.2");
  Serial.println(" MIST(26) + LED_HEATER(27) + FAN_PWM(18)");
  Serial.println("============================================");

  randomSeed(micros());
  g_commandDeduplicator.reset();

  // 1. Safe actuator initialization sebelum jaringan
  setupSafeActuatorPins();

  // 2. Inisialisasi Bus I2C (SDA=21, SCL=22) & Sensor AHT20 / BH1750
  Wire.begin(g_hardwareSensorConfig.i2cSdaPin, g_hardwareSensorConfig.i2cSclPin, g_hardwareSensorConfig.i2cClockHz);

  if (g_aht20.begin()) {
    g_aht20Ready = true;
    Serial.println("[SENSOR] AHT20 (0x38): OK");
  } else {
    g_aht20Ready = false;
    Serial.println("[SENSOR] PERINGATAN: AHT20 tidak terdeteksi!");
  }

  if (g_bh1750.begin(BH1750::CONTINUOUS_HIGH_RES_MODE)) {
    g_bh1750Ready = true;
    Serial.println("[SENSOR] BH1750 (0x23): OK");
  } else {
    g_bh1750Ready = false;
    Serial.println("[SENSOR] PERINGATAN: BH1750 tidak terdeteksi!");
  }

  // 3. Inisialisasi ADC Soil Moisture Sensor V1.2 (GPIO 34 ADC1)
  if (isSafeAdcPin(g_hardwareSensorConfig.soilMoisturePin)) {
    analogReadResolution(12);
    analogSetPinAttenuation(g_hardwareSensorConfig.soilMoisturePin, ADC_11db);
    Serial.printf("[SENSOR] Soil Moisture V1.2 (GPIO %d): OK (Uncalibrated)\n", g_hardwareSensorConfig.soilMoisturePin);
  }

  // 4. Muat konfigurasi persisten NVS
  loadChamberConfigFromNVS(activeChamberConfig);
  printChamberConfig(activeChamberConfig);

  // 5. Inisialisasi Wi-Fi & MQTT (Non-blocking)
  setupWiFiAndMQTT();

  Serial.println("[SETUP SELESAI] Local controller & safety aktif.");
}

// ==============================================================================
// LOOP UTAMA
// ==============================================================================
void loop() {
  unsigned long currentMillis = millis();

  // 1. Pemeliharaan koneksi non-blocking Wi-Fi & MQTT
  maintainWiFiConnection(currentMillis);
  maintainMQTTConnection(currentMillis);
  runMQTTLoop();

  // 2. Siklus periodik: Baca Sensor -> Evaluasi Kontrol + Safety -> Terapkan GPIO -> Publish Telemetri
  if (currentMillis - previousTelemetryMillis >= TELEMETRY_INTERVAL_MS) {
    previousTelemetryMillis = currentMillis;

    ChamberSensorPackage pkg;
    if (g_sensorSourceMode == SENSOR_SOURCE_SIMULATED) {
      pkg = generateSimulatedReading(
          random(240, 310) / 10.0f,
          random(720, 920) / 10.0f,
          random(10, 5000) / 100.0f,
          random(1500, 3000),
          currentMillis);
    } else {
      // Non-blocking I2C recovery jika sensor sempat tidak terdeteksi saat boot
      if (!g_aht20Ready && g_aht20.begin()) {
        g_aht20Ready = true;
        Serial.println("[SENSOR RECOVERY] AHT20 (0x38) terdeteksi kembali: OK");
      }
      if (!g_bh1750Ready && g_bh1750.begin(BH1750::CONTINUOUS_HIGH_RES_MODE)) {
        g_bh1750Ready = true;
        Serial.println("[SENSOR RECOVERY] BH1750 (0x23) terdeteksi kembali: OK");
      }

      pkg = readPhysicalSensorsSafely(
          currentMillis,
          g_hardwareSensorConfig,
          &g_aht20,
          g_aht20Ready,
          &g_bh1750,
          g_bh1750Ready);
    }

    g_latestSensorSnap = bridgeToAutoSnapshot(pkg);
    g_hasSensorSample  = true;

    // Evaluasi kontrol AUTO/MANUAL + Safety Override lokal (tidak bergantung MQTT!)
    g_latestDecision = evaluateChamberControl(
        activeChamberConfig,
        g_latestSensorSnap,
        g_requestedActuators,
        g_manualTargets,
        g_controllerState,
        currentMillis);

    // DEF-04: Reset target manual Mist Maker setelah timeout agar cooldown tidak auto-restart
    if (g_latestDecision.manualMistTargetReset) {
      g_manualTargets.mistMaker = false;
    }

    // Terapkan output ke Relay CH1, Relay CH2, dan Fan PWM GPIO 18
    applyPhysicalOutputs(g_latestDecision.targets);

    // Publish telemetri JSON v2
    buildAndPublishTelemetry(currentMillis, pkg);
  }
}
