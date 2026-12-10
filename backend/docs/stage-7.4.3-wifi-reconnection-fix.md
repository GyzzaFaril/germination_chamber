# Stage 7.4.3 — Wi-Fi Configuration & Reconnection Fix Report

**Project:** Germination Chamber  
**Date:** 2026-11-25  
**Scope:** Wi-Fi Credential Update, Reconnection State Machine Hardening, Non-blocking Safety Verification  
**Status:** Completed & Verified  

---

## 1. Executive Summary

During physical ESP32 startup testing in Stage 7.4.2, the Serial Monitor revealed a repeating ESP-IDF Wi-Fi driver error:
```text
CONNECTING WIFI (NON-BLOCKING)
SSID : OCEAN
E (2812709) wifi:sta is connecting, cannot set config
```

In **Stage 7.4.3**, a focused investigation and remediation was conducted to:
1. Update Wi-Fi network credentials to the user's active access point:
   - **SSID:** `"POCO M3"`
   - **Password:** `"244makasihnya"`
   - Configured in the private header `esp32script/wifi_credentials.h` (strictly protected by `.gitignore`).
2. Audit the root cause of `wifi:sta is connecting, cannot set config` and resolve it completely without introducing blocking calls.
3. Add a connection timeout guard (`WIFI_CONNECT_TIMEOUT = 15000` ms) and explicit failure state handling (`WL_CONNECT_FAILED`, `WL_NO_SSID_AVAIL`).
4. Prevent re-entrant `WiFi.begin()` and `WiFi.mode()` calls while a connection attempt is in progress.
5. Provide detailed human-readable status codes and failure diagnostics to the Serial Monitor.
6. Ensure MQTT connections remain strictly gated behind a confirmed `WL_CONNECTED` state.

---

## 2. Root Cause Analysis

### 2.1 Technical Explanation of the Error
The error message:
```text
E (2812709) wifi:sta is connecting, cannot set config
```
originates directly from the ESP-IDF Wi-Fi driver (`esp_wifi_set_config()` returning `ESP_ERR_WIFI_STATE`).

### 2.2 Mechanism of Failure in Previous Implementation
In the previous implementation of `maintainWiFiConnection()`:
```cpp
// Previous flawed pattern
if (lastWiFiCheckMillis != 0 && (currentMillis - lastWiFiCheckMillis < WIFI_RETRY_INTERVAL)) {
  return;
}
lastWiFiCheckMillis = currentMillis;
WiFi.mode(WIFI_STA);
WiFi.begin(ssid, password);
```
1. At startup, `WiFi.begin(ssid, password)` was called, initiating an asynchronous association in the ESP-IDF Wi-Fi background task.
2. If the access point took longer than 10 seconds to respond (e.g. searching channels, authentication handshake, or weak RSSI), `WiFi.status()` remained `WL_DISCONNECTED` or `WL_IDLE_STATUS`.
3. Exactly 10 seconds later (`WIFI_RETRY_INTERVAL = 10000`), the timer expired, and `maintainWiFiConnection()` unconditionally executed `WiFi.mode(WIFI_STA)` and `WiFi.begin(ssid, password)` again.
4. Because the ESP32 station state machine was still in state `WIFI_STATE_STA_CONNECTING`, the ESP-IDF driver rejected `esp_wifi_set_config()` with error code `ESP_ERR_WIFI_STATE`, dumping `wifi:sta is connecting, cannot set config` to Serial.
5. In addition, `WiFi.disconnect()` was never called to reset a stalled connection, leaving the Wi-Fi stack in a perpetual busy/connecting state.

---

## 3. Implementation Details & Changes Made

### 3.1 Wi-Fi Credential Update (`esp32script/wifi_credentials.h`)
The private header was updated with the requested credentials:
```cpp
#ifndef WIFI_CREDENTIALS_H
#define WIFI_CREDENTIALS_H

// Konfigurasi Kredensial Jaringan Wi-Fi ESP32 Lokal
// File ini bersifat privat dan diabaikan oleh Git (.gitignore)
#define WIFI_SSID "POCO M3"
#define WIFI_PASSWORD "244makasihnya"

#endif // WIFI_CREDENTIALS_H
```
- **Git Security Verification:** `git check-ignore -v esp32script/wifi_credentials.h` outputs `.gitignore:58:wifi_credentials.h`. The file is ignored by git and will never be pushed to the repository.

