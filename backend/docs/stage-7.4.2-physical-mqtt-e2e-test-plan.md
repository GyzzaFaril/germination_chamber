# Stage 7.4.2 — Physical MQTT End-to-End Verification Plan

**Project:** Germination Chamber  
**Date:** 2026-11-14  
**Scope:** Preparation and Verification Plan for ESP32 Physical Telemetry → HiveMQ Broker → NestJS Backend → MySQL Database → Flutter Application  
**Status:** Verification Plan & Pre-Flight Audit Completed (Awaiting Physical Hardware Execution)  

---

## 1. Executive Summary & Purpose

This document establishes the test plan, runtime verification steps, expected log traces, database validation queries, and failure recovery protocols for **Stage 7.4.2 — Physical MQTT End-to-End Verification**.

The primary objective is to validate the complete data pipeline:
$$\text{ESP32 (Physical Sensors)} \xrightarrow{\text{MQTT}} \text{HiveMQ Broker} \xrightarrow{\text{MQTT}} \begin{cases} \text{NestJS Backend} \xrightarrow{\text{SQL}} \text{MySQL DB} \\ \text{Flutter Client} \xrightarrow{\text{Parser}} \text{Reactive UI} \end{cases}$$

> [!IMPORTANT]
> **Safety & Integrity Notice:**  
> - Firmware remains in **PHYSICAL** sensor mode (`DEFAULT_SENSOR_MODE = SENSOR_SOURCE_PHYSICAL`).
> - Actuator outputs remain strictly disabled (`ENABLE_PHYSICAL_ACTUATORS = false`). No physical relays or motors are energized.
> - Database schema, MQTT topics, and payload contracts are unmodified.
> - Hardware test success is **NOT** claimed in this document; actual success requires physical device execution and recorded live serial/terminal output.

---

## 2. Code-Level Verification (Pre-Flight Audit)

The following parameters and compatibility behaviors have been strictly verified through source code inspection:

### 2.1 Firmware Physical Sensor Mode Configuration
- **File:** `esp32script/esp32script.ino` (lines 14–15)
  - `DEFAULT_SENSOR_MODE` is defined as `SENSOR_SOURCE_PHYSICAL`.
  - Global mode variable `g_sensorSourceMode = DEFAULT_SENSOR_MODE;`.
  - In `loop()` (lines 1204–1213), the firmware calls `readPhysicalSensorsSafely()` to read:
    - **AHT20** on I2C (GPIO 21 SDA, GPIO 22 SCL, addr `0x38`) for Temperature (`suhu1`) and Humidity (`kelembaban1`).
    - **BH1750** on I2C (addr `0x23`) for Illuminance (`cahaya.clear` in lux).
    - **Soil Moisture Sensor V1.2** on ADC1 (GPIO 34) for `soil_moisture_raw`.

### 2.2 Actuator Hardware Failsafe
- **File:** `esp32script/esp32script.ino` (lines 150, 201–206, 402–406)
  - `ENABLE_PHYSICAL_ACTUATORS` is set to `false`.
  - `setupSafeActuatorPins()` logs `Mode: SIMULASI MEMORI (ENABLE_PHYSICAL_ACTUATORS = false)` and skips initializing GPIO pins.
  - `applyPhysicalOutputs()` performs a safe early return without writing to any GPIO pin.
  - All actuator pin constants (`PIN_MIST_MAKER`, `PIN_BLOWER`, etc.) remain `-1`.

### 2.3 Topic Compatibility & Alignment
| System Entity | Topic Name / Pattern | QoS | Role | Verified Source |
| :--- | :--- | :--- | :--- | :--- |
| **ESP32 Firmware** | `GerminationChamber/slave1/data` | 0 | Publisher | `esp32script.ino#L95-L96, L1450` |
| **NestJS Backend** | `GerminationChamber/+/data` | 1 | Subscriber | `mqtt.service.ts#L184, L191` |
| **NestJS Backend** | `mygerminationchamber/data` | 1 | Subscriber | `mqtt.service.ts#L188, L205` |
| **Flutter App** | `GerminationChamber/#` | 0 | Subscriber | `mqtt_config.dart#L5-L8, mqtt_service.dart#L176` |
| **Flutter App** | `mygerminationchamber/data` | 0 | Subscriber | `mqtt_config.dart#L7, mqtt_service.dart#L176` |

- The wildcard `+` in `GerminationChamber/+/data` matches `GerminationChamber/slave1/data`.
- The regex in NestJS `mqtt.service.ts` (`/^GerminationChamber\/(slave[1-9]\d*)\/data$/`) matches and extracts `slaveKey = "slave1"`.
- Flutter `extractSlaveKeyFromTopic()` matches and extracts `slave1`.

