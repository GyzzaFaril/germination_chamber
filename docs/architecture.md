# Germination Chamber — Final System Architecture

## 1. End-to-End Topology

```text
[AHT20 + BH1750 + Capacitive Soil V1.2]
                  ↓
[ESP32 Firmware v2 — Autonomous Local Controller & Global Safety Layer]
   ├── Independent Per-Actuator Modes (mistMakerMode, ledHeaterMode, fanMode)
   ├── Global Safety Interlock & Mist Maker Max-ON / Cooldown Timers
   └── NVS Persistence (CONFIG_MAGIC + IEEE 802.3 CRC32)
                  ↓ MQTT (GerminationChamber/{slaveKey}/*)
        ┌─────────┴───────────────────────────────┐
        ▼                                         ▼
[NestJS Backend]                          [Flutter Desktop / Mobile]
  ├── MqttService (Sub /data, /ack; Pub)    ├── MqttService (Exp Backoff + /data & /ack)
  ├── ActuatorsService (Independent Mode)   ├── DeviceControlController (3 Actuator Cards)
  ├── SetpointsService & MonitoringService  └── Dashboard, Monitoring & Setpoint Screens
  └── ApiKeyGuard + Restricted CORS               ▲
        │                                         │ REST API (:3000)
        ▼                                         │
[MySQL 8.0 Database] ─────────────────────────────┘
  (Migrations 001..006 + Rollbacks)
```

## 2. Hardware Baseline (Verified vs Unconfirmed)

| Component | ESP32 GPIO | Verified Software Configuration | Physical Verification Status |
|---|---:|---|---|
| AHT20 (`0x38`) SDA / SCL | `21` / `22` | I2C `100 kHz`, NaN/Inf/range & 30s stale guard, non-blocking recovery | Sensor reading verified; enclosure gradient unmeasured |
| BH1750 (`0x23`) SDA / SCL | `21` / `22` | I2C `100 kHz`, monitoring-only (never triggers LED Heater) | Sensor reading verified |
| Soil Moisture Sensor v1.2 | `34` | ADC1 12-bit (`ADC_11db`), `soilCalibrationEnabled = false` (`null` %) | Uncalibrated (`null` %) until substrate dry/wet calibration |
| Mist Maker Relay (CH1) | `26` | Active-LOW (`HIGH=OFF`, `LOW=ON`), early boot latch OFF | Dry-run (`ENABLE_PHYSICAL_ACTUATORS = false`) |
| LED Heater Relay (CH2) | `27` | Active-LOW (`HIGH=OFF`, `LOW=ON`), early boot latch OFF | Dry-run (`ENABLE_PHYSICAL_ACTUATORS = false`) |
| Fan Group PWM | `18` | Single PWM channel, Active-HIGH, `5 kHz`, 8-bit (`0–255`) | Dry-run (`ENABLE_PHYSICAL_ACTUATORS = false`) |

## 3. Layer Responsibilities

- **ESP32 Firmware (`esp32script/`):** Sole real-time closed-loop controller. Continues local `AUTO`/`MANUAL` evaluation and safety enforcement when Wi-Fi, MQTT, Backend, or Flutter are offline.
- **MQTT Broker:** Transport layer for `/data`, `/control`, `/mode`, `/setpoint`, and `/ack`.
- **NestJS Backend (`backend/`):** Validates REST DTOs, enforces per-actuator AUTO guards, rejects legacy payloads on v2 chambers, tracks `PENDING → APPLIED / REJECTED / FAILED / TIMEOUT` lifecycles, persists telemetry/setpoints/commands in MySQL, and enriches REST responses with runtime telemetry state.
- **Flutter Application (`lib/`):** Presents separated **Requested Target**, **Confirmed Mode**, **Actual Physical Output**, **Safety Override**, and **Dry-Run** states across 3 independent actuator cards, with continuous exponential-backoff MQTT reconnection and direct `/ack` processing.
