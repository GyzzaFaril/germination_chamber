#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include "chamber_config.h"
#include "auto_evaluator.h"
#include "sensor_manager.h"

// Mode sumber data sensor: SIMULASI (aman / dry-run) vs FISIK (membutuhkan konfirmasi wiring)
// Default aman: SENSOR_SOURCE_SIMULATED
SensorDataSource g_sensorSourceMode = SENSOR_SOURCE_SIMULATED;

// Konfigurasi adapter sensor perangkat keras fisik (Safety Guard)
// isHardwareConfigVerified = false memastikan pembacaan fisik tidak mengeksekusi I2C/GPIO liar
HardwareSensorConfig g_hardwareSensorConfig = getDefaultHardwareSensorConfig();

// State evaluasi kontrol AUTO (RAM only - Dry-Run)
AutoEvaluatorState g_autoState = getDefaultAutoEvaluatorState();
AutoDecisionResult g_latestAutoDecision;

// Struct untuk penampung hasil parsing dan validasi payload kontrol
struct ValidatedActuatorCommand {
  bool hasMistMaker = false;
  bool mistMakerVal = false;

  bool hasBlower = false;
  bool blowerVal = false;

  bool hasIntakeFan = false;
  int intakeFanVal = 0;

  bool hasExhaustFan = false;
  int exhaustFanVal = 0;

  bool hasLampu1 = false;
  bool lampu1Val = false;

  bool hasLampu2 = false;
  bool lampu2Val = false;

  bool hasLampu3 = false;
  bool lampu3Val = false;

  bool hasLampu4 = false;
  bool lampu4Val = false;

  bool hasLampu5 = false;
  bool lampu5Val = false;

  size_t validFieldCount = 0;
};

// =====================================================
// WIFI CONFIGURATION
// =====================================================
#if __has_include("wifi_credentials.h")
  #include "wifi_credentials.h"
#else
  #include "wifi_credentials.example.h"
#endif

const char* ssid = WIFI_SSID;
const char* password = WIFI_PASSWORD;

// =====================================================
// MQTT - HIVEMQ
// =====================================================
const char* mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// ESP32 -> Flutter / MQTT
const char* topic_data =
  "GerminationChamber/slave1/data";

// Flutter -> ESP32
const char* topic_control =
  "GerminationChamber/slave1/control";

// Backend -> ESP32 (Konfigurasi Setpoint)
const char* topic_setpoint =
  "GerminationChamber/slave1/setpoint";

// Backend -> ESP32 (Sinkronisasi Mode Operasi)
const char* topic_mode =
  "GerminationChamber/slave1/mode";

// ESP32 -> Backend (Acknowledgment Konfigurasi)
const char* topic_ack =
  "GerminationChamber/slave1/ack";

// =====================================================
// MQTT CLIENT
// =====================================================
WiFiClient espClient;
PubSubClient mqttClient(espClient);

// =====================================================
// TIMER & CONNECTION STATE (NON-BLOCKING)
// =====================================================
unsigned long previousMillis = 0;
const unsigned long interval = 5000; // 5 detik

// Wi-Fi Timers & State (Non-blocking)
unsigned long lastWiFiCheckMillis = 0;
const unsigned long WIFI_RETRY_INTERVAL = 10000; // Coba reconnect Wi-Fi setiap 10 detik jika terputus
bool wifiWasConnected = false;

// MQTT Timers & Exponential Backoff (Non-blocking)
unsigned long lastMQTTAttemptMillis = 0;
const unsigned long MQTT_RETRY_BASE = 5000;       // Interval awal: 5 detik
const unsigned long MQTT_RETRY_MAX  = 60000;      // Interval maksimal: 60 detik
unsigned long mqttRetryInterval     = MQTT_RETRY_BASE;
bool mqttWasConnected = false;

// =====================================================
// KONFIGURASI OUTPUT FISIK & PINOUT (FAILSAFE)
// =====================================================
// PERINGATAN KESELAMATAN PERANGKAT KERAS:
// - Default: false (DINONAKTIFKAN).
// - JANGAN mengaktifkan konstanta ini menjadi true sebelum:
//   1. Nomor pin GPIO fisik telah ditetapkan dan diverifikasi dengan multimeter/skema.
//   2. Karakteristik polaritas relay telah diverifikasi (Active-LOW vs Active-HIGH).
//   3. Driver kipas telah diverifikasi (apakah relay on/off biasa atau modul PWM MOSFET).
//   4. Menghindari pin I2C default (GPIO 21 SDA & GPIO 22 SCL untuk SHT31 & AS7341).
//   5. Menghindari Strapping Pins (GPIO 0, 2, 12, 15) dan Flash Pins (GPIO 6-11).
//   6. Menghindari Input-Only Pins (GPIO 34, 35, 36, 39).
#define ENABLE_PHYSICAL_ACTUATORS false

// Konfigurasi polaritas relay / driver aktuator:
// true  = Active-LOW (Modul relay 5V optoisolator umum: LOW = ON / Kontak Tertutup, HIGH = OFF)
// false = Active-HIGH (Driver transistor NPN / MOSFET logika standar: HIGH = ON, LOW = OFF)
#define RELAY_ACTIVE_LOW true

// Pemetaan pin GPIO fisik (Nilai -1 berarti pin belum ditetapkan / belum terpasang)
// PENTING: Jangan mengisi nomor pin acak atau berasumsi tanpa dokumen skema resmi!
const int PIN_MIST_MAKER  = -1;
const int PIN_BLOWER      = -1;
const int PIN_INTAKE_FAN  = -1; // Memerlukan konfirmasi: Relay Digital vs PWM LEDC
const int PIN_EXHAUST_FAN = -1; // Memerlukan konfirmasi: Relay Digital vs PWM LEDC
const int PIN_LAMPU_1     = -1;
const int PIN_LAMPU_2     = -1;
const int PIN_LAMPU_3     = -1;
const int PIN_LAMPU_4     = -1;
const int PIN_LAMPU_5     = -1;

// =====================================================
// STATUS TARGET AKTUATOR
// Nilai awal semua OFF / 0 (Kondisi aman saat startup)
// =====================================================
bool mistMaker = false;
bool blower = false;
int intakeFan = 0;
int exhaustFan = 0;
bool lampu1 = false;
bool lampu2 = false;
bool lampu3 = false;
bool lampu4 = false;
bool lampu5 = false;

// Helper untuk konversi status aktif ke level logika tegangan GPIO
inline uint8_t relayLevel(bool isActive) {
  if (RELAY_ACTIVE_LOW) {
    return isActive ? LOW : HIGH;
  } else {
    return isActive ? HIGH : LOW;
  }
}