### 2.4 Payload Null-Safety & Schema Compatibility
In physical mode, uninstalled physical sensors (`suhu2`, `kelembaban2`, `water_level`, `F1_415nm`–`F8_680nm`, `nir`) are serialized as explicit JSON `null`:
- **DTO Validation:** `backend/src/mqtt/dto/telemetry-payload.dto.ts` parses these via `parseStrictDouble(..., false)` and `parseStrictNonNegativeInt(..., false)`. It cleanly accepts `null` without throwing errors.
- **Average Calculation:** `computeAverage()` in the DTO checks whether `val2` is `null`. When `val2 == null`, it uses `val1` (`suhu1` / `kelembaban1`) as the average.
- **Database Schema:** `backend/src/database/migrations/001_initial_schema.sql` defines:
  - `chamber_sensor_logs`: `suhu2 DECIMAL(4,1) NULL`, `kelembaban2 DECIMAL(4,1) NULL`, `water_level TINYINT UNSIGNED NULL`.
  - `chamber_spectral_logs`: `f1_415nm` through `f8_680nm` are all `INT UNSIGNED NULL`.
  - Values are inserted as native SQL `NULL`.
- **Flutter UI Null-Safety:** Stage 7.3.1 fix in `water_level_telemetry.dart` and `water_level_card.dart` handles `water_level == null` by setting `hasWaterLevel = false`, displaying `'Tidak Terpasang'` and `'-- %'` without false alarms.

---

## 3. Environment & Execution Setup

### 3.1 Backend Setup (NestJS)
1. **Verify Environment Variables (`backend/.env`):**
   ```env
   PORT=3000
   DB_HOST=127.0.0.1
   DB_PORT=3306
   DB_USERNAME=root
   DB_PASSWORD=12347890
   DB_DATABASE=germination_chamber

   MQTT_BROKER_HOST=broker.hivemq.com
   MQTT_BROKER_PORT=1883
   MQTT_BROKER_PROTOCOL=mqtt
   MQTT_CLIENT_ID=germination-chamber-backend
   MQTT_TOPIC_TELEMETRY=GerminationChamber/+/data
   MQTT_ENABLED=true
   ```
2. **Ensure MySQL Service is Running:**
   ```powershell
   Get-Service -Name MySQL* # Or verify via XAMPP / Docker / Services
   ```
3. **Ensure Database & Seed Exist:**
   Verify that `slave1` is registered and active in `chambers`:
   ```sql
   SELECT slave_key, display_name, is_active FROM chambers WHERE slave_key = 'slave1';
   ```
   *(If not present, execute migration `001_initial_schema.sql`)*.
4. **Start NestJS in Development Mode:**
   ```powershell
   cd "c:\Test flutter\germination_chamber\backend"
   npm run start:dev
   ```

### 3.2 Flutter Application Setup
1. **Verify Connected Devices:**
   ```powershell
   flutter devices
   ```
2. **Start Flutter Application:**
   ```powershell
   cd "c:\Test flutter\germination_chamber"
   flutter run -d windows
   ```
   *(Or target `chrome` / connected Android device).*

### 3.3 ESP32 Firmware Flashing & Serial Monitor
1. **Compilation & Flashing:**
   - Open `esp32script/esp32script.ino` in Arduino IDE or VS Code with ESP32 board support.
   - Target Board: ESP32 Dev Module (Upload Speed: 921600 or 115200, CPU Frequency: 240MHz).
   - Ensure required libraries are present: `PubSubClient`, `ArduinoJson`, `Adafruit AHTX0`, `BH1750`.
   - Flash the firmware via USB.
2. **Open Serial Monitor:**
   - Port: Connected ESP32 COM port (e.g. `COM3` / `COM4`).
   - Baud Rate: **115200**.

---

## 4. Manual Hardware Verification Checklist

Execute these checks step-by-step when powering up the physical hardware:

### Phase A: Pre-Power-On Hardware Safety Checks
- [ ] **I2C Bus Wiring:**
  - ESP32 GPIO 21 connected to SDA of AHT20 and BH1750.
  - ESP32 GPIO 22 connected to SCL of AHT20 and BH1750.
  - VCC connected to 3.3V, GND common.
- [ ] **Soil Moisture Sensor Wiring:**
  - Analog Out (AOUT) connected to ESP32 GPIO 34 (ADC1 input-only).
  - VCC connected to 3.3V, GND common.
- [ ] **Actuators Verification:**
  - Relay modules and MOSFET PWM fan drivers remain disconnected or unpowered.