### 3.2 Wi-Fi Reconnection State Machine (`esp32script/esp32script.ino`)

#### A. New State Variables (Lines 126–132)
```cpp
// Wi-Fi Timers, Timeout & State (Non-blocking)
unsigned long lastWiFiAttemptMillis = 0;
unsigned long wifiConnectStartMillis = 0;
const unsigned long WIFI_RETRY_INTERVAL = 10000;  // Jeda sebelum retry berikutnya jika gagal/putus: 10 detik
const unsigned long WIFI_CONNECT_TIMEOUT = 15000; // Batas waktu satu kali percobaan connecting: 15 detik
bool wifiWasConnected = false;
bool wifiIsConnecting = false;
```

#### B. Diagnostic Helper Function
```cpp
const char* getWiFiStatusName(wl_status_t status) {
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
```

#### C. Hardened `maintainWiFiConnection()`
The handler now manages 4 distinct, mutually exclusive states:
1. **Connected (`status == WL_CONNECTED`):**
   - Marks `wifiWasConnected = true` and `wifiIsConnecting = false`.
   - Logs SSID, IP address, Gateway IP, and signal strength (RSSI in dBm).
2. **Transition to Disconnected (`wifiWasConnected == true && status != WL_CONNECTED`):**
   - Logs disconnection event with status reason.
   - Clears `wifiWasConnected = false` and `wifiIsConnecting = false`.
   - Starts retry cooldown timer `lastWiFiAttemptMillis = currentMillis`.
   - Calls `WiFi.disconnect(false)` to reset the station stack cleanly.
3. **In-Flight Connection (`wifiIsConnecting == true`):**
   - **Explicit Failure Detection:** If status becomes `WL_CONNECT_FAILED` (bad password) or `WL_NO_SSID_AVAIL` (router not found), it immediately aborts, calls `WiFi.disconnect(false)`, and sets a 10-second retry cooldown.
   - **Timeout Guard:** If elapsed time `currentMillis - wifiConnectStartMillis >= WIFI_CONNECT_TIMEOUT` (15s), it logs a timeout warning, resets `wifiIsConnecting = false`, calls `WiFi.disconnect(false)` to prevent lingering station states, and enters a 10-second cooldown.
   - **Busy Guard:** While connection is in flight and under 15 seconds, **neither `WiFi.begin()` nor `WiFi.mode()` is called**. This completely eliminates `E (...) wifi:sta is connecting, cannot set config`.
4. **Retry Cooldown & Initiation:**
   - Waits for `currentMillis - lastWiFiAttemptMillis >= WIFI_RETRY_INTERVAL` (10s).
   - Once expired, initiates a fresh connection: calls `WiFi.disconnect(false)` -> `WiFi.mode(WIFI_STA)` -> `WiFi.begin(ssid, password)` with `wifiIsConnecting = true` and records `wifiConnectStartMillis`.

#### D. MQTT Connection Safety Guard
`maintainMQTTConnection()` in `esp32script/esp32script.ino` (lines 809–815) preserves the strict guard:
```cpp
if (WiFi.status() != WL_CONNECTED) {
  if (mqttWasConnected) {
    mqttWasConnected = false;
  }
  return;
}
```
MQTT never attempts a TCP socket connection unless Wi-Fi has reached `WL_CONNECTED`.

---

## 4. Verification and Test Results