// =====================================================
// FUNGSI 1: INISIALISASI PIN AMAN (STARTUP FAILSAFE)
// =====================================================
void setupSafeActuatorPins() {
  Serial.println();
  Serial.println("====================================");
  Serial.println(" INISIALISASI STATUS AKTUATOR");
  Serial.println("====================================");

  if (!ENABLE_PHYSICAL_ACTUATORS) {
    Serial.println("Mode: SIMULASI MEMORI (ENABLE_PHYSICAL_ACTUATORS = false)");
    Serial.println("GPIO fisik tidak diaktifkan untuk keamanan perangkat.");
    Serial.println("====================================");
    return;
  }

  Serial.println("Mode: FISIK AKTIF (ENABLE_PHYSICAL_ACTUATORS = true)");
  Serial.print("Polaritas Relay: ");
  Serial.println(RELAY_ACTIVE_LOW ? "Active-LOW (LOW = ON, HIGH = OFF)" : "Active-HIGH (HIGH = ON, LOW = OFF)");

  const int pinList[] = {
    PIN_MIST_MAKER, PIN_BLOWER, PIN_INTAKE_FAN, PIN_EXHAUST_FAN,
    PIN_LAMPU_1, PIN_LAMPU_2, PIN_LAMPU_3, PIN_LAMPU_4, PIN_LAMPU_5
  };
  const size_t totalPins = sizeof(pinList) / sizeof(pinList[0]);

  // Failsafe: Set semua pin ke kondisi MATI / OFF segera saat startup
  const uint8_t safeOffLevel = relayLevel(false);

  for (size_t i = 0; i < totalPins; i++) {
    int p = pinList[i];
    if (p >= 0) {
      pinMode(p, OUTPUT);
      digitalWrite(p, safeOffLevel);
      Serial.print("Pin GPIO ");
      Serial.print(p);
      Serial.println(" diinisialisasi ke status OFF.");
    }
  }

  Serial.println("Seluruh pin terpasang telah diset ke kondisi aman (OFF).");
  Serial.println("====================================");
}

// =====================================================
// FUNGSI 2: PARSER & VALIDASI PAYLOAD KONTROL MQTT
// =====================================================
bool parseAndValidateControlMessage(
  const String& message,
  ValidatedActuatorCommand& cmd,
  String& errorReason
) {
  cmd = ValidatedActuatorCommand();

  StaticJsonDocument<512> doc;
  DeserializationError jsonErr = deserializeJson(doc, message);

  if (jsonErr) {
    errorReason = String("JSON parse error: ") + jsonErr.c_str();
    return false;
  }

  if (!doc.is<JsonObject>()) {
    errorReason = "Payload root harus berupa JSON Object";
    return false;
  }

  JsonObject root = doc.as<JsonObject>();

  if (root.size() == 0) {
    errorReason = "Payload JSON object kosong";
    return false;
  }

  // 1. Validasi keamanan ketat: Tolak payload jika memuat field yang tidak dikenal
  for (JsonPair kv : root) {
    const char* key = kv.key().c_str();
    if (strcmp(key, "mist_maker") != 0 &&
        strcmp(key, "blower") != 0 &&
        strcmp(key, "intakefan") != 0 &&
        strcmp(key, "exhaustfan") != 0 &&
        strcmp(key, "lampu1") != 0 &&
        strcmp(key, "lampu2") != 0 &&
        strcmp(key, "lampu3") != 0 &&
        strcmp(key, "lampu4") != 0 &&
        strcmp(key, "lampu5") != 0) {
      errorReason = String("Field tidak dikenal atau tidak didukung: '") + key + "'";
      return false;
    }
  }

  // 2. Mist Maker (harus boolean true/false)
  if (root.containsKey("mist_maker")) {
    JsonVariant v = root["mist_maker"];
    if (!v.is<bool>()) {
      errorReason = "Field 'mist_maker' harus bernilai boolean (true/false)";
      return false;
    }
    cmd.hasMistMaker = true;
    cmd.mistMakerVal = v.as<bool>();
    cmd.validFieldCount++;
  }

  // 3. Blower (harus boolean true/false)
  if (root.containsKey("blower")) {
    JsonVariant v = root["blower"];
    if (!v.is<bool>()) {
      errorReason = "Field 'blower' harus bernilai boolean (true/false)";
      return false;
    }
    cmd.hasBlower = true;
    cmd.blowerVal = v.as<bool>();
    cmd.validFieldCount++;
  }

  // 4. Intake Fan (harus integer bulat 0-100)
  if (root.containsKey("intakefan")) {
    JsonVariant v = root["intakefan"];
    if (v.is<bool>() || !v.is<int>()) {
      errorReason = "Field 'intakefan' harus bernilai integer (0-100)";
      return false;
    }
    if (v.is<float>() && (v.as<float>() != (float)v.as<int>())) {
      errorReason = "Field 'intakefan' harus bernilai integer bulat tanpa desimal";
      return false;
    }
    int rawVal = v.as<int>();
    if (rawVal < 0 || rawVal > 100) {
      errorReason = "Field 'intakefan' di luar rentang sah (0-100)";
      return false;
    }
    cmd.hasIntakeFan = true;
    cmd.intakeFanVal = rawVal;
    cmd.validFieldCount++;
  }

  // 5. Exhaust Fan (harus integer bulat 0-100)
  if (root.containsKey("exhaustfan")) {
    JsonVariant v = root["exhaustfan"];
    if (v.is<bool>() || !v.is<int>()) {
      errorReason = "Field 'exhaustfan' harus bernilai integer (0-100)";
      return false;
    }
    if (v.is<float>() && (v.as<float>() != (float)v.as<int>())) {
      errorReason = "Field 'exhaustfan' harus bernilai integer bulat tanpa desimal";
      return false;
    }
    int rawVal = v.as<int>();
    if (rawVal < 0 || rawVal > 100) {
      errorReason = "Field 'exhaustfan' di luar rentang sah (0-100)";
      return false;
    }
    cmd.hasExhaustFan = true;
    cmd.exhaustFanVal = rawVal;
    cmd.validFieldCount++;
  }

  // 6. Lampu 1 sampai 5 (masing-masing harus boolean true/false)
  if (root.containsKey("lampu1")) {
    JsonVariant v = root["lampu1"];
    if (!v.is<bool>()) { errorReason = "Field 'lampu1' harus bernilai boolean (true/false)"; return false; }
    cmd.hasLampu1 = true; cmd.lampu1Val = v.as<bool>(); cmd.validFieldCount++;
  }
  if (root.containsKey("lampu2")) {
    JsonVariant v = root["lampu2"];
    if (!v.is<bool>()) { errorReason = "Field 'lampu2' harus bernilai boolean (true/false)"; return false; }
    cmd.hasLampu2 = true; cmd.lampu2Val = v.as<bool>(); cmd.validFieldCount++;
  }
  if (root.containsKey("lampu3")) {
    JsonVariant v = root["lampu3"];
    if (!v.is<bool>()) { errorReason = "Field 'lampu3' harus bernilai boolean (true/false)"; return false; }
    cmd.hasLampu3 = true; cmd.lampu3Val = v.as<bool>(); cmd.validFieldCount++;
  }
  if (root.containsKey("lampu4")) {
    JsonVariant v = root["lampu4"];
    if (!v.is<bool>()) { errorReason = "Field 'lampu4' harus bernilai boolean (true/false)"; return false; }
    cmd.hasLampu4 = true; cmd.lampu4Val = v.as<bool>(); cmd.validFieldCount++;
  }
  if (root.containsKey("lampu5")) {
    JsonVariant v = root["lampu5"];
    if (!v.is<bool>()) { errorReason = "Field 'lampu5' harus bernilai boolean (true/false)"; return false; }
    cmd.hasLampu5 = true; cmd.lampu5Val = v.as<bool>(); cmd.validFieldCount++;
  }

  if (cmd.validFieldCount == 0) {
    errorReason = "Tidak ada field perintah yang valid atau dikenali dalam payload";
    return false;
  }

  return true;
}

