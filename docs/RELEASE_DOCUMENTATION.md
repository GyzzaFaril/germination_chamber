# Germination Chamber — Release Documentation & Hardware Commissioning Guide

> **Release Status:** Release Candidate (Software Complete, Physical Outputs Disabled: `ENABLE_PHYSICAL_ACTUATORS = false`)  
> **Target Hardware:** ESP32 Firmware v2 + NestJS Backend + MySQL + Flutter Desktop/Mobile  
> **Safety Notice:** Physical actuator outputs are strictly **disabled** in this build (`ENABLE_PHYSICAL_ACTUATORS = false`). Do **not** enable physical outputs until following the staged [Hardware Commissioning Procedure](#30-final-hardware-commissioning-procedure).

---

## 1. Project Overview

The **Germination Chamber** is a closed-loop environmental monitoring and control system designed to maintain stable temperature, relative humidity, and air circulation for seed germination. The ESP32 executes deterministic local control (`AUTO` / `MANUAL` + local safety overrides) independently of network connectivity, while publishing real-time telemetry and receiving remote setpoints/commands via MQTT, persisted in MySQL through a NestJS backend and visualized in a Flutter application.

---

## 2. System Architecture

```text
Sensors (AHT20, BH1750, Soil Moisture V1.2)
   ↓
ESP32 Local Controller (Firmware v2 — Autonomous AUTO/MANUAL + Local Safety + NVS CRC32)
   ↓ MQTT (HiveMQ / Configurable Broker)
NestJS Backend (MQTT Subscriber/Publisher, DTO Validation, REST API)
   ↓
MySQL Database (Telemetry, Setpoints, Actuator Commands & ACKs, Chamber Registry)
   ↓ REST API (+ MQTT Realtime)
Flutter Application (Dashboard, Monitoring, Control & Setpoint)
```

### Local Autonomy Guarantee
The ESP32 retains full local `AUTO` control, hysteresis, overtemperature protection, and Mist Maker safety enforcement when:
- Wi-Fi is disconnected
- MQTT broker is unreachable
- NestJS backend is offline
- Flutter application is closed

---

## 3. Hardware Components

| Category | Component | Role |
|---|---|---|
| Controller | ESP32 DevKit | Local closed-loop controller, Wi-Fi/MQTT client, NVS persistence |
| Sensor | AHT20 (`0x38`) | Primary temperature (°C) and relative humidity (% RH) control input |
| Sensor | BH1750 / GY-302 (`0x23`) | Illuminance (lux) — **monitoring only** (never drives LED Heater) |
| Sensor | Capacitive Soil Moisture Sensor V1.2 | Raw 12-bit ADC (0–4095) — **monitoring only** (uncalibrated `null` % until dry/wet calibration) |
| Actuator | Ultrasonic Mist Maker | Humidification via Relay CH1 (Active-LOW) |
| Actuator | LED Lamp (Supplemental Heater) | Supplemental heating via Relay CH2 (Active-LOW) |
| Actuator | Shared Intake + Exhaust Fan Group | Combined ventilation/cooling/purge via Dual MOSFET PWM Driver (Active-HIGH) |
| Driver | 2-Channel 5V Relay Module | Switches Mist Maker and LED Heater (Active-LOW: `HIGH = OFF`, `LOW = ON`) |
| Driver | Dual MOSFET Trigger/PWM Module | 5 kHz 8-bit PWM speed control for the shared fan group |

> **Hardware Exclusions:** No water-level sensor, no independent intake/exhaust fan channels, no legacy blower, no AS7341 spectral sensor, and no irrigation pump.

---

## 4. Wiring & Power Notes

- **I2C Bus:** AHT20 and BH1750 share `GPIO21` (SDA) and `GPIO22` (SCL) at `100 kHz` with 3.3V logic power.
- **Soil Moisture Sensor:** `AOUT` wired to `GPIO34` (ADC1 — Wi-Fi safe, 12-bit resolution, `ADC_11db` attenuation).
- **2-Channel 5V Relay Module (Critical Electrical Check):**
  - Relays are configured Active-LOW (`RELAY_ACTIVE_LOW = true`: `HIGH` = OFF, `LOW` = ON).
  - **Warning on 5V Optocoupler Leakage:** Some 5V relay modules powered at `VCC = 5V` sink current through the optocoupler LED even when ESP32 outputs `3.3V` (`5V - 3.3V = 1.7V > Vf`), causing relays to stay physically ON. Verify using a multimeter or use `JD-VCC` isolation / 3.3V logic-level relay / NPN transistor inverter before enabling physical outputs.
  - Ensure loads are wired to `COM + NO` (Normally Open), **not** `COM + NC`, and verify `H/L` trigger jumper matches `RELAY_ACTIVE_LOW`.
- **Shared Fan MOSFET Driver:** `GPIO18` drives the PWM gate at `5000 Hz`, 8-bit resolution (`0–255`), Active-HIGH (`LOW` = 0% OFF). Both intake and exhaust fans share this single channel.

---

## 5. GPIO Mapping

| Hardware Component | ESP32 GPIO | Signal / Polarity |
|---|---|---|
| I2C SDA (AHT20 + BH1750) | `GPIO21` | I2C Data (100 kHz) |
| I2C SCL (AHT20 + BH1750) | `GPIO22` | I2C Clock (100 kHz) |
| Capacitive Soil Moisture AOUT | `GPIO34` | ADC1 Input (12-bit, 0–4095) |
| Mist Maker Relay (CH1) | `GPIO26` | Digital Output, Active-LOW (`HIGH=OFF`, `LOW=ON`) |
| LED Heater Relay (CH2) | `GPIO27` | Digital Output, Active-LOW (`HIGH=OFF`, `LOW=ON`) |
| Shared Fan Group PWM | `GPIO18` | LEDC PWM 5 kHz 8-bit, Active-HIGH (`LOW=0%`) |

---

## 6. Firmware Architecture

Located in `esp32script/`:
- `esp32script.ino` — Main boot sequence (`latchSafeActuatorPinsEarly()` runs before `Serial.begin()`), NVS load/save, non-blocking Wi-Fi/MQTT loop, 5-second telemetry/control cycle, and non-blocking I2C recovery.
- `chamber_config.h` — `ChamberConfig` schema v2 struct, CRC32 checksum validation, strict setpoint range validation, and NVS defaults.
- `sensor_manager.h` — Safe physical/simulated sensor reading, NaN/Inf/range validation, soil moisture calibration math (`soilCalibrationEnabled`, `soilDryAdc`, `soilWetAdc`), and ADC1 pin guard.
- `auto_evaluator.h` — Deterministic `AUTO`/`MANUAL` control state machine, hysteresis, overtemperature protection, Mist Maker max-ON/cooldown safety timers (`getMistCooldownRemainingSec()`, `getMistOnElapsedSec()`), relay polarity helpers, and dry-run output resolver (`resolveAppliedActuators()`).
- `mqtt_manager.h` — Non-blocking Wi-Fi/MQTT reconnect with exponential backoff, command/setpoint/mode JSON validation, `CommandDeduplicator` ring buffer, and ACK publishing (`COMMAND_ACK`, `SETPOINT_ACK`, `MODE_ACK`).

---

## 7. Sensor Implementation

- **AHT20 (`0x38`):** Validates finite numbers within `0.0–60.0 °C` and `0.0–100.0 % RH`, rounds to 1 decimal place, checks staleness (`> 30,000 ms`), and attempts non-blocking `g_aht20.begin()` recovery if disconnected at boot. Invalid readings emit JSON `null` (never `0`).
- **BH1750 (`0x23`):** Validates finite lux `0.0–65535.0`, preserves 2-decimal precision, attempts non-blocking `g_bh1750.begin()` recovery if missing. Monitoring-only.
- **Capacitive Soil Moisture V1.2 (`GPIO34`):** Reads 12-bit ADC (`0–4095`), validates against ADC1 Wi-Fi-safe pins. When `soilCalibrationEnabled == false` (default), `soil_moisture_percent` is `NAN` (serialized as JSON `null`). When dry/wet calibration ADC values are configured and `soilCalibrationEnabled == true`, percentage is linearly interpolated and clamped to `0–100%`.

---

## 8. Controller Logic & Priority Order

`evaluateChamberControl()` evaluates strictly in the following priority order (highest to lowest):

1. `FAILSAFE` — Invalid `ChamberConfig` or both AHT20 temperature & humidity invalid/stale (`Heater=OFF`, `Mist=OFF`, `Fan=30%`).
2. `SAFETY_OVERRIDE` — Overtemperature (`T >= tempUpper + 2.0 °C` or `T >= 40.0 °C`), single-channel sensor failure, or Mist Maker safety block.
3. `COOLDOWN` — Mist Maker timed out at `mistMaxOnDurationSec` or waiting for `mistCooldownSec` while humidity is still below `humidityLower`.
4. `COOLING` — Thermal cooling engaged (`T >= tempUpper`, released at `T <= tempUpper - 0.5 °C`); forces `LED Heater = OFF`, `Fan = fanCoolingSpeed`.
5. `DEHUMIDIFYING` — High-humidity purge (`RH > humidityUpper + 2.0%`, released at `RH <= humidityUpper`); forces `LED Heater = OFF`, `Mist Maker = OFF`, `Fan = fanCoolingSpeed`.
6. `HEATING` — Supplemental heating (`T < tempLower`, released at `T >= tempSetpoint`), mutually excluded from `COOLING` and `DEHUMIDIFYING`.
7. `HUMIDIFYING` — Mist Maker ON (`RH < humidityLower`, released at `RH >= humiditySetpoint`), gated by max-ON timer and cooldown.
8. `NORMAL` — Stable band; `Heater = OFF`, `Mist = OFF`, `Fan = fanVentilationSpeed`.

---

## 9. AUTO Mode

Fully autonomous on ESP32 using NVS-persisted setpoints (firmware fallback default in `esp32script/chamber_config.h`: `Temp 28.0 °C [26.0–30.0]`, `RH 85.0% [80.0–90.0]`, `Fan Vent 30%`, `Fan Cooling 100%`, `Mist Max ON 60s`, `Mist Cooldown 120s`). Transitioning `MANUAL → AUTO` calls `resetStateForModeTransition()`, clearing manual targets and AUTO latches while preserving Mist Maker safety timers.

---

## 10. MANUAL Mode

In `MANUAL` mode, the controller applies user targets (`led_heater`, `mist_maker`, `fan_speed`) **subject to all local safety overrides**:
- Overtemperature forces `LED Heater = OFF` and `Fan = 100%`.
- Invalid/stale temperature forces `LED Heater = OFF`.
- Invalid/stale humidity forces `Mist Maker = OFF`.
- Mist Maker `mistMaxOnDurationSec` timeout forces `Mist Maker = OFF`, sets `manualMistTargetReset = true` (preventing post-cooldown auto-restart), and starts `mistCooldownSec`.
- Transitioning `AUTO → MANUAL` resets `g_manualTargets` to safe OFF/0% so old AUTO states are never inherited.
- Manual MQTT commands received while in `AUTO` mode are rejected by both NestJS (`400 Bad Request`) and ESP32 (`COMMAND_ACK` `accepted: false`).

---

## 11. Temperature Control (Heating & Cooling)

- **Heating:** Activates `LED Heater` when `T < tempLower` (provided not in `COOLING` or `DEHUMIDIFYING`), deactivates when `T >= tempSetpoint`, holds previous state in deadband `[tempLower, tempSetpoint)`.
- **Cooling:** Engages at `T >= tempUpper`, releases at `T <= tempUpper - 0.5 °C`, sets `Fan = fanCoolingSpeed` and forces `LED Heater = OFF`.
- **Overtemperature Safety:** Triggers at `T >= tempUpper + 2.0 °C` or `T >= 40.0 °C`; forces `LED Heater = OFF` and `Fan = max(fanCoolingSpeed, 100%)` in both `AUTO` and `MANUAL`.

---

## 12. Humidity Control & Dehumidification

- **Humidifying:** Activates `Mist Maker` when `RH < humidityLower`, stops when `RH >= humiditySetpoint` (or `RH > humidityUpper + 2.0%`), holding state in deadband `[humidityLower, humiditySetpoint)`.
- **Dehumidifying:** Engages high-RH ventilation purge when `RH > humidityUpper + 2.0%`, releases when `RH <= humidityUpper`; forces `Mist Maker = OFF`, `LED Heater = OFF`, and `Fan = fanCoolingSpeed`.

---

## 13. Cooling Behavior

Thermal cooling (`COOLING`) takes priority over `DEHUMIDIFYING`, `HEATING`, and `HUMIDIFYING` for fan speed and heater interlock, preventing contradictory heating-while-cooling states.

---

## 14. Dehumidification Behavior

High-humidity purge (`DEHUMIDIFYING`) runs the shared fan at `fanCoolingSpeed` while keeping both `LED Heater` and `Mist Maker` strictly OFF until humidity returns to `<= humidityUpper`.

---

## 15. Fan Control (Shared Group PWM)

- Single PWM output (`GPIO18`, `5 kHz`, 8-bit) drives both intake and exhaust fans together.
- Speed clamped to `0–100%`.
- `NORMAL` uses `fanVentilationSpeed` (default `30%`); `COOLING` / `DEHUMIDIFYING` use `fanCoolingSpeed` (default `100%`); `FAILSAFE` uses `30%`; `SAFETY_OVERRIDE` overtemp uses `100%`.
- In dry-run mode (`ENABLE_PHYSICAL_ACTUATORS = false`), LEDC PWM is not initialized and `GPIO18` stays latched `LOW` (0%).

---

## 16. Mist Maker Critical Safety

- **Max Continuous ON:** `60 seconds` default (configurable `5–600s` in `chamber_config.h`, enforced locally on ESP32 in both `AUTO` and `MANUAL`).
- **Cooldown:** `120 seconds` default (configurable `0–3600s` in `chamber_config.h`); repeated MQTT commands during cooldown are rejected by `evaluateManualCommandPolicy()`.
- **No Auto-Restart in MANUAL:** When `mistMaxOnDurationSec` expires in `MANUAL`, `manualMistTargetReset = true` clears `g_manualTargets.mistMaker = false`.
- **Boot Safety:** `latchSafeActuatorPinsEarly()` sets `GPIO26 = HIGH` (OFF) as the very first statement in `setup()`.
- **Telemetry Visibility:** Publishes `controller.mist_cooldown_remaining_sec` and `controller.mist_on_elapsed_sec` in every v2 telemetry packet.

---

## 17. Dry-Run Mode (`ENABLE_PHYSICAL_ACTUATORS = false`)

- Defined in `esp32script/esp32script.ino` (`#define ENABLE_PHYSICAL_ACTUATORS false`).
- `applyPhysicalOutputs()` stores controller decisions in `g_requestedActuators`, resolves physical outputs via `resolveAppliedActuators(targets, false)` → `{false, false, 0}`, and latches `GPIO26 = HIGH`, `GPIO27 = HIGH`, `GPIO18 = LOW`.
- Telemetry v2 reports:
  - `actuator`: `{ "led_heater": false, "mist_maker": false, "fan_speed": 0 }` (actual physical outputs)
  - `actuator_requested`: `{ "led_heater": ..., "mist_maker": ..., "fan_speed": ... }` (controller memory targets)
  - `controller.physical_outputs_enabled`: `false`
- `COMMAND_ACK` includes `"physical_outputs_enabled": false, "dry_run": true`.
- Flutter displays `DRY-RUN — PHYSICAL OUTPUTS DISABLED` banners across Dashboard, Monitoring, and Control & Setpoint while keeping physical actuator states at `OFF / OFF / 0 %`.

---

## 18. MQTT Topics

Base prefix: `GerminationChamber/<slaveKey>` (e.g., `slave1`). Legacy topic `mygerminationchamber/data` is **disabled** to prevent telemetry contamination.

| Topic | Direction | Purpose |
|---|---|---|
| `GerminationChamber/<slaveKey>/data` | ESP32 → Broker | Telemetry v2 (every 5s) |
| `GerminationChamber/<slaveKey>/control` | Backend → ESP32 | Manual actuator command (`command_id`, `actuator`, `value`) |
| `GerminationChamber/<slaveKey>/setpoint` | Backend → ESP32 | Setpoint sync (`config_version`, thresholds, fan, mist safety) |
| `GerminationChamber/<slaveKey>/mode` | Backend → ESP32 | Global operating mode (`AUTO` / `MANUAL`, `mode_version`) |
| `GerminationChamber/<slaveKey>/ack` | ESP32 → Broker | `COMMAND_ACK`, `SETPOINT_ACK`, `MODE_ACK` |

---

## 19. Payload Examples

### Telemetry v2 (`GerminationChamber/slave1/data`)
```json
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 1245,
  "sensor": {
    "temperature": 27.4,
    "humidity": 78.2,
    "light_lux": 12.5,
    "soil_moisture_raw": 2410,
    "soil_moisture_percent": null
  },
  "sensor_valid": { "aht20": true, "bh1750": true, "soil_moisture": true },
  "actuator": { "led_heater": false, "mist_maker": false, "fan_speed": 0 },
  "actuator_requested": { "led_heater": false, "mist_maker": false, "fan_speed": 40 },
  "controller": {
    "mode": "AUTO",
    "state": "NORMAL",
    "safety_override": false,
    "physical_outputs_enabled": false,
    "mist_cooldown_remaining_sec": 0,
    "mist_on_elapsed_sec": 0
  },
  "config": {
    "version": 0,
    "status": "DEFAULT_UNCONFIRMED",
    "temp_setpoint": 28.0,
    "temp_lower": 26.0,
    "temp_upper": 30.0,
    "humidity_setpoint": 80.0,
    "humidity_lower": 75.0,
    "humidity_upper": 85.0,
    "fan_ventilation_speed": 40,
    "fan_cooling_speed": 100,
    "mist_max_on_sec": 60,
    "mist_cooldown_sec": 120
  }
}
```

### Manual Command (`GerminationChamber/slave1/control`)
```json
{
  "command_id": "cmd-1796000001000-1",
  "actuator": "mist_maker",
  "value": true
}
```

---

## 20. ACK Behavior

- `COMMAND_ACK`: `{ "type": "COMMAND_ACK", "slaveKey": "slave1", "command_id": "...", "accepted": true, "reason": "", "physical_outputs_enabled": false, "dry_run": true }`
- `SETPOINT_ACK`: `{ "type": "SETPOINT_ACK", "slaveKey": "slave1", "config_version": 1, "accepted": true, "persisted": true, "reason": "" }`
- `MODE_ACK`: `{ "type": "MODE_ACK", "slaveKey": "slave1", "mode_version": 1, "mode": "MANUAL", "accepted": true, "persisted": true, "reason": "" }`
- Backend updates `actuator_states` (`APPLIED` / `REJECTED`), `chamber_setpoints` (`CONFIRMED` / `REJECTED`), and `chambers.operating_mode`. Flutter rolls back optimistic UI on `REJECTED`, `FAILED`, or `published: false`.

---

## 21. Database Structure (MySQL)

Schema migrations located in `backend/src/database/migrations/` (latest: `005_firmware_v2_hardware_schema.sql` with rollback `005_firmware_v2_hardware_schema.rollback.sql`):
- `chambers` — Registered chambers (`slave_key`, `display_name`, `is_active`, `connection_status`, `last_seen_at`).
- `chamber_sensor_logs` — Time-series readings (`suhu1`, `suhu_avg`, `kelembaban1`, `kelembaban_avg`, `cahaya_raw_clear`, `light_lux`, `soil_moisture_raw`, `soil_moisture_percent`, `aht20_valid`, `bh1750_valid`, `soil_valid`, `schema_version`, `recorded_at`).
- `chamber_actuator_feedback` — Latest reported physical actuator outputs & controller state (`led_heater_state`, `mist_maker_state`, `fan_speed`, `controller_mode`, `controller_state`, `safety_override`, `last_reported`).
- `chamber_actuator_commands` — Requested operating mode, manual actuator commands, and ACK lifecycle (`operating_mode`, `mode_version`, `mode_sync_status`, `led_heater_command`, `mist_maker_command`, `fan_speed`, `last_command_id`, `last_command_status`, `last_command_error`, `last_command_requested_at`).
- `chamber_setpoints` — Versioned setpoints (`config_version`, `sync_status`, temp/humidity limits, `fan_ventilation_speed`, `fan_cooling_speed`, `mist_max_on_duration_sec`, `mist_cooldown_sec`).

---

## 22. Backend API Documentation (NestJS)

Base URL: `http://localhost:3000`
- `GET /health` — Service & MySQL health check.
- `GET /api/chambers` / `POST /api/chambers` / `PATCH /api/chambers/:slaveKey` — Chamber registry & connection status.
- `GET /api/chambers/:slaveKey/telemetry/latest` — Latest v2 telemetry reading.
- `GET /api/chambers/:slaveKey/telemetry/history?range=1h|6h|24h|7d` — Downsampled historical telemetry points.
- `GET /api/chambers/:slaveKey/telemetry/readings?limit=20` — Latest raw telemetry rows.
- `GET /api/chambers/:slaveKey/actuators` — Current actuator commands, feedback, mode sync, and last command ACK status.
- `POST /api/chambers/:slaveKey/actuators` — Switch global `AUTO` / `MANUAL` mode or dispatch manual command (`command_id`, `actuator`, `value` for `led_heater`, `mist_maker`, `fan`; manual actuator commands rejected with `400` in `AUTO` mode).
- `GET /api/chambers/:slaveKey/setpoints` / `PATCH /api/chambers/:slaveKey/setpoints` — Read/update validated setpoints and publish to ESP32.

---

## 23. Flutter Application Overview

- **Dashboard (`DashboardScreen`):** Displays 4 v2 sensors (`Temperature`, `Kelembapan`, `Cahaya`, `Kelembapan Tanah`), 3 physical actuators (`LED Heater`, `Mist Maker`, `Fan Group`), `Controller Status` (Mode, State, Outputs DRY-RUN indicator, Mist Cooldown remaining, Safety Override, Connection, Last Telemetry), and a prominent `DRY-RUN — PHYSICAL OUTPUTS DISABLED` banner with requested targets.
- **Monitoring (`MonitoringScreen`):** Realtime sensor cards, adaptive-scale historical charts (Temp/Humidity & Light), `ChamberStatusCard` with DRY-RUN & Mist Cooldown badges, and `LatestReadingsTableCard`.
- **Control & Setpoint (`ControlSetpointScreen`):** Validated setpoint editor with unsaved-changes guard, global `AUTO`/`MANUAL` toggle, manual controls for LED Heater, Mist Maker, and Shared Fan Group PWM, command status banners, and `DRY-RUN — PHYSICAL OUTPUTS DISABLED` notice.

---

## 24. Installation

- **Firmware:** Arduino IDE 2.x or `arduino-cli` with `esp32:esp32` core (`3.3.8`), libraries: `ArduinoJson` (v7), `PubSubClient`, `Adafruit AHTX0`, `BH1750`.
- **Backend:** Node.js 20+, MySQL 8.0+, run `cd backend && npm install`.
- **Flutter:** Flutter SDK 3.x (Windows Desktop / Android), run `flutter pub get`.

---

## 25. Environment Configuration

Configure `backend/.env` (never commit real secrets):
```env
PORT=3000
DB_HOST=127.0.0.1
DB_PORT=3306
DB_USERNAME=root
DB_PASSWORD=<your_password>
DB_DATABASE=germination_chamber
MQTT_ENABLED=true
MQTT_BROKER_PROTOCOL=mqtt
MQTT_BROKER_HOST=broker.hivemq.com
MQTT_BROKER_PORT=1883
MQTT_CLIENT_ID=germination-chamber-backend
MQTT_TOPIC_TELEMETRY=GerminationChamber/+/data
```

---

## 26. Running the System

1. **MySQL:** Ensure MySQL is running and migrations `001`–`005` are applied.
2. **Backend:** `cd backend; npm run start:dev` (or `npm run build; npm run start:prod`).
3. **Flutter (Windows):** `flutter run -d windows` (or run compiled release binary from `build/windows/x64/runner/Release/`).
4. **ESP32:** Keep `ENABLE_PHYSICAL_ACTUATORS false` for dry-run verification; open Serial Monitor at `115200 baud`.

---

## 27. Automated Testing

- **Firmware C++ Host Suites (4 suites):**
  - `test/test_auto_evaluator.cpp`
  - `test/test_chamber_config.cpp`
  - `test/test_sensor_manager.cpp`
  - `test/test_wifi_reconnection.cpp`
- **ESP32 Target Compile:** `arduino-cli compile --fqbn esp32:esp32:esp32 --warnings default esp32script`
- **Backend:** `cd backend; npm test` (Vitest) & `npm run build`
- **Flutter:** `flutter test`, `flutter analyze`, `flutter build windows` (run sequentially).

---

## 28. Troubleshooting

- **Relays physically ON while telemetry says `OFF` / `DRY-RUN`:** Check (1) 5V optocoupler leakage against 3.3V ESP32 GPIO (`5V - 3.3V = 1.7V`), (2) `H/L` trigger jumper, and (3) `COM + NC` vs `COM + NO` wiring.
- **AHT20 or BH1750 shows `Sensor Invalid` / `null`:** Check I2C wiring (`SDA=GPIO21`, `SCL=GPIO22`) and 3.3V power; firmware automatically retries `begin()` every 5 seconds.
- **Manual command rejected (`400` or `COMMAND_ACK accepted: false`):** Verify chamber is in `MANUAL` mode, `command_id` is unique, and Mist Maker is not in cooldown.
- **Setpoint `DEFAULT_UNCONFIRMED`:** ESP32 uses NVS default (`28.0 °C`) until a setpoint PATCH is acknowledged via `SETPOINT_ACK`.

---

## 29. Known Limitations & Security Risks

- **Public MQTT Broker Risk:** Currently configured against public `broker.hivemq.com:1883` without TLS or authentication. Any third party can subscribe to or publish on `GerminationChamber/slave1/*`. **Migration Guidance:** Before production deployment, migrate to a private/managed TLS broker (e.g., HiveMQ Cloud TLS `8883` or self-hosted Mosquitto with ACLs + username/password), update `MQTT_BROKER_URL` in `backend/.env`, and use `WiFiClientSecure` on ESP32.
- **Soil Moisture Uncalibrated:** `soil_moisture_percent` remains `null` until empirical dry/wet ADC values are measured with the actual substrate and `soilCalibrationEnabled` is enabled.
- **Supplemental LED Heating Capacity:** Physical thermal rise from the LED lamp has not yet been measured in the assembled enclosure.
- **Physical Hardware Not Yet Commissioned:** All automated verification ran with `ENABLE_PHYSICAL_ACTUATORS = false`.

---

## 30. Final Hardware Commissioning Procedure (Staged & Supervised)

> Perform **only** when physically present with a multimeter, fire-safe workspace, and emergency power cut-off.

1. **Power & Wiring Inspection:** With AC/load power disconnected, verify `GPIO21/22` I2C, `GPIO34` ADC, `GPIO26/27` relays (`COM + NO`), `GPIO18` MOSFET PWM, and common GND.
2. **Dry-Run Flash Verification:** Flash firmware with `ENABLE_PHYSICAL_ACTUATORS = false`. Confirm Serial logs `DRY-RUN AMAN`, `GPIO26 = 3.3V`, `GPIO27 = 3.3V`, `GPIO18 = 0V`, relays are physically OFF, and Flutter shows `DRY-RUN — PHYSICAL OUTPUTS DISABLED`.
3. **Relay Electrical Check (If Relays Stay ON at 3.3V):** Measure `IN1`/`IN2` to GND. If `3.3V` still activates the 5V relay optocoupler, fix the hardware interface (`JD-VCC` / 3.3V relay / NPN driver) **before** proceeding.
4. **Enable Physical Outputs:** Change `#define ENABLE_PHYSICAL_ACTUATORS true` in `esp32script/esp32script.ino`, recompile, and flash with loads disconnected first to verify relay LEDs click OFF at boot.
5. **Shared Fan Group Test (`MANUAL`):** Connect fan power; command `20%`, `50%`, `100%`, `0%` via Flutter; confirm smooth PWM response and `COMMAND_ACK`.
6. **LED Heater Test (`MANUAL`, Supervised):** Connect LED lamp; toggle ON briefly, verify temperature trend on AHT20, then toggle OFF.
7. **Mist Maker Test (`MANUAL`, Controlled Water):** Place Mist Maker in a shallow measured water tray; toggle ON, verify mist generation, confirm automatic shutoff at `60s` (`mistMaxOnDurationSec`), confirm `manualMistTargetReset` prevents auto-restart, and confirm cooldown blocks immediate re-trigger for `120s`.
8. **Safety Override Verification:** Test sensor disconnect (`FAILSAFE` / `SAFETY_OVERRIDE` forces Heater & Mist OFF, Fan safe ventilation) and verify recovery when reconnected.
9. **AUTO Mode Verification:** Switch to `AUTO`; confirm `HEATING`, `COOLING`, `HUMIDIFYING`, `DEHUMIDIFYING`, and `NORMAL` transitions match setpoints without rapid chattering.
10. **Combined Operation & Conflict Test:** Verify `COOLING` and `DEHUMIDIFYING` always force `LED Heater = OFF`.
11. **Communication Failure & Emergency Shutdown:** Disconnect Wi-Fi/MQTT; confirm ESP32 continues local `AUTO` and safety timers, then reconnect and confirm no stale/duplicate ON command fires.
12. **Supervised Soak Test:** Run a controlled multi-hour stability test monitoring temperature, humidity, water consumption, and MySQL telemetry continuity.

---

## 31. Hardware Safety Rules

- Never run the Ultrasonic Mist Maker dry.
- Never leave initial LED Heater or Mist Maker commissioning unattended.
- Always maintain an external physical main power switch to cut actuator power immediately.
- Never disable local ESP32 overtemperature or Mist Maker max-ON/cooldown safety guards.