- [ ] **Wi-Fi Coverage:**
  - 2.4 GHz Wi-Fi Access Point `"OCEAN"` is active and reachable.

### Phase B: ESP32 Bootup & Sensor Initialization Check
- [ ] Observe initial boot messages:
  - Startup banner displays.
  - Failsafe message: `Mode: SIMULASI MEMORI (ENABLE_PHYSICAL_ACTUATORS = false)`.
  - I2C bus initialized at 100 kHz.
  - `[SENSOR] AHT20 (Suhu & Kelembapan): Terdeteksi OK.`
  - `[SENSOR] BH1750 (Intensitas Cahaya): Terdeteksi OK.`
  - `[ADC] Konfigurasi Soil Moisture Sensor V1.2 pada GPIO 34 (12-bit, ADC_11db)...`
  - Self-tests (1 to 5) all report `PASS`.

### Phase C: Network & MQTT Connection Check
- [ ] Wi-Fi association:
  - `WIFI CONNECTED` message logged with SSID, valid IP address, and RSSI dBm.
- [ ] HiveMQ Broker connection:
  - `CONNECTING HIVEMQ (NON-BLOCKING)` with Client ID `ESP32_Germination_<chipId>`.
  - `MQTT CONNECTED` and `MQTT READY`.
  - Subscriptions confirmed: `GerminationChamber/slave1/control`, `setpoint`, `mode`.

### Phase D: Telemetry Publish & End-to-End Pipeline Check
- [ ] ESP32 publishes payload every 5 seconds with `STATUS : PUBLISH SUCCESS`.
- [ ] NestJS terminal logs incoming message and database transaction success.
- [ ] MySQL tables record new rows every 5 seconds.
- [ ] Flutter UI updates real-time sensor values and displays `'Tidak Terpasang'` for water level.

---

## 5. Trace Log Specifications

During the test run, verify that the following logs appear in their respective terminals:

### 5.1 ESP32 Serial Monitor Trace (115200 Baud)
```text
============================================
 GERMINATION CHAMBER
 ESP32 + HIVEMQ
 SENSOR DUMMY + MQTT CONTROL
============================================

====================================
 INISIALISASI STATUS AKTUATOR
====================================
Mode: SIMULASI MEMORI (ENABLE_PHYSICAL_ACTUATORS = false)
GPIO fisik tidak diaktifkan untuk keamanan perangkat.
====================================
[I2C] Inisialisasi bus I2C pada SDA=21, SCL=22 (Clock=100000 Hz)...
[SENSOR] AHT20 (Suhu & Kelembapan): Terdeteksi OK.
[SENSOR] BH1750 (Intensitas Cahaya): Terdeteksi OK.
[ADC] Konfigurasi Soil Moisture Sensor V1.2 pada GPIO 34 (12-bit, ADC_11db)...
[NVS] Konfigurasi berhasil dimuat dan diverifikasi dari NVS.
...
====================================
 WIFI CONNECTED
====================================
SSID       : OCEAN
IP Address : 192.168.1.xxx
RSSI       : -55 dBm
====================================

====================================
 CONNECTING HIVEMQ (NON-BLOCKING)
====================================
Client ID : ESP32_Germination_xxxxxxxx
Broker    : broker.hivemq.com
Port      : 1883
Connecting... CONNECTED
MQTT READY
Publish   : GerminationChamber/slave1/data
Subscribe : GerminationChamber/slave1/control, GerminationChamber/slave1/setpoint, GerminationChamber/slave1/mode
====================================

============================================
 MQTT PUBLISH & TELEMETRY
============================================
Topic : GerminationChamber/slave1/data

{"GerminationChamber":{"slave1":{"data_source":"PHYSICAL","sensor_valid":true,"sensor":{"suhu1":26.8,"suhu2":null,"suhu_avg":26.8,"kelembaban1":74.5,"kelembaban2":null,"kelembaban_avg":74.5,"water_level":null,"soil_moisture_raw":1920,"soil_moisture_calibrated":false,"cahaya":{"F1_415nm":null,"F2_445nm":null,"F3_480nm":null,"F4_515nm":null,"F5_555nm":null,"F6_590nm":null,"F7_630nm":null,"F8_680nm":null,"clear":420,"nir":null}},"aktuator":{"mist_maker":false,"blower":false,"intakefan":0,"exhaustfan":0,"lampu1":false,"lampu2":false,"lampu3":false,"lampu4":false,"lampu5":false}}}}

STATUS : PUBLISH SUCCESS
```