// =====================================================
// FUNGSI 3: UPDATE TARGET STATUS AKTUATOR
// =====================================================
void updateActuatorTargets(const ValidatedActuatorCommand& cmd) {
  if (cmd.hasMistMaker)  mistMaker  = cmd.mistMakerVal;
  if (cmd.hasBlower)     blower     = cmd.blowerVal;
  if (cmd.hasIntakeFan)  intakeFan  = cmd.intakeFanVal;
  if (cmd.hasExhaustFan) exhaustFan = cmd.exhaustFanVal;
  if (cmd.hasLampu1)     lampu1     = cmd.lampu1Val;
  if (cmd.hasLampu2)     lampu2     = cmd.lampu2Val;
  if (cmd.hasLampu3)     lampu3     = cmd.lampu3Val;
  if (cmd.hasLampu4)     lampu4     = cmd.lampu4Val;
  if (cmd.hasLampu5)     lampu5     = cmd.lampu5Val;
}

// =====================================================
// FUNGSI 4: PENERAPAN OUTPUT KE GPIO FISIK
// =====================================================
void applyPhysicalOutputs() {
  if (!ENABLE_PHYSICAL_ACTUATORS) {
    // Mode aman: tidak menyentuh pin hardware
    return;
  }

  // Terapkan ke pin relay / driver yang telah terdefinisi (pin >= 0)
  if (PIN_MIST_MAKER >= 0) digitalWrite(PIN_MIST_MAKER, relayLevel(mistMaker));
  if (PIN_BLOWER >= 0)     digitalWrite(PIN_BLOWER, relayLevel(blower));

  if (PIN_LAMPU_1 >= 0)    digitalWrite(PIN_LAMPU_1, relayLevel(lampu1));
  if (PIN_LAMPU_2 >= 0)    digitalWrite(PIN_LAMPU_2, relayLevel(lampu2));
  if (PIN_LAMPU_3 >= 0)    digitalWrite(PIN_LAMPU_3, relayLevel(lampu3));
  if (PIN_LAMPU_4 >= 0)    digitalWrite(PIN_LAMPU_4, relayLevel(lampu4));
  if (PIN_LAMPU_5 >= 0)    digitalWrite(PIN_LAMPU_5, relayLevel(lampu5));

  // Kontrol Kipas:
  // Catatan: Kipas 12V DC umumnya dikontrol dengan modul MOSFET PWM atau Relay.
  // Jika pin kipas diset sebagai Relay Digital: speed > 0 dianggap ON, 0 = OFF.
  // Jika rangkaian fisik mendukung PWM (misal ESP32 LEDC), fungsi ledcWrite dapat diterapkan setelah verifikasi.
  if (PIN_INTAKE_FAN >= 0) {
    digitalWrite(PIN_INTAKE_FAN, relayLevel(intakeFan > 0));
  }
  if (PIN_EXHAUST_FAN >= 0) {
    digitalWrite(PIN_EXHAUST_FAN, relayLevel(exhaustFan > 0));
  }
}

// =====================================================
// FUNGSI 5: CETAK DEBUG STATUS AKTUATOR
// =====================================================
void printActuatorStatus() {
  Serial.println();
  Serial.println("--------- STATUS AKTUATOR ---------");
  Serial.print("Mist Maker  : "); Serial.println(mistMaker ? "ON" : "OFF");
  Serial.print("Blower      : "); Serial.println(blower ? "ON" : "OFF");
  Serial.print("Intake Fan  : "); Serial.print(intakeFan); Serial.println(" %");
  Serial.print("Exhaust Fan : "); Serial.print(exhaustFan); Serial.println(" %");
  Serial.print("Lampu 1     : "); Serial.println(lampu1 ? "ON" : "OFF");
  Serial.print("Lampu 2     : "); Serial.println(lampu2 ? "ON" : "OFF");
  Serial.print("Lampu 3     : "); Serial.println(lampu3 ? "ON" : "OFF");
  Serial.print("Lampu 4     : "); Serial.println(lampu4 ? "ON" : "OFF");
  Serial.print("Lampu 5     : "); Serial.println(lampu5 ? "ON" : "OFF");
  Serial.print("Mode Fisik  : ");
  Serial.println(ENABLE_PHYSICAL_ACTUATORS ? "AKTIF KE GPIO" : "SIMULASI MEMORI (PIN FISIK OFF)");
  Serial.println("-----------------------------------");
}

// =====================================================
// NON-BLOCKING WIFI HANDLER
// =====================================================
void maintainWiFiConnection(unsigned long currentMillis) {

  wl_status_t status = WiFi.status();

  if (status == WL_CONNECTED) {
    if (!wifiWasConnected) {
      wifiWasConnected = true;
      Serial.println();
      Serial.println("====================================");
      Serial.println(" WIFI CONNECTED");
      Serial.println("====================================");
      Serial.print("SSID       : ");
      Serial.println(WiFi.SSID());
      Serial.print("IP Address : ");
      Serial.println(WiFi.localIP());
      Serial.print("RSSI       : ");
      Serial.print(WiFi.RSSI());
      Serial.println(" dBm");
      Serial.println("====================================");
    }
    return;
  }

  // Deteksi transisi dari terhubung menjadi terputus
  if (wifiWasConnected) {
    wifiWasConnected = false;
    Serial.println();
    Serial.println("[WIFI] Koneksi Wi-Fi terputus!");
  }

  // Batasi frekuensi percobaan reconnect agar tidak membanjiri modul Wi-Fi
  if (lastWiFiCheckMillis != 0 && (currentMillis - lastWiFiCheckMillis < WIFI_RETRY_INTERVAL)) {
    return;
  }

  lastWiFiCheckMillis = currentMillis;

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CONNECTING WIFI (NON-BLOCKING)");
  Serial.println("====================================");
  Serial.print("SSID : ");
  Serial.println(ssid);

  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);
}


// Forward declarations untuk NVS & Konfigurasi Chamber
extern ChamberConfig activeChamberConfig;
bool updateChamberConfig(const ChamberConfig& candidate, String& outError);
void printChamberConfig(const ChamberConfig& cfg);

// =====================================================
// PENGIRIMAN ACKNOWLEDGMENT (ACK) KONFIGURASI KE BACKEND
// =====================================================
void sendSetpointAck(uint32_t version, bool accepted, bool persistedNvs, const char* errorReason) {
  if (!mqttClient.connected()) {
    Serial.println("[ACK] Gagal mengirim ACK: MQTT tidak terhubung.");
    return;
  }

  JsonDocument doc;
  doc["slaveKey"] = activeChamberConfig.slaveKey;
  doc["type"] = "SETPOINT_ACK";
  doc["version"] = version;
  doc["accepted"] = accepted;
  doc["persistedNvs"] = persistedNvs;
  if (!accepted && errorReason != nullptr && strlen(errorReason) > 0) {
    doc["errorReason"] = errorReason;
  }
  doc["timestamp"] = (uint32_t)(millis() / 1000);

  char buf[384];
  size_t len = serializeJson(doc, buf, sizeof(buf));
  bool res = mqttClient.publish(topic_ack, buf, len);
  if (res) {
    Serial.printf("[ACK TERKIRIM] Topik: %s, Versi: %u, Accepted: %s\n", topic_ack, version, accepted ? "true" : "false");
  } else {
    Serial.printf("[ACK GAGAL] Tidak dapat mempublikasikan ACK ke %s\n", topic_ack);
  }
}

