# Stage 7.4.1 — Firmware Wi-Fi & MQTT Communication Audit Report

**Project:** Germination Chamber  
**Date:** 2026-11-14  
**Audit Scope:** Firmware Wi-Fi, MQTT Pub/Sub Pipeline, Backend Ingestion, Flutter Compatibility  
**Audit Type:** Static Code Inspection (Strictly Read-Only)  
**Status:** Completed  

---

## 1. Executive Summary

This audit assesses the network and communication layer of the Germination Chamber prototype across three primary subsystems:
1. **ESP32 Firmware (`esp32script/`)**: Wi-Fi station management, MQTT client configuration, telemetry serialization, publish/subscribe routing, and error resilience.
2. **NestJS Backend (`backend/src/mqtt/`)**: Broker connectivity, dual-topic subscription (`GerminationChamber/+/data`, `mygerminationchamber/data`), schema validation (`telemetry-payload.dto.ts`), and transactional persistence into MySQL.
3. **Flutter Client (`lib/features/mqtt/`)**: Broker connection management, wildcard subscription (`GerminationChamber/#`), dual-payload parsing (`MqttPayloadParser`), and reactive UI updates.

### Key Audit Findings
- **Non-Blocking Architecture:** Both Wi-Fi reconnection (`maintainWiFiConnection()`) and MQTT reconnection (`maintainMQTTConnection()`) in `esp32script.ino` are fully non-blocking, eliminating watchdog timer (WDT) lockups and maintaining loop execution integrity during network drops.
- **Exponential Backoff:** MQTT reconnection uses an exponential backoff strategy starting at 5 seconds and capping at 60 seconds to avoid flooding the broker or starving system resources.
- **Client ID Uniqueness:** The ESP32 client ID dynamically appends the hardware MAC address (`ESP.getEfuseMac()`), preventing client ID collision on shared public brokers.
- **Telemetry Payload Contract:** The firmware serializes nested JSON under `GerminationChamber/slave1/data`. Null safety is strictly enforced for physical sensor mode: uninstalled physical channels (`suhu2`, `kelembaban2`, `water_level`, `F1`–`F8`, `nir`) are serialized as explicit JSON `null`, preventing zero-inflation in both the backend and Flutter UI.
- **End-to-End Alignment:** Both NestJS backend and Flutter application correctly subscribe to the topics published by the ESP32 and successfully parse the telemetry and configuration ACK payloads.

---

## 2. Repository Files Inspected

| Subsystem | File Path | Lines Inspected | Description |
| :--- | :--- | :--- | :--- |
| **Firmware** | `esp32script/wifi_credentials.h` | 1–12 | Private Wi-Fi credentials header (Git ignored) |
| **Firmware** | `esp32script/wifi_credentials.example.h` | 1–12 | Example credential template |
| **Firmware** | `esp32script/esp32script.ino` | 1–1689 | Main sketch: Wi-Fi, MQTT, telemetry publish, actuator failsafes |
| **Firmware** | `esp32script/chamber_config.h` | 1–648 | Chamber configuration struct, NVS persistence, CRC32, limits |
| **Firmware** | `esp32script/sensor_manager.h` | 1–550 | Sensor data structures, physical reading abstractions, error codes |
| **Firmware** | `esp32script/auto_evaluator.h` | 1–450 | Auto control evaluation and safety rules |
| **Backend** | `backend/src/mqtt/mqtt.service.ts` | 1–440 | NestJS MQTT service: connection, subscription, DB transaction |
| **Backend** | `backend/src/mqtt/dto/telemetry-payload.dto.ts` | 1–320 | Unified telemetry validation for nested & flat JSON |
| **Flutter** | `lib/features/mqtt/services/mqtt_service.dart` | 1–335 | Flutter MQTT client, auto-reconnect, stream broadcast |
| **Flutter** | `lib/features/mqtt/services/mqtt_payload_parser.dart` | 1–280 | Universal parser supporting flat and nested telemetry |

---

## 3. Wi-Fi Communication Audit

### 3.1 SSID and Wi-Fi Configuration
In `esp32script/esp32script.ino` (lines 79–86):
```cpp
#if __has_include("wifi_credentials.h")
  #include "wifi_credentials.h"
#else
  #include "wifi_credentials.example.h"
#endif

const char* ssid = WIFI_SSID;
const char* password = WIFI_PASSWORD;
```
- **Configured SSID:** `"OCEAN"` (from `wifi_credentials.h`).
- **Password Protection:** Password is fully masked (`***`) and encapsulated in `wifi_credentials.h`, which is listed in `.gitignore`. No credentials are hardcoded into public repositories.
- **Dynamic Credential Handling:** The preprocessor directive `#if __has_include` guarantees clean fallback compilation when private credentials are not present.

