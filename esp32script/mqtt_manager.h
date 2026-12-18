#ifndef MQTT_MANAGER_H
#define MQTT_MANAGER_H

#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include "chamber_config.h"

// =====================================================
// FORWARD DECLARATIONS KONFIGURASI DARI FILE UTAMA (.INO)
// =====================================================
extern const char* const WIFI_SSID;
extern const char* const WIFI_PASSWORD;
extern const char* const MQTT_BROKER;
extern const int         MQTT_PORT;
extern const char* const MQTT_USERNAME;
extern const char* const MQTT_PASSWORD;
extern const char* const TOPIC_TELEMETRY;
extern const char* const TOPIC_CONTROL;
extern const char* const TOPIC_SETPOINT;
extern const char* const TOPIC_MODE;
extern const char* const TOPIC_ACK;
extern const unsigned long WIFI_TIMEOUT_MS;
extern const unsigned long WIFI_RETRY_MS;
extern const unsigned long MQTT_RETRY_BASE_MS;
extern const unsigned long MQTT_RETRY_MAX_MS;

// Forward declarations handler pesan MQTT yang diimplementasikan di esp32script.ino
void handleControlMessage(const String& message);
void handleSetpointMessage(const String& message);
void handleModeMessage(const String& message);

// Klien jaringan (didefinisikan di esp32script.ino)
extern WiFiClient espClient;
extern PubSubClient mqttClient;

// Status & Timer Wi-Fi (Non-blocking)
extern unsigned long g_lastWiFiAttemptMillis;
extern unsigned long g_wifiConnectStartMillis;
extern bool g_wifiWasConnected;
extern bool g_wifiIsConnecting;

// Status & Timer MQTT (Non-blocking dengan Exponential Backoff)
extern unsigned long g_lastMQTTAttemptMillis;
extern unsigned long g_mqttRetryInterval;
extern bool g_mqttWasConnected;

// =====================================================
// HELPER STATUS WI-FI & MQTT
// =====================================================
inline bool isMQTTConnected() {
  return mqttClient.connected();
}

inline const char* getWiFiStatusName(wl_status_t status) {
  switch (status) {
    case WL_IDLE_STATUS:     return "WL_IDLE_STATUS (Menunggu proses)";
    case WL_NO_SSID_AVAIL:   return "WL_NO_SSID_AVAIL (SSID tidak ditemukan / di luar jangkauan)";
    case WL_SCAN_COMPLETED:  return "WL_SCAN_COMPLETED (Pemindaian selesai)";
    case WL_CONNECTED:       return "WL_CONNECTED (Terhubung)";
    case WL_CONNECT_FAILED:  return "WL_CONNECT_FAILED (Autentikasi gagal / Password salah)";
    case WL_CONNECTION_LOST: return "WL_CONNECTION_LOST (Koneksi terputus dari AP)";
    case WL_DISCONNECTED:    return "WL_DISCONNECTED (Terputus / Belum terhubung)";
    default:                 return "WL_UNKNOWN (Status tidak dikenal)";
  }
}