### 5.2 NestJS Backend Terminal Trace
```text
[Nest] LOG [MqttService] Menghubungkan ke MQTT Broker [mqtt://broker.hivemq.com:1883] dengan Client ID: germination-chamber-backend-xxxxxx
[Nest] LOG [MqttService] Terhubung ke broker MQTT. Mendaftar langganan: GerminationChamber/+/data, GerminationChamber/+/ack, mygerminationchamber/data
[Nest] LOG [MqttService] Berhasil subscribe ke topik telemetri: 'GerminationChamber/+/data'
...
[Nest] LOG [MqttService] [MQTT] Telemetri [slave1] tersimpan: T_avg=26.8°C, RH_avg=74.5%, Clear=420, Water=-%
```

### 5.3 Flutter Application Console / UI Trace
```text
[MQTT] connecting: host=broker.hivemq.com, port=1883, clientId=flutter_gc_..., topics=GerminationChamber/#, mygerminationchamber/data
[MQTT] connected: clientId=flutter_gc_...
[MQTT] subscribed: topic=GerminationChamber/#
[MQTT] message received: topic=GerminationChamber/slave1/data
```
- **UI Screen Check:**
  - Card Suhu: `26.8 °C`.
  - Card Kelembapan: `74.5 %`.
  - Card Intensitas Cahaya: `420 lux`.
  - Card Water Level: `'Tidak Terpasang'` (status neutral/abu-abu, level `'-- %'`).

---

## 6. Database Verification Queries (MySQL)

After publishing at least 3 telemetry frames from the ESP32, run these SQL queries to verify persistence:

### 6.1 Verify `chamber_sensor_logs`
```sql
SELECT 
  id,
  slave_key,
  suhu1,
  suhu2,
  suhu_avg,
  kelembaban1,
  kelembaban2,
  kelembaban_avg,
  cahaya_raw_clear,
  water_level,
  recorded_at
FROM chamber_sensor_logs
WHERE slave_key = 'slave1'
ORDER BY recorded_at DESC
LIMIT 5;
```
**Expected Result:**
- `suhu1` and `kelembaban1` contain numeric floats matching AHT20 physical readings.
- `suhu2` is `NULL`.
- `suhu_avg` equals `suhu1`.
- `kelembaban2` is `NULL`.
- `kelembaban_avg` equals `kelembaban1`.
- `cahaya_raw_clear` contains the BH1750 lux integer (e.g. `420`).
- `water_level` is `NULL`.
- `recorded_at` reflects timestamps within the last minute.

### 6.2 Verify `chamber_spectral_logs`
```sql
SELECT 
  id,
  slave_key,
  f1_415nm,
  f2_445nm,
  clear_channel,
  nir_channel,
  recorded_at
FROM chamber_spectral_logs
WHERE slave_key = 'slave1'
ORDER BY recorded_at DESC
LIMIT 5;
```
**Expected Result:**
- `f1_415nm` through `f8_680nm` and `nir_channel` are all `NULL`.
- `clear_channel` contains the BH1750 clear value (e.g. `420`).

### 6.3 Verify Chamber Online Pulse (`chambers`)
```sql
SELECT 
  slave_key,
  display_name,
  is_active,
  last_seen_at,
  TIMESTAMPDIFF(SECOND, last_seen_at, NOW()) AS seconds_ago
FROM chambers
WHERE slave_key = 'slave1';
```
**Expected Result:**
- `last_seen_at` is updated within the last 5–10 seconds (`seconds_ago <= 10`).

---

## 7. Risks with Public HiveMQ Broker & Mitigation

| Risk | Description | Severity | Impact | Mitigation Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **R-01: Message Spoofing & Injection** | `broker.hivemq.com` is public. Anyone can publish arbitrary JSON to `GerminationChamber/slave1/data` or `control`. | **High** | Corrupted database telemetry or unwanted actuator command processing. | 1. NestJS strictly validates DTO structure and rejects malformed fields.<br>2. For production, switch to an authenticated private MQTT broker (EMQX/Mosquitto) with TLS. |
| **R-02: Cleartext Network Exposure** | Port 1883 uses unencrypted TCP. Telemetry data and network headers are visible to network observers. | **Medium** | Lack of confidentiality. Acceptable for university lab prototyping, unsuitable for commercial deployment. | Transition to port 8883 (MQTTS/TLS) in production. |
| **R-03: Broker Throttling & Disconnects** | Public HiveMQ periodically enforces rate limits or restarts during peak traffic. | **Medium** | ESP32 may experience unexpected disconnections (`MQTT State: -2`). | ESP32 non-blocking exponential backoff automatically recovers without crashing or freezing. |
| **R-04: Retained Message Collisions** | Other users on the public broker might publish retained messages to common topic names. | **Low** | Firmware or backend could receive stale messages on connect. | Clean session is set (`startClean()` / `clean: true`) on both backend and Flutter clients. |