// =====================================================
// PENGIRIMAN ACKNOWLEDGMENT (ACK) MODE KE BACKEND (TAHAP 4)
// =====================================================
void sendModeAck(uint32_t version, const char* modeStr, bool accepted, bool persistedNvs, const char* errorReason) {
  if (!mqttClient.connected()) {
    Serial.println("[ACK] Gagal mengirim MODE_ACK: MQTT tidak terhubung.");
    return;
  }

  JsonDocument doc;
  doc["slaveKey"] = activeChamberConfig.slaveKey;
  doc["type"] = "MODE_ACK";
  doc["mode"] = modeStr;
  doc["version"] = version;
  doc["accepted"] = accepted;
  doc["persistedNvs"] = persistedNvs;
  if (!accepted && errorReason != nullptr && strlen(errorReason) > 0) {
    doc["errorReason"] = errorReason;
  }
  doc["timestamp"] = (uint32_t)(millis() / 1000);

  char buf[384];
  size_t len = serializeJson(doc, buf, sizeof(buf));
  bool res = mqttClient.publish(topic_ack, buf, len);
  if (res) {
    Serial.printf("[MODE_ACK TERKIRIM] Topik: %s, Versi: %u, Mode: %s, Accepted: %s, Persisted: %s\n",
                  topic_ack, version, modeStr, accepted ? "true" : "false", persistedNvs ? "true" : "false");
  } else {
    Serial.printf("[MODE_ACK GAGAL] Tidak dapat mempublikasikan MODE_ACK ke %s\n", topic_ack);
  }
}