// =====================================================
// PEMELIHARAAN KONEKSI WI-FI (NON-BLOCKING — STAGE 7.4.3)
// =====================================================
inline void maintainWiFiConnection(unsigned long currentMillis) {
  wl_status_t status = WiFi.status();

  // KONDISI 1: Wi-Fi terhubung sukses
  if (status == WL_CONNECTED) {
    if (!g_wifiWasConnected) {
      g_wifiWasConnected = true;
      g_wifiIsConnecting = false;
      Serial.println();
      Serial.println("====================================");
      Serial.println(" WIFI CONNECTED");
      Serial.println("====================================");
      Serial.print("SSID       : ");
      Serial.println(WiFi.SSID());
      Serial.print("IP Address : ");
      Serial.println(WiFi.localIP());
      Serial.print("Gateway    : ");
      Serial.println(WiFi.gatewayIP());
      Serial.print("RSSI       : ");
      Serial.print(WiFi.RSSI());
      Serial.println(" dBm");
      Serial.println("====================================");
    }
    return;
  }

  // KONDISI 2: Transisi dari terhubung menjadi terputus
  if (g_wifiWasConnected) {
    g_wifiWasConnected = false;
    g_wifiIsConnecting = false;
    g_lastWiFiAttemptMillis = currentMillis;
    Serial.println();
    Serial.println("====================================");
    Serial.println(" [WIFI] KONEKSI TERPUTUS!");
    Serial.print(" Status      : ");
    Serial.println(getWiFiStatusName(status));
    Serial.println("====================================");
    WiFi.disconnect(false);
    return;
  }

  // KONDISI 3: Sedang connecting (cegah pemanggilan WiFi.begin() berulang)
  if (g_wifiIsConnecting) {
    if (status == WL_CONNECT_FAILED) {
      Serial.println();
      Serial.println("[WIFI] Gagal terhubung: Autentikasi ditolak / Password salah (WL_CONNECT_FAILED).");
      Serial.printf("[WIFI] Retry dalam %lu detik...\n", WIFI_RETRY_MS / 1000);
      g_wifiIsConnecting = false;
      g_lastWiFiAttemptMillis = currentMillis;
      WiFi.disconnect(false);
      return;
    }

    if (status == WL_NO_SSID_AVAIL) {
      Serial.println();
      Serial.printf("[WIFI] Gagal terhubung: SSID '%s' tidak ditemukan (WL_NO_SSID_AVAIL).\n", WIFI_SSID);
      Serial.printf("[WIFI] Retry dalam %lu detik...\n", WIFI_RETRY_MS / 1000);
      g_wifiIsConnecting = false;
      g_lastWiFiAttemptMillis = currentMillis;
      WiFi.disconnect(false);
      return;
    }

    if (currentMillis - g_wifiConnectStartMillis >= WIFI_TIMEOUT_MS) {
      Serial.println();
      Serial.printf("[WIFI] Timeout koneksi (> %lu s). Membatalkan percobaan aktif.\n", WIFI_TIMEOUT_MS / 1000);
      Serial.print("[WIFI] Status terakhir: ");
      Serial.println(getWiFiStatusName(status));
      Serial.printf("[WIFI] Retry dalam %lu detik...\n", WIFI_RETRY_MS / 1000);
      g_wifiIsConnecting = false;
      g_lastWiFiAttemptMillis = currentMillis;
      WiFi.disconnect(false);
      return;
    }

    return;
  }

  // KONDISI 4: Cooldown sebelum mencoba koneksi baru
  if (g_lastWiFiAttemptMillis != 0 && (currentMillis - g_lastWiFiAttemptMillis < WIFI_RETRY_MS)) {
    return;
  }

  g_lastWiFiAttemptMillis = currentMillis;
  g_wifiConnectStartMillis = currentMillis;
  g_wifiIsConnecting = true;

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CONNECTING WIFI (NON-BLOCKING)");
  Serial.println("====================================");
  Serial.print("SSID       : ");
  Serial.println(WIFI_SSID);
  Serial.print("Timeout    : ");
  Serial.print(WIFI_TIMEOUT_MS / 1000);
  Serial.println(" detik");
  Serial.println("====================================");

  WiFi.disconnect(false);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

// =====================================================
// PENGIRIMAN ACK KE BACKEND (SETPOINT_ACK / MODE_ACK / COMMAND_ACK)
// =====================================================
inline void sendSetpointAck(const char* slaveKey, uint32_t version, bool accepted, bool persistedNvs, const char* errorReason) {
  if (!mqttClient.connected()) {
    Serial.println("[ACK] Gagal mengirim SETPOINT_ACK: MQTT tidak terhubung.");
    return;
  }

  JsonDocument doc;
  doc["slaveKey"] = slaveKey;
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
  bool res = mqttClient.publish(TOPIC_ACK, buf, len);
  if (res) {
    Serial.printf("[SETPOINT_ACK TERKIRIM] Topik: %s, v%u, Accepted: %s\n", TOPIC_ACK, version, accepted ? "true" : "false");
  } else {
    Serial.printf("[SETPOINT_ACK GAGAL] Tidak dapat mempublikasikan ke %s\n", TOPIC_ACK);
  }
}

inline void sendModeAck(
    const char* slaveKey,
    uint32_t version,
    const char* modeStr,
    bool accepted,
    bool persistedNvs,
    const char* errorReason,
    const char* actuatorName = nullptr,
    const char* commandId = nullptr) {
  if (!mqttClient.connected()) {
    Serial.println("[ACK] Gagal mengirim MODE_ACK: MQTT tidak terhubung.");
    return;
  }

  JsonDocument doc;
  doc["slaveKey"] = slaveKey;
  doc["type"] = "MODE_ACK";
  doc["mode"] = modeStr;
  doc["version"] = version;
  if (actuatorName != nullptr && strlen(actuatorName) > 0) {
    doc["actuator"] = actuatorName;
  }
  if (commandId != nullptr && strlen(commandId) > 0) {
    doc["command_id"] = commandId;
  }
  doc["accepted"] = accepted;
  doc["persistedNvs"] = persistedNvs;
#ifdef ENABLE_PHYSICAL_ACTUATORS
  doc["physical_outputs_enabled"] = (bool)ENABLE_PHYSICAL_ACTUATORS;
  doc["dry_run"] = !(bool)ENABLE_PHYSICAL_ACTUATORS;
#endif
  if (!accepted && errorReason != nullptr && strlen(errorReason) > 0) {
    doc["errorReason"] = errorReason;
  }
  doc["timestamp"] = (uint32_t)(millis() / 1000);

  char buf[512];
  size_t len = serializeJson(doc, buf, sizeof(buf));
  bool res = mqttClient.publish(TOPIC_ACK, buf, len);
  if (res) {
    Serial.printf("[MODE_ACK TERKIRIM] Topik: %s, Act: %s, v%u, Mode: %s, Accepted: %s\n",
                  TOPIC_ACK,
                  (actuatorName != nullptr) ? actuatorName : "all",
                  version,
                  modeStr,
                  accepted ? "true" : "false");
  } else {
    Serial.printf("[MODE_ACK GAGAL] Tidak dapat mempublikasikan ke %s\n", TOPIC_ACK);
  }
}

inline void sendCommandAck(const char* slaveKey, const char* commandId, bool accepted, const char* errorReason) {
  if (!mqttClient.connected()) {
    Serial.println("[ACK] Gagal mengirim COMMAND_ACK: MQTT tidak terhubung.");
    return;
  }

  JsonDocument doc;
  doc["slaveKey"] = slaveKey;
  doc["type"] = "COMMAND_ACK";
  doc["command_id"] = (commandId != nullptr) ? commandId : "";
  doc["accepted"] = accepted;
#ifdef ENABLE_PHYSICAL_ACTUATORS
  doc["physical_outputs_enabled"] = (bool)ENABLE_PHYSICAL_ACTUATORS;
  doc["dry_run"] = !(bool)ENABLE_PHYSICAL_ACTUATORS;
#endif
  if (!accepted && errorReason != nullptr && strlen(errorReason) > 0) {
    doc["errorReason"] = errorReason;
  }
  doc["timestamp"] = (uint32_t)(millis() / 1000);

  char buf[384];
  size_t len = serializeJson(doc, buf, sizeof(buf));
  bool res = mqttClient.publish(TOPIC_ACK, buf, len);
  if (res) {
    Serial.printf("[COMMAND_ACK TERKIRIM] Topik: %s, cmd=%s, Accepted: %s\n",
                  TOPIC_ACK, (commandId != nullptr) ? commandId : "", accepted ? "true" : "false");
  } else {
    Serial.printf("[COMMAND_ACK GAGAL] Tidak dapat mempublikasikan ke %s\n", TOPIC_ACK);
  }
}

// =====================================================
// MQTT CALLBACK DISPATCHER
// =====================================================
inline void mqttCallback(char* topic, byte* payload, unsigned int length) {
  Serial.println();
  Serial.println("====================================");
  Serial.println(" MQTT MESSAGE RECEIVED");
  Serial.println("====================================");
  Serial.print("Topic : ");
  Serial.println(topic);

  String message = "";
  message.reserve(length + 1);
  for (unsigned int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  if (strcmp(topic, TOPIC_SETPOINT) == 0) {
    handleSetpointMessage(message);
    return;
  }

  if (strcmp(topic, TOPIC_MODE) == 0) {
    handleModeMessage(message);
    return;
  }

  if (strcmp(topic, TOPIC_CONTROL) == 0) {
    handleControlMessage(message);
    return;
  }

  Serial.println("[MQTT] Pesan diabaikan: topik tidak dikenali.");
}

// =====================================================
// PEMELIHARAAN KONEKSI MQTT (NON-BLOCKING DENGAN BACKOFF)
// =====================================================
inline void maintainMQTTConnection(unsigned long currentMillis) {
  if (WiFi.status() != WL_CONNECTED) {
    if (g_mqttWasConnected) {
      g_mqttWasConnected = false;
    }
    return;
  }

  if (mqttClient.connected()) {
    if (!g_mqttWasConnected) {
      g_mqttWasConnected = true;
      g_mqttRetryInterval = MQTT_RETRY_BASE_MS;
      Serial.println();
      Serial.println("====================================");
      Serial.println(" MQTT CONNECTED");
      Serial.println("====================================");

      mqttClient.subscribe(TOPIC_CONTROL, 1);
      mqttClient.subscribe(TOPIC_SETPOINT, 1);
      mqttClient.subscribe(TOPIC_MODE, 1);

      Serial.println("MQTT READY");
      Serial.print("Publish   : "); Serial.println(TOPIC_TELEMETRY);
      Serial.print("Subscribe : ");
      Serial.print(TOPIC_CONTROL); Serial.print(", ");
      Serial.print(TOPIC_SETPOINT); Serial.print(", ");
      Serial.println(TOPIC_MODE);
      Serial.println("====================================");
    }
    return;
  }

  if (g_mqttWasConnected) {
    g_mqttWasConnected = false;
    Serial.println();
    Serial.println("[MQTT] Koneksi MQTT terputus! Kontrol lokal AUTO/Safety tetap berjalan.");
  }

  if (g_lastMQTTAttemptMillis != 0 && (currentMillis - g_lastMQTTAttemptMillis < g_mqttRetryInterval)) {
    return;
  }

  g_lastMQTTAttemptMillis = currentMillis;

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CONNECTING LOCAL MQTT BROKER (NON-BLOCKING)");
  Serial.println("====================================");

  String clientId = "ESP32_Germination_";
  uint64_t chipId = ESP.getEfuseMac();
  clientId += String((uint32_t)(chipId & 0xFFFFFFFF), HEX);

  Serial.print("Client ID : "); Serial.println(clientId);
  Serial.print("Broker    : "); Serial.println(MQTT_BROKER);
  Serial.print("Port      : "); Serial.println(MQTT_PORT);
  Serial.print("Connecting... ");

  bool connectedNow = false;
  if (MQTT_USERNAME != nullptr && strlen(MQTT_USERNAME) > 0) {
    connectedNow = mqttClient.connect(clientId.c_str(), MQTT_USERNAME, MQTT_PASSWORD);
  } else {
    connectedNow = mqttClient.connect(clientId.c_str());
  }

  if (connectedNow) {
    Serial.println("CONNECTED");
    g_mqttWasConnected = true;
    g_mqttRetryInterval = MQTT_RETRY_BASE_MS;

    mqttClient.subscribe(TOPIC_CONTROL, 1);
    mqttClient.subscribe(TOPIC_SETPOINT, 1);
    mqttClient.subscribe(TOPIC_MODE, 1);

    Serial.println("MQTT READY");
    Serial.print("Publish   : "); Serial.println(TOPIC_TELEMETRY);
    Serial.print("Subscribe : ");
    Serial.print(TOPIC_CONTROL); Serial.print(", ");
    Serial.print(TOPIC_SETPOINT); Serial.print(", ");
    Serial.println(TOPIC_MODE);
    Serial.println("====================================");
  } else {
    Serial.println("FAILED");
    Serial.print("MQTT State   : "); Serial.println(mqttClient.state());
    Serial.print("Next retry in: "); Serial.print(g_mqttRetryInterval / 1000); Serial.println(" s");

    g_mqttRetryInterval = g_mqttRetryInterval * 2;
    if (g_mqttRetryInterval > MQTT_RETRY_MAX_MS) {
      g_mqttRetryInterval = MQTT_RETRY_MAX_MS;
    }
  }
}

// =====================================================
// SETUP & LOOP MQTT UTILITIES
// =====================================================
inline void setupWiFiAndMQTT() {
  mqttClient.setServer(MQTT_BROKER, MQTT_PORT);
  mqttClient.setCallback(mqttCallback);
  mqttClient.setBufferSize(2048);

  maintainWiFiConnection(millis());
}

inline void runMQTTLoop() {
  if (mqttClient.connected()) {
    mqttClient.loop();
  }
}

inline bool publishTelemetry(const char* jsonBuffer, size_t jsonLength) {
  if (!mqttClient.connected()) {
    return false;
  }
  return mqttClient.publish(TOPIC_TELEMETRY, jsonBuffer, jsonLength);
}

#endif // MQTT_MANAGER_H