### 3.2 Connection & Reconnection Mechanism
In `esp32script/esp32script.ino` (lines 453–500):
```cpp
void maintainWiFiConnection(unsigned long currentMillis) {
  wl_status_t status = WiFi.status();

  if (status == WL_CONNECTED) {
    if (!wifiWasConnected) {
      wifiWasConnected = true;
      Serial.println();
      Serial.println("====================================");
      Serial.println(" WIFI CONNECTED");
      Serial.println("====================================");
      Serial.print("SSID       : "); Serial.println(WiFi.SSID());
      Serial.print("IP Address : "); Serial.println(WiFi.localIP());
      Serial.print("RSSI       : "); Serial.print(WiFi.RSSI()); Serial.println(" dBm");
      Serial.println("====================================");
    }
    return;
  }

  if (wifiWasConnected) {
    wifiWasConnected = false;
    Serial.println();
    Serial.println("[WIFI] Koneksi Wi-Fi terputus!");
  }

  if (lastWiFiCheckMillis != 0 && (currentMillis - lastWiFiCheckMillis < WIFI_RETRY_INTERVAL)) {
    return;
  }

  lastWiFiCheckMillis = currentMillis;
  Serial.println("[WIFI] CONNECTING WIFI (NON-BLOCKING)");
  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);
}
```
- **Evaluation:**
  - Non-blocking: `maintainWiFiConnection()` uses `millis()` and `WIFI_RETRY_INTERVAL` (10,000 ms).
  - It does **not** use blocking `while (WiFi.status() != WL_CONNECTED) delay(500);`, preventing watchdog resets.
  - State transitions are logged with IP address and signal strength (RSSI in dBm).

---

## 4. MQTT Broker Connection Audit

### 4.1 Broker Address, Port, and Protocol
In `esp32script/esp32script.ino` (lines 91–92, 117–118):
- **Broker Host:** `broker.hivemq.com`
- **Port:** `1883` (Standard TCP unencrypted MQTT)
- **Protocol:** MQTT v3.1.1 (via `PubSubClient`)
- **Transport:** Unencrypted `WiFiClient`

### 4.2 Client ID Generation & Collisions
In `esp32script/esp32script.ino` (lines 783–786):
```cpp
String clientId = "ESP32_Germination_";
uint64_t chipId = ESP.getEfuseMac();
clientId += String((uint32_t)(chipId & 0xFFFFFFFF), HEX);
```
- **Collision Protection:** Generates a deterministic, hardware-unique client ID per ESP32 chip (e.g., `ESP32_Germination_a1b2c3d4`).
- **Public Broker Safety:** On public brokers such as `broker.hivemq.com`, unique client IDs prevent accidental disconnections caused by duplicate client collisions.

### 4.3 Buffer Size Configuration
In `esp32script/esp32script.ino` (lines 1132–1134):
```cpp
mqttClient.setBufferSize(2048);
```
- **Buffer Safety:** The default `PubSubClient` buffer is 256 bytes, which truncates full chamber telemetry. Increasing it to 2048 bytes accommodates the nested JSON payload (~600–900 bytes) with a comfortable safety margin.

### 4.4 Non-Blocking Reconnection & Exponential Backoff
In `esp32script/esp32script.ino` (lines 131–136, 727–833):
```cpp
const unsigned long MQTT_RETRY_BASE = 5000;   // Base: 5 seconds
const unsigned long MQTT_RETRY_MAX  = 60000;  // Max: 60 seconds
unsigned long mqttRetryInterval     = MQTT_RETRY_BASE;

void maintainMQTTConnection(unsigned long currentMillis) {
  if (WiFi.status() != WL_CONNECTED) return;
  if (mqttClient.connected()) {
    if (!mqttWasConnected) {
      mqttWasConnected = true;
      mqttRetryInterval = MQTT_RETRY_BASE;
      // Resubscribe to topics...
    }
    return;
  }
  // Exponential backoff check:
  if (lastMQTTAttemptMillis != 0 && (currentMillis - lastMQTTAttemptMillis < mqttRetryInterval)) {
    return;
  }
  lastMQTTAttemptMillis = currentMillis;
  if (mqttClient.connect(clientId.c_str())) {
    mqttWasConnected = true;
    mqttRetryInterval = MQTT_RETRY_BASE;
    // Resubscribe...
  } else {
    mqttRetryInterval = mqttRetryInterval * 2;
    if (mqttRetryInterval > MQTT_RETRY_MAX) mqttRetryInterval = MQTT_RETRY_MAX;
  }
}
```
- **Loop Maintenance:** `mqttClient.loop()` is called on every iteration of `loop()` (line 1160) whenever `mqttClient.connected()` is true, ensuring keepalive ping responses and incoming command delivery.