---

## 8. PASS / FAIL Criteria

| Item | Criterion | Pass Condition | Fail Condition |
| :--- | :--- | :--- | :--- |
| **CRIT-01** | **Physical Sensor Detection** | AHT20 and BH1750 report `Terdeteksi OK` on Serial Monitor. | Either sensor reports `tidak terdeteksi pada bus I2C`. |
| **CRIT-02** | **Wi-Fi Connectivity** | ESP32 connects to `"OCEAN"` and obtains a valid IP address. | Serial outputs continuous `Koneksi Wi-Fi terputus!`. |
| **CRIT-03** | **MQTT Connectivity** | ESP32, NestJS, and Flutter connect to HiveMQ simultaneously. | Any client repeatedly reports connection errors or client ID collision. |
| **CRIT-04** | **Telemetry Publish Rate** | ESP32 publishes every $5.0 \pm 0.5$ s with `STATUS : PUBLISH SUCCESS`. | Publish returns false or interval drifts severely (> 10s). |
| **CRIT-05** | **Null Safety Preservation** | Uninstalled sensors appear as `null` in JSON and `NULL` in MySQL. | `water_level` or `suhu2` are converted to `0` or trigger schema rejection. |
| **CRIT-06** | **Backend MySQL Persistence** | `chamber_sensor_logs` and `chamber_spectral_logs` add 1 row per 5 seconds. | Zero rows added, or DTO validation throws error. |
| **CRIT-07** | **Flutter UI Responsiveness** | Sensor cards reflect live values; Water Level shows `'Tidak Terpasang'`. | UI crashes, freezes, shows `0%` water level alarm, or values remain `--`. |

---

## 9. Failure Recovery & Troubleshooting Steps

### 1. Wi-Fi Fails to Connect
- **Symptom:** ESP32 repeatedly prints `CONNECTING WIFI (NON-BLOCKING)` without reaching `WIFI CONNECTED`.
- **Action:**
  1. Verify the 2.4 GHz SSID `"OCEAN"` is active (ESP32 does not support 5 GHz Wi-Fi).
  2. Verify password in `esp32script/wifi_credentials.h`.
  3. Check ESP32 antenna orientation and signal strength (RSSI must be > -80 dBm).

### 2. Sensor I2C Detection Fails (`AHT20/BH1750 tidak terdeteksi`)
- **Symptom:** Serial Monitor warns that AHT20 or BH1750 was not detected.
- **Action:**
  1. Inspect physical wiring: SDA must be GPIO 21, SCL must be GPIO 22.
  2. Verify 3.3V power and ground continuity with a multimeter.
  3. Ensure external pull-up resistors (4.7 kΩ to 3.3V) are present if the sensor breakout boards lack built-in pull-ups.

### 3. MQTT Connection Fails (`MQTT State : -2` or `-4`)
- **Symptom:** `Connecting... FAILED` with state code `-2` (Connect Failed) or `-4` (Timeout).
- **Action:**
  1. Check internet gateway connectivity on the `"OCEAN"` router.
  2. Test broker reachability from PC: `ping broker.hivemq.com` or `Test-NetConnection -ComputerName broker.hivemq.com -Port 1883`.
  3. If public HiveMQ is undergoing maintenance, temporarily switch broker to another public test broker or local Mosquitto.

### 4. Backend Does Not Save Telemetry (`Chamber tidak terdaftar`)
- **Symptom:** NestJS logs `[slave1] Chamber tidak terdaftar di database. Telemetri diabaikan.`
- **Action:**
  1. Run `INSERT INTO chambers (slave_key, display_name, is_active) VALUES ('slave1', 'Chamber 1', 1) ON DUPLICATE KEY UPDATE is_active = 1;` in MySQL.
  2. Confirm `is_active = 1`.

---

## 10. Summary & Sign-off

| Step | Responsible Role | Verification Method | Status |
| :--- | :--- | :--- | :--- |
| **Pre-Flight Code Verification** | AI Assistant / Engineering | Static Code Audit & DTO Compatibility Check | **VERIFIED (PASS)** |
| **Physical ESP32 Flashing** | Hardware Engineer / Operator | USB Flashing & Serial Monitor Checklist | **PENDING HARDWARE RUN** |
| **End-to-End Pipeline Smoke Test** | Full System Integration | Multi-terminal trace & MySQL query verification | **READY FOR EXECUTION** |

