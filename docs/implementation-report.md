# Implementation Summary — Independent Actuator Control & System Reliability Upgrade

## 1. Key Architectural Upgrades Implemented

1. **Independent Per-Actuator `AUTO` / `MANUAL` Control:**
   - Replaced single global mode dependency with independent modes for `mist_maker`, `led_heater`, and `fan` across ESP32 (`ChamberConfig` + `evaluateChamberControl`), MQTT (`/mode`, `/ack`, `/data`), NestJS (`ActuatorsService` + DTOs), MySQL (`006_independent_actuator_modes_and_telemetry.sql`), and Flutter (`DeviceControlState`, `DeviceControlController`, `ControlSetpointScreen`, `DeviceControlScreen`).
   - Changing one actuator's mode never mutates the mode or manual target of the other two actuators.
2. **Explicit Fan Group `AUTO → MANUAL = 0%` Transition Policy:**
   - Switching Fan Group from `AUTO` to `MANUAL` immediately initializes target PWM to `0%` in ESP32 (`resetActuatorForModeTransition`), NestJS (`ActuatorsService`), and Flutter (`DeviceControlController.setFanMode`), never inheriting previous `AUTO` or `MANUAL` speeds.
   - Switching `MANUAL → AUTO` immediately returns speed control to the local ESP32 `AUTO` evaluator.
3. **Global Safety Interlock Preservation:**
   - Boot-safe pin latching (`GPIO26=HIGH`, `GPIO27=HIGH`, `GPIO18=LOW`), `ENABLE_PHYSICAL_ACTUATORS = false` dry-run gate, `FAILSAFE`, overtemperature `SAFETY_OVERRIDE`, cooling/dehumidifying interlock over both `AUTO` and `MANUAL` LED Heater, and Mist Maker `60s` max-ON + `120s` cooldown + anti-auto-restart remain highest priority.
4. **Flutter MQTT Reliability & Direct ACK Processing:**
   - Replaced the 5-retry reconnect stop cap in `MqttService` with continuous exponential backoff (`2s → 4s → 8s → 16s → 32s → 60s`).
   - `MqttService` now parses `GerminationChamber/{slaveKey}/ack` directly and forwards `COMMAND_ACK` / `MODE_ACK` to `DeviceControlController.handleIncomingAck()` for immediate `PENDING → APPLIED / REJECTED` transitions and automatic optimistic rollback on rejection.
5. **Security Hardening (`AUD-01`, `AUD-02`, `AUD-06`, `AUD-07`):**
   - Moved Wi-Fi & MQTT credentials out of `esp32script.ino` and `test_wifi_reconnection.cpp` into gitignored `esp32script/secrets.h` with `esp32script/secrets.example.h`.
   - Restricted CORS (`CORS_ORIGINS`), added global `ApiKeyGuard` (`x-api-key`), disabled `retain` on per-actuator `/mode` publishes, and blocked legacy actuator payloads (`blower`, `intakefan`, `exhaustfan`, `lampu2..5`) on active Firmware v2 chambers.

## 2. Related Documentation
- [architecture.md](architecture.md)
- [actuator-control-specification.md](actuator-control-specification.md)
- [mqtt-contract.md](mqtt-contract.md)
- [database-design.md](database-design.md)
- [security-hardening.md](security-hardening.md)
- [hardware-commissioning.md](hardware-commissioning.md)