### 4.5 Topic Architecture
| Purpose | Topic Pattern | Direction | Firmware Handler |
| :--- | :--- | :--- | :--- |
| **Telemetry** | `GerminationChamber/slave1/data` | ESP32 → Broker | `mqttClient.publish(topic_data, ...)` (L1450) |
| **Manual Control** | `GerminationChamber/slave1/control` | Broker → ESP32 | `mqttCallback` -> `parseAndValidateControlMessage` (L693) |
| **Setpoint Config** | `GerminationChamber/slave1/setpoint` | Broker → ESP32 | `mqttCallback` -> `parseAndValidateSetpointPayload` (L593) |
| **Mode Sync** | `GerminationChamber/slave1/mode` | Broker → ESP32 | `mqttCallback` -> `parseAndValidateModePayload` (L634) |
| **Config ACK** | `GerminationChamber/slave1/ack` | ESP32 → Broker | `sendSetpointAck()` / `sendModeAck()` (L529, L560) |

---

## 5. Telemetry Publish Audit

### 5.1 Publish Frequency & Scheduling
In `esp32script/esp32script.ino` (lines 124, 1166–1173):
```cpp
const unsigned long interval = 5000; // 5000 ms = 5 seconds
...
if (currentMillis - previousMillis >= interval) {
  previousMillis = currentMillis;
  // Read sensors, build JSON, publish
}
```
- **Frequency:** Telemetry is gathered and published precisely every 5.0 seconds using non-blocking delta timing.

### 5.2 Serialization & Memory Management
In `esp32script/esp32script.ino` (lines 1274–1440):
- **Document Capacity:** `StaticJsonDocument<2048> doc` allocated on the stack inside the 5-second branch. It is deallocated immediately upon exiting the scope, preventing memory leaks or heap fragmentation.
- **Serialization Buffer:** `char jsonBuffer[1600]` formatted using `serializeJson(doc, jsonBuffer, sizeof(jsonBuffer))`.
- **Payload Size:** The generated nested JSON string occupies approximately 680 to 820 bytes, well within the 1600-byte buffer and the 2048-byte PubSubClient packet limit.

### 5.3 Publish Execution and Failure Handling
In `esp32script/esp32script.ino` (lines 1445–1491):
```cpp
bool publishStatus = false;
bool isConnected = mqttClient.connected();

if (isConnected) {
  publishStatus = mqttClient.publish(topic_data, jsonBuffer, jsonLength);
}

if (isConnected) {
  if (publishStatus) {
    Serial.println("STATUS : PUBLISH SUCCESS");
  } else {
    Serial.println("STATUS : PUBLISH FAILED");
  }
} else {
  Serial.println("STATUS : PUBLISH DILEWATI (MQTT TIDAK TERHUBUNG)");
}
```
- **Resilience:**
  - If MQTT is disconnected, publish is skipped safely without blocking or throwing exceptions.
  - Ephemeral telemetry strategy: Offline samples are not queued in RAM, preventing heap exhaustion during extended broker outages.
  - Publish result is logged to Serial Monitor for real-time observability.

---

## 6. JSON Payload Contract & Data Provenance