### 4.1 C++ Wi-Fi Reconnection Unit Test Suite (`test/test_wifi_reconnection.cpp`)
A dedicated unit test suite was developed to verify the reconnection state machine across all temporal boundaries:
- **Test 1:** Verification of `#define WIFI_SSID "POCO M3"` and `#define WIFI_PASSWORD "244makasihnya"`.
- **Test 2:** Initial non-blocking `WiFi.begin()` trigger.
- **Test 3:** Verification that `WiFi.begin()` is NOT called again between t = 2s and t = 14s while connecting.
- **Test 4:** Clean timeout detection at t = 16.5s (> 15s) and execution of `WiFi.disconnect()` without calling `WiFi.begin()`.
- **Test 5:** Verification that `WiFi.begin()` is suppressed during the 10-second retry cooldown (t = 17s to 26s).
- **Test 6:** Verification that a clean second `WiFi.begin()` attempt fires at t = 27s.
- **Test 7:** Immediate cancellation of connecting state upon `WL_CONNECT_FAILED`.
- **Test 8:** Retry fired after failure cooldown.
- **Test 9:** Successful connection transition on `WL_CONNECTED` and MQTT unblocking.
- **Test 10:** Zero `WiFi.begin()` calls during stable connection.
- **Test 11:** Immediate MQTT blocking upon Wi-Fi disconnect.
- **Test 12:** Human-readable status mapping correctness.

**Result:** `RESULTS: 30 / 30 PASSED (100%)`

### 4.2 C++ Firmware Component Tests
All existing C++ component tests were compiled and verified using MinGW:
| Test File | Target Subsystem | Result |
| :--- | :--- | :--- |
| `test/test_wifi_reconnection.cpp` | Wi-Fi State Machine & Failsafe | **30 / 30 PASSED** |
| `test/test_sensor_manager.cpp` | Hardware Sensors & Fault Injection | **103 / 103 PASSED** |
| `test/test_chamber_config.cpp` | NVS Config CRC32 & Atomic Rollback | **59 / 59 PASSED** |
| `test/test_auto_evaluator.cpp` | Auto Mode Decision & Deadband Rules | **77 / 77 PASSED** |
| **Total C++ Tests** | | **269 / 269 PASSED (100%)** |

### 4.3 Backend Test Suite (NestJS Vitest)
Full backend unit and integration test suite:
- Command: `npm --prefix backend test`
- Outcome: **162 / 162 PASSED (10 test files)**

### 4.4 Flutter Integration Test Suite
- Command: `flutter test test/mqtt_integration_test.dart`
- Outcome: **42 / 42 PASSED**

---

## 5. Physical Hardware Verification Procedure

When testing with the physical ESP32 and target mobile hotspot (`POCO M3`):

### 5.1 Pre-Power-On Checks
1. Activate Portable Hotspot on the phone:
   - **Hotspot Name (SSID):** `POCO M3` (case-sensitive)
   - **Password:** `244makasihnya`
   - **AP Band:** Ensure **2.4 GHz Band** is selected (ESP32 does not support 5 GHz).
2. Connect ESP32 via USB and open Serial Monitor at **115200 baud**.

### 5.2 Expected Serial Monitor Trace
```text
====================================
 CONNECTING WIFI (NON-BLOCKING)
====================================
SSID       : POCO M3
Timeout    : 15 detik
====================================

... (no "wifi:sta is connecting, cannot set config" errors) ...

====================================
 WIFI CONNECTED
====================================
SSID       : POCO M3
IP Address : 192.168.43.xxx
Gateway    : 192.168.43.1
RSSI       : -45 dBm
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
```

### 5.3 Diagnostic Checklist for Hotspot Issues
- **If Serial prints `WL_NO_SSID_AVAIL`:** Hotspot is not broadcasting or band is set to 5 GHz. Switch phone hotspot setting to 2.4 GHz and disable "Hide SSID".
- **If Serial prints `WL_CONNECT_FAILED`:** Verify password `"244makasihnya"`.
- **If Serial prints timeout:** Phone hotspot may have hit a connection limit or power-saving mode.

---

## 6. Summary of Changed Files

| File | Status | Description |
| :--- | :--- | :--- |
| `esp32script/wifi_credentials.h` | **Updated** (Ignored by Git) | Added `#define WIFI_SSID "POCO M3"` and `#define WIFI_PASSWORD "244makasihnya"`. |
| `esp32script/esp32script.ino` | **Modified** | Replaced `maintainWiFiConnection()` with hardened non-blocking state machine; added 15s timeout and status logger. |
| `test/test_wifi_reconnection.cpp` | **Created** | Host unit tests verifying Wi-Fi reconnection state machine. |
| `backend/docs/stage-7.4.3-wifi-reconnection-fix.md` | **Created** | Comprehensive audit report and verification guide. |
