# ARCHITECTURE — Germination Chamber (Local Single-PC Deployment)

## 1. Topologi Komunikasi Aktual

```text
ESP32 Firmware v2 (slave1)
  │  MQTT over Local 2.4 GHz Wi-Fi (<IP_LOKAL_LAPTOP>:1883, akun: gc_esp32_slave1)
  ▼
Mosquitto 2.x Broker (Windows Laptop — listener 0.0.0.0:1883)
  │  MQTT Loopback (127.0.0.1:1883, akun: gc_nestjs_backend)
  ▼
NestJS Backend (Loopback HTTP http://127.0.0.1:3000/api + ApiKeyGuard x-api-key)
  │  MySQL Loopback (127.0.0.1:3306, akun runtime: gc_backend)
  ▼
MySQL 8.0 Database (germination_chamber)

Flutter Windows Desktop (PC yang sama)
  │  REST API ONLY (http://127.0.0.1:3000/api, polling 5 detik + x-api-key di RAM)
  ▼
NestJS Backend
```

## 2. Prinsip Arsitektur yang Wajib Dipertahankan
- **Tanpa Cloud / Broker Publik:** Seluruh fallback ke `broker.hivemq.com` telah dihapus dan diblokir oleh `backend/src/common/env.validation.ts:110` serta `backend/src/mqtt/mqtt.service.ts:96`.
- **Flutter REST-Only:** Koneksi MQTT langsung dari Flutter dinonaktifkan secara default (`_directConnectionEnabled = false` di `lib/features/mqtt/services/mqtt_service.dart:36`, tanpa pemanggilan `connect()` di `lib/main.dart`). Sinkronisasi status menggunakan `RestScreenPoller` (`lib/core/network/rest_screen_poller.dart`) interval `5 detik`.
- **Autentikasi REST In-Memory:** `ApiKeyGuard` (`backend/src/common/api-key.guard.ts`) bersifat fail-closed pada endpoint mutasi (`POST`, `PATCH`, `PUT`, `DELETE`) dan mengizinkan `GET`. Flutter menyimpan `x-api-key` hanya di memori RAM melalui `ApiConfig` (`lib/core/network/api_config.dart`).
- **Kontrol Lokal Otonom ESP32:** Evaluasi `AUTO`/`MANUAL` dan seluruh safety interlock berjalan 100% lokal setiap `5 detik` di `esp32script/esp32script.ino:760-810` + `esp32script/auto_evaluator.h:319`, tetap beroperasi walaupun Wi-Fi, Mosquitto, atau NestJS terputus.

## 3. Peta Direktori Inti (Hanya File Relevan Aktuator)
- **ESP32 Firmware (`esp32script/`):**
  - `esp32script.ino`: Konfigurasi pin/PWM, `ENABLE_PHYSICAL_ACTUATORS`, handler MQTT (`/control`, `/mode`, `/setpoint`), loop sensor & output GPIO.
  - `auto_evaluator.h`: State machine `AUTO`/`MANUAL` per aktuator, prioritas safety override, timer/cooldown Mist Maker, konversi duty PWM & level relay.
  - `chamber_config.h`: Struct `ChamberConfig` NVS + CRC32, parser/validator JSON command/mode/setpoint, ring-buffer deduplikasi `command_id` (1–39 karakter).
  - `mqtt_manager.h`: State machine non-blocking Wi-Fi & MQTT, subscribe QoS 1, publikasi `COMMAND_ACK`, `MODE_ACK`, `SETPOINT_ACK`.
- **NestJS Backend (`backend/src/`):**
  - `actuators/actuators.controller.ts` & `actuators/actuators.service.ts`: Endpoint `GET`/`POST /api/chambers/:slaveKey/actuators`, validasi mode & command, publish MQTT, rekonsiliasi ACK & timeout.
  - `mqtt/mqtt.service.ts`: Koneksi Mosquitto, subscriber `GerminationChamber/+/data` & `GerminationChamber/+/ack`, transaksi persistensi MySQL & cache `runtimeTelemetryState`.
  - `database/migrations/005_*.sql` & `006_*.sql`: Skema v2 dan perluasan mode independen + audit log perintah.
- **Flutter Windows (`lib/`):**
  - `features/device_control/services/device_control_controller.dart` & `actuator_api_service.dart`: State per `slaveKey`, pengiriman command REST, optimistic state & rollback.
  - `features/device_control/screens/device_control_screen.dart` & `features/control_setpoint/screens/control_setpoint_screen.dart`: UI kartu kontrol 3 aktuator dan indikator status ACK/Dry-Run.