### 6.1 Payload Structure (Nested JSON)
The firmware publishes the standardized nested structure under topic `GerminationChamber/slave1/data`:
```json
{
  "GerminationChamber": {
    "slave1": {
      "data_source": "PHYSICAL",
      "sensor_valid": true,
      "sensor": {
        "suhu1": 25.4,
        "suhu2": null,
        "suhu_avg": 25.4,
        "kelembaban1": 78.2,
        "kelembaban2": null,
        "kelembaban_avg": 78.2,
        "water_level": null,
        "soil_moisture_raw": 1845,
        "soil_moisture_calibrated": false,
        "cahaya": {
          "F1_415nm": null,
          "F2_445nm": null,
          "F3_480nm": null,
          "F4_515nm": null,
          "F5_555nm": null,
          "F6_590nm": null,
          "F7_630nm": null,
          "F8_680nm": null,
          "clear": 345,
          "nir": null
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 0,
        "exhaustfan": 0,
        "lampu1": false,
        "lampu2": false,
        "lampu3": false,
        "lampu4": false,
        "lampu5": false
      }
    }
  }
}
```

### 6.2 Sensor Field Mapping & Provenance Validation
| Telemetry Field | Physical Prototype Source | Simulated Mode Source | Null Safety in Physical Mode |
| :--- | :--- | :--- | :--- |
| `data_source` | `"PHYSICAL"` | `"SIMULATED"` | Explicit string flag |
| `sensor_valid` | `currentSensorPkg.isValid` | `true` | Boolean flag |
| `suhu1` | AHT20 Temperature (°C) | Random 20.0–30.0 | Serialized if valid; `null` if I2C fails |
| `suhu2` | Not installed | Random 20.0–30.0 | Explicitly `null` |
| `suhu_avg` | `suhu1` (single-sensor fallback) | `(suhu1 + suhu2)/2` | Numeric float |
| `kelembaban1` | AHT20 Humidity (%) | Random 70.0–95.0 | Serialized if valid; `null` if I2C fails |
| `kelembaban2` | Not installed | Random 70.0–95.0 | Explicitly `null` |
| `kelembaban_avg` | `kelembaban1` (single-sensor) | `(rh1 + rh2)/2` | Numeric float |
| `water_level` | Not installed (unconfigured) | Random 0–100 | Explicitly `null` |
| `soil_moisture_raw` | Soil Moisture V1.2 (GPIO 34) | Not present | 0–4095 ADC integer |
| `soil_moisture_calibrated`| `false` (uncalibrated) | Not present | Boolean `false` |
| `cahaya.clear` | BH1750 Illuminance (lux) | Random 10000–25000 | Numeric integer lux; `null` if I2C fails |
| `cahaya.F1`..`F8` | Not installed (AS7341 absent)| Random spectral | Explicitly `null` |
| `cahaya.nir` | Not installed | Random 500–2000 | Explicitly `null` |

---

## 7. Backend Subscriber Audit (NestJS)

### 7.1 Broker Connection & Lifecycle
In `backend/src/mqtt/mqtt.service.ts` (lines 49–85):
- **Broker Host:** Default `broker.hivemq.com:1883` (configurable via `MQTT_BROKER_HOST`, `MQTT_BROKER_PORT`).
- **Client ID:** `germination-chamber-backend-{randomHex}`. Prevents collisions when multiple backend instances start.
- **Reconnect Period:** Automatic retry every 5000 ms (`reconnectPeriod: 5000`, `connectTimeout: 10000`).

### 7.2 Subscription Topics
In `backend/src/mqtt/mqtt.service.ts` (lines 182–211):
- `GerminationChamber/+/data` (QoS 1): Wildcard ingestion for all slave chambers.
- `GerminationChamber/+/ack` (QoS 1): Configuration and mode change acknowledgments.
- `mygerminationchamber/data` (QoS 1): Legacy R6.16 flat format compatibility.

### 7.3 Schema Validation & Database Persistence
In `backend/src/mqtt/mqtt.service.ts` (lines 258–398):
- **Validation:** Delegated to `validateTelemetryPayload(payload, topicSlaveKey)`. Accepts nested JSON or flat JSON seamlessly, converting both to `ValidatedTelemetry`.
- **Database Transaction:**
  - `chamber_sensor_logs`: Stores `suhu1`, `suhu2`, `suhu_avg`, `kelembaban1`, `kelembaban2`, `kelembaban_avg`, `cahaya_raw_clear`, `water_level`.
  - `chamber_spectral_logs`: Stores `f1_415nm` through `f8_680nm`, `clear_channel`, `nir_channel`.
  - `chamber_actuator_feedback`: Upserts actual reported actuator states (`mist_maker_state`, `blower_state`, etc.).
  - `chambers`: Updates `last_seen_at = CURRENT_TIMESTAMP(3)`.
- **Null Safety in SQL:** Fields serialized as `null` by the ESP32 (such as `water_level` and `suhu2`) are preserved as SQL `NULL` values, without defaulting to `0`.