// =====================================================
// MQTT CALLBACK
// Menerima kontrol, setpoint, atau mode dari Backend / Flutter
// =====================================================
void mqttCallback(
  char* topic,
  byte* payload,
  unsigned int length
) {

  Serial.println();
  Serial.println("====================================");
  Serial.println(" MQTT MESSAGE RECEIVED");
  Serial.println("====================================");

  Serial.print("Topic : ");
  Serial.println(topic);

  String message = "";
  for (unsigned int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  // 1. Tangani pesan konfigurasi setpoint
  if (strcmp(topic, topic_setpoint) == 0) {
    Serial.println();
    Serial.println("====================================");
    Serial.println(" SETPOINT CONFIG RECEIVED");
    Serial.println("====================================");
    Serial.print("Data  : ");
    Serial.println(message);

    ChamberConfig candidate = activeChamberConfig;
    char errBuf[128] = {0};
    uint32_t incomingVersion = 0;

    if (!parseAndValidateSetpointPayload(message.c_str(), activeChamberConfig, candidate, errBuf, sizeof(errBuf), incomingVersion)) {
      Serial.println();
      Serial.println("[SETPOINT DITOLAK] Validasi payload gagal:");
      Serial.print("Alasan: ");
      Serial.println(errBuf);
      Serial.println("[ATOMIC PROTECTION] Konfigurasi aktif di RAM tidak diubah.");
      sendSetpointAck(incomingVersion, false, false, errBuf);
      return;
    }

    String saveErr;
    if (!updateChamberConfig(candidate, saveErr)) {
      Serial.println();
      Serial.println("[SETPOINT DITOLAK] Gagal simpan ke NVS:");
      Serial.print("Alasan: ");
      Serial.println(saveErr);
      Serial.println("[ATOMIC PROTECTION] Konfigurasi aktif di RAM tidak diubah.");
      sendSetpointAck(incomingVersion, false, false, saveErr.c_str());
      return;
    }

    Serial.println();
    Serial.printf("[SETPOINT DITERAPKAN] Konfigurasi v%u berhasil disimpan ke NVS & RAM.\n", candidate.configVersion);
    printChamberConfig(activeChamberConfig);
    sendSetpointAck(candidate.configVersion, true, true, "");
    return;
  }

  // 2. Tangani pesan sinkronisasi mode operasi (AUTO / MANUAL) (Tahap 4)
  if (strcmp(topic, topic_mode) == 0) {
    Serial.println();
    Serial.println("====================================");
    Serial.println(" OPERATING MODE RECEIVED");
    Serial.println("====================================");
    Serial.print("Data  : ");
    Serial.println(message);

    uint8_t newMode = MODE_MANUAL;
    uint32_t incomingVersion = 0;
    bool isIdempotentSame = false;
    char errBuf[128] = {0};

    if (!parseAndValidateModePayload(message.c_str(), activeChamberConfig, newMode, incomingVersion, isIdempotentSame, errBuf, sizeof(errBuf))) {
      Serial.println();
      Serial.println("[MODE DITOLAK] Validasi payload gagal:");
      Serial.print("Alasan: ");
      Serial.println(errBuf);
      Serial.println("[ATOMIC PROTECTION] Mode aktif di RAM tidak diubah.");
      const char* mStr = (newMode == MODE_AUTO) ? "auto" : "manual";
      sendModeAck(incomingVersion, mStr, false, false, errBuf);
      return;
    }

    const char* mStr = (newMode == MODE_AUTO) ? "auto" : "manual";

    // Jika pesan idempoten (versi sama dan mode sama), lewati penulisan NVS
    if (isIdempotentSame) {
      Serial.println();
      Serial.printf("[MODE IDEMPOTEN] Versi v%u dan mode '%s' sudah aktif. Lewati penulisan NVS.\n", incomingVersion, mStr);
      sendModeAck(incomingVersion, mStr, true, true, "");
      return;
    }

    // Bangun kandidat konfigurasi baru
    ChamberConfig candidate = activeChamberConfig;
    candidate.operatingMode = newMode;
    candidate.modeVersion = incomingVersion;
    candidate.status = CONFIG_STATUS_CONFIRMED;

    String saveErr;
    if (!updateChamberConfig(candidate, saveErr)) {
      Serial.println();
      Serial.println("[MODE DITOLAK] Gagal simpan ke NVS:");
      Serial.print("Alasan: ");
      Serial.println(saveErr);
      Serial.println("[ATOMIC PROTECTION] Mode aktif di RAM tidak diubah.");
      sendModeAck(incomingVersion, mStr, false, false, saveErr.c_str());
      return;
    }

    Serial.println();
    Serial.printf("[MODE DITERAPKAN] Mode '%s' v%u berhasil disimpan ke NVS & RAM.\n", mStr, candidate.modeVersion);
    printChamberConfig(activeChamberConfig);
    sendModeAck(candidate.modeVersion, mStr, true, true, "");
    return;
  }

  // 3. Tangani pesan kontrol aktuator manual
  if (strcmp(topic, topic_control) == 0) {
    Serial.print("Data  : ");
    Serial.println(message);

    ValidatedActuatorCommand cmd;
    String errorReason = "";

    if (!parseAndValidateControlMessage(message, cmd, errorReason)) {
      Serial.println();
      Serial.println("[KONTROL DITOLAK] Validasi payload gagal:");
      Serial.print("Alasan: ");
      Serial.println(errorReason);
      Serial.println("Status aktuator tidak diubah (atomic protection).");
      return;
    }

    // Terapkan perubahan target perintah tervalidasi
    updateActuatorTargets(cmd);

    // Terapkan ke pin GPIO fisik jika diaktifkan
    applyPhysicalOutputs();

    // Tampilkan status terkini
    printActuatorStatus();
    return;
  }

  Serial.println("[MQTT] Pesan diabaikan: topik tidak dikenali.");
}


// =====================================================
// NON-BLOCKING MQTT HANDLER (DENGAN EXPONENTIAL BACKOFF)
// =====================================================
void maintainMQTTConnection(unsigned long currentMillis) {

  // Hanya jalankan proses MQTT jika Wi-Fi sudah terhubung
  if (WiFi.status() != WL_CONNECTED) {
    if (mqttWasConnected) {
      mqttWasConnected = false;
    }
    return;
  }

  if (mqttClient.connected()) {
    if (!mqttWasConnected) {
      mqttWasConnected = true;
      mqttRetryInterval = MQTT_RETRY_BASE; // Reset interval backoff saat berhasil terhubung
      Serial.println();
      Serial.println("====================================");
      Serial.println(" MQTT CONNECTED");
      Serial.println("====================================");

      mqttClient.subscribe(topic_control);
      mqttClient.subscribe(topic_setpoint);
      mqttClient.subscribe(topic_mode);

      Serial.println("MQTT READY");
      Serial.print("Publish   : ");
      Serial.println(topic_data);
      Serial.print("Subscribe : ");
      Serial.print(topic_control);
      Serial.print(", ");
      Serial.print(topic_setpoint);
      Serial.print(", ");
      Serial.println(topic_mode);
      Serial.println("====================================");
    }
    return;
  }

  // Deteksi transisi dari terhubung menjadi terputus
  if (mqttWasConnected) {
    mqttWasConnected = false;
    Serial.println();
    Serial.println("[MQTT] Koneksi MQTT terputus!");
  }

  // Batasi percobaan reconnect berdasarkan interval backoff saat ini
  if (lastMQTTAttemptMillis != 0 && (currentMillis - lastMQTTAttemptMillis < mqttRetryInterval)) {
    return;
  }

  lastMQTTAttemptMillis = currentMillis;

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CONNECTING HIVEMQ (NON-BLOCKING)");
  Serial.println("====================================");

  String clientId = "ESP32_Germination_";
  uint64_t chipId = ESP.getEfuseMac();
  clientId += String((uint32_t)(chipId & 0xFFFFFFFF), HEX);

  Serial.print("Client ID : ");
  Serial.println(clientId);
  Serial.print("Broker    : ");
  Serial.println(mqtt_server);
  Serial.print("Port      : ");
  Serial.println(mqtt_port);
  Serial.print("Connecting... ");

  // Mencoba koneksi 1 kali secara non-blocking (tanpa while loop blocking)
  if (mqttClient.connect(clientId.c_str())) {

    Serial.println("CONNECTED");
    mqttWasConnected = true;
    mqttRetryInterval = MQTT_RETRY_BASE; // Reset backoff ke nilai dasar

    mqttClient.subscribe(topic_control);
    mqttClient.subscribe(topic_setpoint);
    mqttClient.subscribe(topic_mode);

    Serial.println("MQTT READY");
    Serial.print("Publish   : ");
    Serial.println(topic_data);
    Serial.print("Subscribe : ");
    Serial.print(topic_control);
    Serial.print(", ");
    Serial.print(topic_setpoint);
    Serial.print(", ");
    Serial.println(topic_mode);
    Serial.println("====================================");

  } else {

    Serial.println("FAILED");
    Serial.print("MQTT State : ");
    Serial.println(mqttClient.state());

    Serial.print("Next retry in: ");
    Serial.print(mqttRetryInterval / 1000);
    Serial.println(" s");

    // Terapkan exponential backoff dengan batas maksimal MQTT_RETRY_MAX
    mqttRetryInterval = mqttRetryInterval * 2;
    if (mqttRetryInterval > MQTT_RETRY_MAX) {
      mqttRetryInterval = MQTT_RETRY_MAX;
    }
  }
}


// =====================================================
// NVS & KONFIGURASI CHAMBER (PERSISTEN)
// =====================================================
Preferences preferences;
ChamberConfig activeChamberConfig;

// Cetak konfigurasi chamber ke Serial Monitor
void printChamberConfig(const ChamberConfig& cfg) {
  Serial.println();
  Serial.println("============================================");
  Serial.println(" KONFIGURASI CHAMBER TERKINI (NVS/RAM)");
  Serial.println("============================================");
  Serial.print("Slave Key      : "); Serial.println(cfg.slaveKey);
  Serial.print("Schema Version : v"); Serial.println(cfg.schemaVersion);
  Serial.print("Config Version : "); Serial.println(cfg.configVersion);
  Serial.print("Status         : ");
  if (cfg.status == CONFIG_STATUS_CONFIRMED) {
    Serial.println("CONFIRMED (Terkonfirmasi Server/User)");
  } else {
    Serial.println("DEFAULT_UNCONFIRMED (Fallback Default - Belum Dikonfirmasi)");
  }
  Serial.print("Operating Mode : ");
  Serial.println(cfg.operatingMode == MODE_AUTO ? "AUTO" : "MANUAL");

  Serial.println("--- Parameter Suhu (°C) ---");
  Serial.print("Target: "); Serial.print(cfg.tempSetpoint, 1);
  Serial.print(" | Min: "); Serial.print(cfg.tempLower, 1);
  Serial.print(" | Max: "); Serial.println(cfg.tempUpper, 1);

  Serial.println("--- Parameter Kelembapan (%) ---");
  Serial.print("Target: "); Serial.print(cfg.humiditySetpoint, 1);
  Serial.print(" | Min: "); Serial.print(cfg.humidityLower, 1);
  Serial.print(" | Max: "); Serial.println(cfg.humidityUpper, 1);

  Serial.println("--- Parameter Cahaya (Lux/Raw) ---");
  Serial.print("Target: "); Serial.print(cfg.lightSetpoint);
  Serial.print(" | Min: "); Serial.print(cfg.lightLower);
  Serial.print(" | Max: "); Serial.println(cfg.lightUpper);

  Serial.println("--- Parameter Ventilasi & Pewaktuan ---");
  Serial.print("Intake Fan: "); Serial.print(cfg.intakeFanSpeed); Serial.println("%");
  Serial.print("Exhaust Fan: "); Serial.print(cfg.exhaustFanSpeed); Serial.println("%");
  Serial.print("Blower Delay: "); Serial.print(cfg.blowerDelay); Serial.println(" detik");
  Serial.print("Mist Off: "); Serial.print(cfg.mistOff); Serial.println(" detik");
  Serial.print("CRC32: 0x"); Serial.println(cfg.checksum, HEX);
  Serial.println("============================================");
}

// Memuat konfigurasi dari flash NVS dengan verifikasi integritas & schema
bool loadChamberConfigFromNVS(ChamberConfig& outConfig) {
  if (!preferences.begin(NVS_NAMESPACE, true)) {
    Serial.println("[NVS ERROR] Gagal membuka namespace NVS dalam mode read-only.");
    outConfig = getDefaultChamberConfig();
    return false;
  }

  if (!preferences.isKey(NVS_KEY_BLOB)) {
    Serial.println("[NVS] Namespace ditemukan tetapi kunci 'config' tidak ada (NVS Kosong).");
    Serial.println("[NVS] Memuat konfigurasi fallback [DEFAULT_UNCONFIRMED].");
    preferences.end();
    outConfig = getDefaultChamberConfig();
    return false;
  }

  ChamberConfig loaded;
  size_t readBytes = preferences.getBytes(NVS_KEY_BLOB, &loaded, sizeof(ChamberConfig));
  preferences.end();

  if (readBytes != sizeof(ChamberConfig)) {
    Serial.printf("[NVS ERROR] Ukuran blob tidak sesuai (dibaca %d bytes, ekspektasi %d bytes).\n", (int)readBytes, (int)sizeof(ChamberConfig));
    Serial.println("[NVS] Memuat konfigurasi fallback [DEFAULT_UNCONFIRMED].");
    outConfig = getDefaultChamberConfig();
    return false;
  }

  uint32_t expectedCRC = calculateConfigCRC32(&loaded);
  if (expectedCRC != loaded.checksum) {
    Serial.printf("[NVS ERROR] Checksum CRC32 tidak cocok (0x%08X vs 0x%08X). Data flash rusak!\n", expectedCRC, loaded.checksum);
    Serial.println("[NVS] Memuat konfigurasi fallback [DEFAULT_UNCONFIRMED].");
    outConfig = getDefaultChamberConfig();
    return false;
  }

  char errBuf[128] = {0};
  if (!validateChamberConfig(loaded, errBuf, sizeof(errBuf))) {
    Serial.print("[NVS ERROR] Validasi konfigurasi NVS gagal: ");
    Serial.println(errBuf);
    Serial.println("[NVS] Memuat konfigurasi fallback [DEFAULT_UNCONFIRMED].");
    outConfig = getDefaultChamberConfig();
    return false;
  }

  outConfig = loaded;
  Serial.println("[NVS] Konfigurasi berhasil dimuat dan diverifikasi dari NVS.");
  return true;
}

// Menyimpan konfigurasi ke NVS (dengan dirty-check, penghitungan CRC32, dan read-back verification)
bool saveChamberConfigToNVS(const ChamberConfig& newConfig) {
  char errBuf[128] = {0};
  if (!validateChamberConfig(newConfig, errBuf, sizeof(errBuf))) {
    Serial.print("[NVS ERROR] Penulisan NVS dibatalkan, kandidat tidak valid: ");
    Serial.println(errBuf);
    return false;
  }

  // Dirty check: Hindari penulisan flash berulang jika tidak ada perubahan
  if (isConfigEqual(activeChamberConfig, newConfig)) {
    Serial.println("[NVS] Konfigurasi identik dengan yang aktif di RAM. Penulisan flash dilewati.");
    return true;
  }

  ChamberConfig toSave = newConfig;
  toSave.checksum = calculateConfigCRC32(&toSave);

  if (!preferences.begin(NVS_NAMESPACE, false)) {
    Serial.println("[NVS ERROR] Gagal membuka namespace NVS untuk penulisan.");
    return false;
  }

  size_t written = preferences.putBytes(NVS_KEY_BLOB, &toSave, sizeof(ChamberConfig));
  preferences.end();

  if (written != sizeof(ChamberConfig)) {
    Serial.printf("[NVS ERROR] Penulisan blob NVS gagal/parsial (%d dari %d bytes).\n", (int)written, (int)sizeof(ChamberConfig));
    return false;
  }

  // Read-back verification untuk memastikan data tersimpan utuh di flash
  if (preferences.begin(NVS_NAMESPACE, true)) {
    ChamberConfig verifyCfg;
    size_t vLen = preferences.getBytes(NVS_KEY_BLOB, &verifyCfg, sizeof(ChamberConfig));
    preferences.end();

    if (vLen != sizeof(ChamberConfig) || calculateConfigCRC32(&verifyCfg) != toSave.checksum) {
      Serial.println("[NVS ERROR] Verifikasi read-back NVS gagal! Flash mungkin korup.");
      return false;
    }
  }

  activeChamberConfig = toSave;
  Serial.println("[NVS] Konfigurasi berhasil disimpan dan diverifikasi di NVS.");
  return true;
}

// Update konfigurasi dengan atomic protection (mempertahankan konfigurasi lama jika gagal)
bool updateChamberConfig(const ChamberConfig& candidate, String& outError) {
  char errBuf[128] = {0};
  if (!validateChamberConfig(candidate, errBuf, sizeof(errBuf))) {
    outError = String(errBuf);
    Serial.print("[CONFIG REJECTED] Kandidat konfigurasi ditolak: ");
    Serial.println(outError);
    Serial.println("[ATOMIC PROTECTION] Konfigurasi aktif sebelumnya dipertahankan.");
    return false;
  }

  if (!saveChamberConfigToNVS(candidate)) {
    outError = "Gagal menulis atau memverifikasi ke flash NVS";
    Serial.println("[ATOMIC PROTECTION] Gagal simpan ke NVS. Konfigurasi aktif dipertahankan.");
    return false;
  }

  outError = "";
  return true;
}

// Inisialisasi NVS saat startup
void initAndLoadChamberConfig() {
  bool success = loadChamberConfigFromNVS(activeChamberConfig);
  if (!success) {
    Serial.println();
    Serial.println("=================================================");
    Serial.println(" PERHATIAN KESELAMATAN (NVS STARTUP):");
    Serial.println(" Konfigurasi menggunakan fallback DEFAULT_UNCONFIRMED.");
    Serial.println(" Parameter ini BELUM disetujui untuk tanaman nyata.");
    Serial.println("=================================================");
  }
  printChamberConfig(activeChamberConfig);
}

// Menjalankan self-test validasi parameter dan proteksi rollback saat startup
void runConfigValidationSelfTests() {
  Serial.println();
  Serial.println("====================================");
  Serial.println(" RUNNING CONFIG SELF-TESTS (RAM)");
  Serial.println("====================================");

  char errBuf[128] = {0};

  // Test 1: Default config valid
  ChamberConfig def = getDefaultChamberConfig();
  bool t1 = validateChamberConfig(def, errBuf, sizeof(errBuf));
  Serial.print("Test 1 (Default valid)     : "); Serial.println(t1 ? "PASS" : "FAIL");

  // Test 2: Inverted temp
  def.tempLower = 35.0f; def.tempSetpoint = 25.0f;
  bool t2 = !validateChamberConfig(def, errBuf, sizeof(errBuf));
  Serial.print("Test 2 (Reject Inverted T) : "); Serial.println(t2 ? "PASS" : "FAIL");

  // Test 3: Out of range humidity
  def = getDefaultChamberConfig();
  def.humidityUpper = 105.0f;
  bool t3 = !validateChamberConfig(def, errBuf, sizeof(errBuf));
  Serial.print("Test 3 (Reject Out-range H): "); Serial.println(t3 ? "PASS" : "FAIL");

  // Test 4: Schema version mismatch
  def = getDefaultChamberConfig();
  def.schemaVersion = 99;
  bool t4 = !validateChamberConfig(def, errBuf, sizeof(errBuf));
  Serial.print("Test 4 (Reject Bad Schema) : "); Serial.println(t4 ? "PASS" : "FAIL");

  // Test 5: Atomic rollback on invalid update
  ChamberConfig currentGood = activeChamberConfig;
  String errStr;
  ChamberConfig badCandidate = getDefaultChamberConfig();
  badCandidate.tempSetpoint = 55.0f; // Invalid
  bool t5 = !updateChamberConfig(badCandidate, errStr) && isConfigEqual(activeChamberConfig, currentGood);
  Serial.print("Test 5 (Atomic Rollback)   : "); Serial.println(t5 ? "PASS" : "FAIL");

  Serial.println("====================================");
}


// =====================================================
// SETUP
// =====================================================
void setup() {

  Serial.begin(115200);

  delay(1000);

  Serial.println();
  Serial.println("============================================");
  Serial.println(" GERMINATION CHAMBER");
  Serial.println(" ESP32 + HIVEMQ");
  Serial.println(" SENSOR DUMMY + MQTT CONTROL");
  Serial.println("============================================");

  randomSeed(micros());

  // Failsafe inisialisasi pin aktuator sebelum koneksi jaringan
  setupSafeActuatorPins();

  // Inisialisasi NVS dan muat konfigurasi chamber
  initAndLoadChamberConfig();

  // Jalankan self-test validasi parameter dan proteksi rollback
  runConfigValidationSelfTests();

  mqttClient.setServer(
    mqtt_server,
    mqtt_port
  );

  mqttClient.setCallback(
    mqttCallback
  );

  mqttClient.setBufferSize(
    2048
  );

  // Inisiasi awal koneksi Wi-Fi secara non-blocking
  maintainWiFiConnection(millis());

  Serial.println();
  Serial.println("[SETUP SELESAI] Firmware siap menjalankan loop utama.");
}


// =====================================================
// LOOP
// =====================================================
void loop() {

  unsigned long currentMillis = millis();

  // ===================================================
  // PEMELIHARAAN KONEKSI NON-BLOCKING (WIFI & MQTT)
  // ===================================================
  maintainWiFiConnection(currentMillis);
  maintainMQTTConnection(currentMillis);

  // Jalankan MQTT loop jika koneksi sedang aktif
  if (mqttClient.connected()) {
    mqttClient.loop();
  }


  // ===================================================
  // TIMER SAMPLING & PUBLISH
  // ===================================================
  if (
    currentMillis - previousMillis
    >= interval
  ) {

    previousMillis =
      currentMillis;


    // =================================================
    // PEMBACAAN SENSOR (ABSTRAKSI SENSOR MANAGER)
    // =================================================
    ChamberSensorPackage currentSensorPkg;
    if (g_sensorSourceMode == SENSOR_SOURCE_SIMULATED) {
      float rawSuhu1 = random(200, 301) / 10.0f;
      float rawSuhu2 = random(200, 301) / 10.0f;
      float rawKelembaban1 = random(700, 951) / 10.0f;
      float rawKelembaban2 = random(700, 951) / 10.0f;
      int rawWaterLevel = random(0, 101);

      SpectralReading spec;
      spec.f1_415nm = random(800, 2001);
      spec.f2_445nm = random(1500, 3501);
      spec.f3_480nm = random(2500, 5001);
      spec.f4_515nm = random(3500, 7001);
      spec.f5_555nm = random(5000, 10001);
      spec.f6_590nm = random(4000, 9001);
      spec.f7_630nm = random(3000, 7001);
      spec.f8_680nm = random(2000, 5001);
      spec.clearChannel = random(10000, 25001);
      spec.nirChannel = random(500, 2001);
      spec.isValid = true;
      spec.errorCode = SENSOR_ERR_NONE;

      currentSensorPkg = generateSimulatedReading(
        rawSuhu1, rawSuhu2, rawKelembaban1, rawKelembaban2, rawWaterLevel, currentMillis, &spec
      );
    } else {
      // Mode FISIK: Dilindungi safety guard karena hardware belum diverifikasi
      currentSensorPkg = readPhysicalSensorsSafely(currentMillis, g_hardwareSensorConfig);
    }

    // Variabel lokal untuk kompatibilitas logging dan serial monitor
    float suhu1 = currentSensorPkg.temp1.value;
    float suhu2 = currentSensorPkg.temp2.value;
    float kelembaban1 = currentSensorPkg.humidity1.value;
    float kelembaban2 = currentSensorPkg.humidity2.value;
    int waterLevel = (int)currentSensorPkg.waterLevel.value;

    int F1 = currentSensorPkg.spectral.f1_415nm;
    int F2 = currentSensorPkg.spectral.f2_445nm;
    int F3 = currentSensorPkg.spectral.f3_480nm;
    int F4 = currentSensorPkg.spectral.f4_515nm;
    int F5 = currentSensorPkg.spectral.f5_555nm;
    int F6 = currentSensorPkg.spectral.f6_590nm;
    int F7 = currentSensorPkg.spectral.f7_630nm;
    int F8 = currentSensorPkg.spectral.f8_680nm;
    int clearChannel = currentSensorPkg.spectral.clearChannel;
    int nirChannel = currentSensorPkg.spectral.nirChannel;

    // =================================================
    // EVALUASI KONTROL AUTO (HANYA MENGGUNAKAN DATA VALID & SEGAR)
    // =================================================
    if (activeChamberConfig.operatingMode == MODE_AUTO) {
      // Bridge sensor package ke snapshot evaluator
      AutoSensorSnapshot sensorSnapshot = bridgeToAutoSnapshot(currentSensorPkg, currentMillis);

      AutoActuatorTargets currentTargets;
      currentTargets.mistMaker = mistMaker;
      currentTargets.blower = blower;
      currentTargets.intakeFan = (uint8_t)intakeFan;
      currentTargets.exhaustFan = (uint8_t)exhaustFan;
      currentTargets.lampu1 = lampu1;
      currentTargets.lampu2 = lampu2;
      currentTargets.lampu3 = lampu3;
      currentTargets.lampu4 = lampu4;
      currentTargets.lampu5 = lampu5;

      g_latestAutoDecision = evaluateAutoControl(
        activeChamberConfig,
        sensorSnapshot,
        currentTargets,
        g_autoState,
        currentMillis,
        mqttClient.connected()
      );

      // Perbarui target aktuator RAM (mode dry-run: hanya di memori, tanpa GPIO fisik)
      mistMaker  = g_latestAutoDecision.targets.mistMaker;
      blower     = g_latestAutoDecision.targets.blower;
      intakeFan  = g_latestAutoDecision.targets.intakeFan;
      exhaustFan = g_latestAutoDecision.targets.exhaustFan;
      // Lampu 1..5 tetap mengikuti status manual pengguna

      applyPhysicalOutputs(); // Tetap no-op karena ENABLE_PHYSICAL_ACTUATORS = false
    }

    // =================================================
    // BUILD JSON
    // =================================================

    StaticJsonDocument<2048> doc;

    // =================================================
    // GerminationChamber
    // =================================================

    JsonObject chamber =
      doc.createNestedObject(
        "GerminationChamber"
      );

    // =================================================
    // slave1
    // =================================================

    JsonObject slave1 =
      chamber.createNestedObject(
        "slave1"
      );

    // Metadata sumber data sensor (membedakan simulasi vs fisik)
    slave1["data_source"] = getSensorDataSourceName(currentSensorPkg.dataSource);
    slave1["sensor_valid"] = currentSensorPkg.isValid;
    if (!currentSensorPkg.isValid) {
      slave1["sensor_error"] = getSensorErrorCodeName(currentSensorPkg.overallError);
    }

    // =================================================
    // SENSOR
    // =================================================

    JsonObject sensor =
      slave1.createNestedObject(
        "sensor"
      );

    sensor["suhu1"] =
      suhu1;

    sensor["suhu2"] =
      suhu2;

    sensor["kelembaban1"] =
      kelembaban1;

    sensor["kelembaban2"] =
      kelembaban2;

    sensor["water_level"] =
      waterLevel;

    // =================================================
    // AS7341
    // =================================================

    JsonObject cahaya =
      sensor.createNestedObject(
        "cahaya"
      );

    cahaya["F1_415nm"] =
      F1;

    cahaya["F2_445nm"] =
      F2;

    cahaya["F3_480nm"] =
      F3;

    cahaya["F4_515nm"] =
      F4;

    cahaya["F5_555nm"] =
      F5;

    cahaya["F6_590nm"] =
      F6;

    cahaya["F7_630nm"] =
      F7;

    cahaya["F8_680nm"] =
      F8;

    cahaya["clear"] =
      clearChannel;

    cahaya["nir"] =
      nirChannel;


    // =================================================
    // AKTUATOR
    // =================================================

    JsonObject aktuator =
      slave1.createNestedObject(
        "aktuator"
      );

    aktuator["mist_maker"] =
      mistMaker;

    aktuator["blower"] =
      blower;

    aktuator["intakefan"] =
      intakeFan;

    aktuator["exhaustfan"] =
      exhaustFan;

    aktuator["lampu1"] =
      lampu1;

    aktuator["lampu2"] =
      lampu2;

    aktuator["lampu3"] =
      lampu3;

    aktuator["lampu4"] =
      lampu4;

    aktuator["lampu5"] =
      lampu5;


    // =================================================
    // SERIALIZE JSON
    // =================================================

    char jsonBuffer[1600];

    size_t jsonLength =
      serializeJson(
        doc,
        jsonBuffer,
        sizeof(jsonBuffer)
      );


    // =================================================
    // PUBLISH MQTT (HANYA JIKA TERHUBUNG)
    // =================================================

    bool publishStatus = false;
    bool isConnected = mqttClient.connected();

    if (isConnected) {
      publishStatus =
        mqttClient.publish(
          topic_data,
          jsonBuffer,
          jsonLength
        );
    }


    // =================================================
    // SERIAL MONITOR
    // =================================================

    Serial.println();
    Serial.println("============================================");
    Serial.println(" MQTT PUBLISH & TELEMETRY");
    Serial.println("============================================");

    Serial.print("Topic : ");
    Serial.println(topic_data);

    Serial.println();

    Serial.println(jsonBuffer);

    Serial.println();

    if (isConnected) {
      if (publishStatus) {
        Serial.println(
          "STATUS : PUBLISH SUCCESS"
        );
      } else {
        Serial.println(
          "STATUS : PUBLISH FAILED"
        );
      }
    } else {
      Serial.println(
        "STATUS : PUBLISH DILEWATI (MQTT TIDAK TERHUBUNG)"
      );
    }


    // =================================================
    // DEBUG SENSOR
    // =================================================

    Serial.println();
    Serial.println(
      "------------- SENSOR -------------"
    );

    Serial.print("Suhu 1       : ");
    Serial.print(suhu1, 1);
    Serial.println(" C");

    Serial.print("Suhu 2       : ");
    Serial.print(suhu2, 1);
    Serial.println(" C");

    Serial.print("Kelembaban 1 : ");
    Serial.print(kelembaban1, 1);
    Serial.println(" %");

    Serial.print("Kelembaban 2 : ");
    Serial.print(kelembaban2, 1);
    Serial.println(" %");

    Serial.print("Water Level  : ");
    Serial.print(waterLevel);
    Serial.println(" %");


    // =================================================
    // DEBUG AS7341
    // =================================================

    Serial.println();
    Serial.println(
      "------------- AS7341 -------------"
    );

    Serial.print("F1 415nm : ");
    Serial.println(F1);

    Serial.print("F2 445nm : ");
    Serial.println(F2);

    Serial.print("F3 480nm : ");
    Serial.println(F3);

    Serial.print("F4 515nm : ");
    Serial.println(F4);

    Serial.print("F5 555nm : ");
    Serial.println(F5);

    Serial.print("F6 590nm : ");
    Serial.println(F6);

    Serial.print("F7 630nm : ");
    Serial.println(F7);

    Serial.print("F8 680nm : ");
    Serial.println(F8);

    Serial.print("Clear    : ");
    Serial.println(clearChannel);

    Serial.print("NIR      : ");
    Serial.println(nirChannel);


    // =================================================
    // DEBUG AKTUATOR
    // =================================================

    Serial.println();
    Serial.println(
      "------------ AKTUATOR ------------"
    );

    Serial.print("Mist Maker  : ");
    Serial.println(
      mistMaker ? "ON" : "OFF"
    );

    Serial.print("Blower      : ");
    Serial.println(
      blower ? "ON" : "OFF"
    );

    Serial.print("Intake Fan  : ");
    Serial.print(intakeFan);
    Serial.println(" %");

    Serial.print("Exhaust Fan : ");
    Serial.print(exhaustFan);
    Serial.println(" %");

    Serial.print("Lampu 1     : ");
    Serial.println(
      lampu1 ? "ON" : "OFF"
    );

    Serial.print("Lampu 2     : ");
    Serial.println(
      lampu2 ? "ON" : "OFF"
    );

    Serial.print("Lampu 3     : ");
    Serial.println(
      lampu3 ? "ON" : "OFF"
    );

    Serial.print("Lampu 4     : ");
    Serial.println(
      lampu4 ? "ON" : "OFF"
    );

    Serial.print("Lampu 5     : ");
    Serial.println(
      lampu5 ? "ON" : "OFF"
    );

    if (activeChamberConfig.operatingMode == MODE_AUTO) {
      Serial.println();
      Serial.println(
        "---------- EVALUATOR AUTO (DRY-RUN) ----------"
      );
      Serial.print("Status Keputusan : ");
      switch (g_latestAutoDecision.status) {
        case AUTO_STATUS_APPLY_CHANGES: Serial.println("APPLY_CHANGES"); break;
        case AUTO_STATUS_NO_OP:         Serial.println("NO_OP"); break;
        case AUTO_STATUS_HOLD:          Serial.println("HOLD (Deadband)"); break;
        case AUTO_STATUS_FAILSAFE_LOW_WATER: Serial.println("FAILSAFE_LOW_WATER"); break;
        case AUTO_STATUS_FAILSAFE_STALE:     Serial.println("FAILSAFE_STALE"); break;
        case AUTO_STATUS_FAILSAFE_INVALID_DATA: Serial.println("FAILSAFE_INVALID_DATA"); break;
        case AUTO_STATUS_FAILSAFE_UNCONFIRMED_CFG: Serial.println("FAILSAFE_UNCONFIRMED_CFG"); break;
        default: Serial.println("FAILSAFE"); break;
      }
      Serial.print("Alasan Evaluasi  : ");
      Serial.println(g_latestAutoDecision.reason);
      Serial.println(
        "----------------------------------------------"
      );
    }

    Serial.println(
      "============================================"
    );
  }
}