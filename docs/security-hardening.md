# Security Hardening & External Configuration Guide

## 1. Resolved Audit Findings

| Audit ID | Status | Implementation Details |
|---|---|---|
| **AUD-01** | **Abstraction Ready / Needs External Broker** | ESP32 (`MQTT_USERNAME`/`MQTT_PASSWORD` in `mqtt_manager.h`), NestJS (`MQTT_BROKER_PROTOCOL/HOST/PORT`, `MQTT_USERNAME/PASSWORD`), and Flutter (`MqttConfig.useTls/username/password`) support authenticated brokers. Per-actuator `/mode` commands now publish with `retain = false` to prevent stale/spoofed retained mode transitions. **Note:** Until private broker credentials are supplied externally, default fallback remains `broker.hivemq.com:1883` (plaintext). |
| **AUD-02** | **Resolved** | Wi-Fi & MQTT credentials removed from `esp32script/esp32script.ino` and `test/test_wifi_reconnection.cpp`. Isolated in gitignored `esp32script/secrets.h` with safe template `esp32script/secrets.example.h`. |
| **AUD-06** | **Resolved** | Legacy actuator payloads (`blower`, `intakefan`, `exhaustfan`, `lampu2..5`) are rejected with `400 Bad Request` for active Firmware v2 chambers in `ActuatorsService`. |
| **AUD-07** | **Resolved** | Unrestricted `enableCors()` replaced with `CORS_ORIGINS` allowlist (defaulting to `localhost` / `127.0.0.1`). Global `ApiKeyGuard` (`backend/src/common/api-key.guard.ts`) enforces `x-api-key` header on mutating `POST/PATCH/PUT/DELETE` endpoints whenever `API_KEY` is configured in `backend/.env`. |

## 2. Production Broker & API Hardening Checklist (External Requirements)

1. **Provision Private MQTT Broker** (e.g., Mosquitto 2.x or HiveMQ Cloud TLS `8883`):
   - Create separate credentials for ESP32 (`esp32_slave1`), Backend (`nestjs_backend`), and Flutter (`flutter_client`).
   - Configure broker ACLs per chamber:
     - `esp32_slave1`: `write` `GerminationChamber/slave1/data`, `GerminationChamber/slave1/ack`; `read` `GerminationChamber/slave1/{control,mode,setpoint}`.
     - `nestjs_backend`: `read` `GerminationChamber/+/data`, `GerminationChamber/+/ack`; `write` `GerminationChamber/+/{control,mode,setpoint}`.
     - `flutter_client`: `read` `GerminationChamber/+/data`, `GerminationChamber/+/ack`.
   - For TLS on ESP32, switch `WiFiClient` to `WiFiClientSecure` with the broker's root CA certificate.
2. **Enable Backend API Authentication:**
   - Set a strong random `API_KEY` and explicit `CORS_ORIGINS` in `backend/.env`.
3. **Database Security:**
   - Use a dedicated least-privilege MySQL user (not `root`) with `DB_PASSWORD` stored only in `backend/.env` (never committed).