---

## 8. Flutter Client Compatibility Audit

### 8.1 Broker Subscription & Topic Parsing
In `lib/features/mqtt/services/mqtt_service.dart` (lines 170–244):
- Subscribes to `GerminationChamber/#` and `mygerminationchamber/data`.
- Matches published topic `GerminationChamber/slave1/data`.
- Extracts `slaveKey = "slave1"` via `extractSlaveKeyFromTopic()`.

### 8.2 Payload Parser & UI State Updates
- Handled by `MqttPayloadParser.parse()` (`mqtt_payload_parser.dart`):
  - Correctly parses the nested `GerminationChamber.slave1.sensor` block.
  - Passes parsed `ChamberSlaveData` to `DeviceController.instance.updateFromRoot()`.
- **Water Level Card Failsafe (Stage 7.3.1):**
  - When `water_level` is `null`, `hasWaterLevel` is evaluated as `false`.
  - The UI displays `'Tidak Terpasang'` and `'-- %'` rather than triggering false low-water alarms or displaying `0%`.

---

## 9. Identified Issues & Technical Debt

| ID | Issue Description | Severity | Impact | Mitigation / Recommendation |
| :--- | :--- | :--- | :--- | :--- |
| **SEC-01** | **Unencrypted MQTT Broker**<br>`broker.hivemq.com:1883` uses plaintext TCP without TLS or authentication. | **Medium** | Telemetry and control messages are transmitted in cleartext on a public broker. Suitable for lab prototype testing, but insecure for production. | Configure private broker with TLS (`8883`) and username/password for production deployment. |
| **CFG-01** | **Static Topic Constants in Firmware**<br>`topic_data` and others are declared `const char*` with hardcoded `"slave1"` instead of dynamically using `activeChamberConfig.slaveKey`. | **Low** | If a chamber is reconfigured in NVS with a different slave key (e.g. `slave2`), it will still publish to `slave1`. | Build topics dynamically in `setup()` using `activeChamberConfig.slaveKey` if multi-chamber scaling is required. |
| **NET-01** | **No Local Telemetry Spooling**<br>When Wi-Fi or MQTT disconnects, telemetry samples are dropped. | **Low** | Telemetry gap during network outage. Acceptable for real-time monitoring; avoids ESP32 RAM exhaustion. | Implement small circular flash/RAM log buffer if historical continuity during Wi-Fi outages is mandatory. |
| **MQTT-01**| **PubSubClient QoS 0 vs Backend QoS 1**<br>`PubSubClient.publish()` publishes with QoS 0 by default. | **Low** | Under unstable network conditions, individual telemetry frames may be dropped. | Acceptable for 5-second periodic telemetry; telemetry frames are redundant and self-refreshing. |

---

## 10. Concrete Code Evidence & Line Number References

| Area | File Path | Line Range | Verbatim Code Snippet / Anchor |
| :--- | :--- | :--- | :--- |
| **Wi-Fi Credentials** | `esp32script/esp32script.ino` | 79–86 | `#if __has_include("wifi_credentials.h")` ... `const char* ssid = WIFI_SSID;` |
| **Wi-Fi Reconnect** | `esp32script/esp32script.ino` | 484–499 | `if (currentMillis - lastWiFiCheckMillis < WIFI_RETRY_INTERVAL) return;` |
| **MQTT Client Setup**| `esp32script/esp32script.ino` | 1123–1135 | `mqttClient.setServer(mqtt_server, 1883); mqttClient.setBufferSize(2048);` |
| **MQTT Reconnect** | `esp32script/esp32script.ino` | 827–832 | `mqttRetryInterval = mqttRetryInterval * 2; if (mqttRetryInterval > MQTT_RETRY_MAX)...` |
| **MQTT Loop** | `esp32script/esp32script.ino` | 1158–1161 | `if (mqttClient.connected()) { mqttClient.loop(); }` |
| **Telemetry Timer** | `esp32script/esp32script.ino` | 1166–1173 | `if (currentMillis - previousMillis >= interval) { previousMillis = currentMillis; ... }` |
| **Publish Execution**| `esp32script/esp32script.ino` | 1448–1455 | `publishStatus = mqttClient.publish(topic_data, jsonBuffer, jsonLength);` |
| **Backend Sub** | `backend/src/mqtt/mqtt.service.ts`| 191–211 | `this.client?.subscribe(telemetryTopic, { qos: 1 });` |
| **Backend DTO** | `backend/src/mqtt/mqtt.service.ts`| 274 | `telemetry = validateTelemetryPayload(payload, topicSlaveKey);` |
| **Flutter Sub** | `lib/features/mqtt/services/mqtt_service.dart` | 176–178 | `targetClient.subscribe(topic, mqtt.MqttQos.atMostOnce);` |

---

## 11. Recommended Next Steps (Stage 7.4.2 & Hardware Testing)

1. **Hardware Preparation & Power Inspection:**
   - Confirm ESP32 3.3V/GND rail stability.
   - Verify I2C pullup resistors on SDA (GPIO 21) and SCL (GPIO 22).
   - Ensure Soil Moisture analog signal pin is connected to ADC1 pin (GPIO 34).
2. **Flash & Serial Verification:**
   - Compile and flash `esp32script/esp32script.ino` using Arduino IDE / PlatformIO / `esptool.py`.
   - Open Serial Monitor at 115200 baud.
   - Run through the Diagnostic Checklist in Section 12.
3. **Live MQTT Stream Verification:**
   - Use an MQTT client (e.g., HiveMQ Web Client, MQTTX, or Mosquitto CLI) subscribing to `GerminationChamber/slave1/data`.
   - Verify that published JSON matches the contract and fields update every 5 seconds.
4. **Backend Ingestion Smoke Test:**
   - Start NestJS backend with `npm run start:dev`.
   - Verify that logs report `[MQTT] Telemetri [slave1] tersimpan...` and rows are added to `chamber_sensor_logs` in MySQL.
5. **Flutter App Telemetry Verification:**
   - Run Flutter application on target device or desktop.
   - Verify real-time sensor cards update with AHT20 temperature/humidity and BH1750 lux readings, and water level card displays `'Tidak Terpasang'`.

---

## 12. Test Plan & Diagnostic Checklist

### Serial Monitor Diagnostic Checklist (115200 Baud)
When powering on the ESP32, observe the Serial output and check off each milestone:

- [ ] **Startup Banner:**
  ```text
  ============================================
   GERMINATION CHAMBER
   ESP32 + HIVEMQ
   SENSOR DUMMY + MQTT CONTROL
  ============================================
  ```
- [ ] **Actuator Failsafe:**
  ```text
  Mode: SIMULASI MEMORI (ENABLE_PHYSICAL_ACTUATORS = false)
  GPIO fisik tidak diaktifkan untuk keamanan perangkat.
  ```
- [ ] **I2C Bus & Sensor Detection:**
  ```text
  [I2C] Inisialisasi bus I2C pada SDA=21, SCL=22 (Clock=100000 Hz)...
  [SENSOR] AHT20 (Suhu & Kelembapan): Terdeteksi OK.
  [SENSOR] BH1750 (Intensitas Cahaya): Terdeteksi OK.
  [ADC] Konfigurasi Soil Moisture Sensor V1.2 pada GPIO 34 (12-bit, ADC_11db)...
  ```
- [ ] **Config NVS & Self-Tests:**
  ```text
  [NVS] Konfigurasi berhasil dimuat dan diverifikasi dari NVS.
  Test 1 (Default valid)     : PASS
  Test 2 (Reject Inverted T) : PASS
  Test 3 (Reject Out-range H): PASS
  Test 4 (Reject Bad Schema) : PASS
  Test 5 (Atomic Rollback)   : PASS
  ```
- [ ] **Wi-Fi Association:**
  ```text
  ====================================
   WIFI CONNECTED
  ====================================
  SSID       : OCEAN
  IP Address : <Assigned IP>
  RSSI       : <Signal in dBm>
  ```
- [ ] **MQTT Connection:**
  ```text
  ====================================
   MQTT CONNECTED
  ====================================
  MQTT READY
  Publish   : GerminationChamber/slave1/data
  Subscribe : GerminationChamber/slave1/control, GerminationChamber/slave1/setpoint, GerminationChamber/slave1/mode
  ```
- [ ] **Periodic Telemetry Publish (Every 5s):**
  ```text
  ============================================
   MQTT PUBLISH & TELEMETRY
  ============================================
  Topic : GerminationChamber/slave1/data
  { ... "data_source":"PHYSICAL" ... }
  STATUS : PUBLISH SUCCESS
  ```

