# Actuator Control & Safety Specification

## 1. Independent Per-Actuator Modes

Each of the three physical actuator channels maintains its own independent operating mode in `ChamberConfig` (ESP32 NVS), `chamber_actuator_commands` (MySQL), NestJS `ActuatorsService`, and Flutter `DeviceControlState`:

| Actuator Key | GPIO | `AUTO` Control Source | `MANUAL` Control Range | Mode Independence |
|---|---:|---|---|---|
| `mist_maker` | `26` | Humidity hysteresis (`RH < humidityLower` → ON; `RH >= humiditySetpoint` → OFF) | Boolean (`ON` / `OFF`) | Changing `mist_maker` mode never alters `led_heater` or `fan` mode |
| `led_heater` | `27` | Temperature hysteresis (`T < tempLower` → ON; `T >= tempSetpoint` → OFF) | Boolean (`ON` / `OFF`) | Changing `led_heater` mode never alters `mist_maker` or `fan` mode |
| `fan` (Fan Group) | `18` | Thermal cooling (`T >= tempUpper`) & High-RH purge (`RH > humidityUpper + 2%`) → `fanCoolingSpeed`; normal → `fanVentilationSpeed` | Single PWM `0–100%` | Changing `fan` mode never alters `mist_maker` or `led_heater` mode |

## 2. Global Safety Priority Hierarchy

Safety is global and always overrides both `AUTO` and `MANUAL` targets in `evaluateChamberControl()` (`esp32script/auto_evaluator.h`):

1. **Hardware-Safe Boot (`latchSafeActuatorPinsEarly`):** Latches `GPIO26 = HIGH` (OFF), `GPIO27 = HIGH` (OFF), `GPIO18 = LOW` (0%) before `Serial.begin()`.
2. **Dry-Run Gate (`ENABLE_PHYSICAL_ACTUATORS = false`):** `resolveAppliedActuators()` forces physical outputs to `{false, false, 0}` while preserving `g_requestedActuators` for telemetry visibility.
3. **`FAILSAFE`:** Invalid NVS/setpoint config or simultaneous AHT20 temperature + humidity failure → `LED Heater = OFF`, `Mist Maker = OFF`, `Fan = 30%`.
4. **`SAFETY_OVERRIDE` (Overtemperature & Sensor Faults):**
   - Overtemperature (`T >= tempUpper + 2.0 °C` or `T >= 40.0 °C`) → forces `LED Heater = OFF` and `Fan >= 100%`.
   - Invalid/stale temperature (`> 30s`) → forces `LED Heater = OFF` (and `Fan = 30%` if Fan is `AUTO`).
   - Invalid/stale humidity (`> 30s`) → forces `Mist Maker = OFF`.
5. **Thermal / High-RH Interlock:** Active `COOLING` or `DEHUMIDIFYING` strictly forces `LED Heater = OFF` (in both `AUTO` and `MANUAL`) and blocks `Mist Maker` during `DEHUMIDIFYING`.
6. **Mist Maker Max-ON & Cooldown Protection:**
   - Max continuous ON default `60s` (`5–600s` range) enforced locally in both `AUTO` and `MANUAL`.
   - Upon timeout in `MANUAL`, `manualMistTargetReset = true` resets `g_manualTargets.mistMaker = false` (preventing post-cooldown auto-restart).
   - Cooldown default `120s` (`0–3600s` range) blocks reactivation and rejects manual ON commands until elapsed.
7. **Per-Actuator `AUTO` / `MANUAL` Evaluation:** Executed only when higher-priority safety conditions permit.

## 3. Mode Transition Policies

- **Fan Group `AUTO → MANUAL` (Explicit Owner Policy):**
  - Target PWM is **immediately initialized to `0%`** (`manualTargets.fanSpeed = 0` on ESP32, `fan_speed = 0` in NestJS/MySQL, `fanSpeed = 0` in Flutter).
  - Never inherits prior `AUTO` PWM (e.g., `65% → 0%`) or historical `MANUAL` PWM.
  - Operator must explicitly set a new PWM percentage (`0–100%`) after entering `MANUAL`.
- **Fan Group `MANUAL → AUTO`:** Clears manual PWM target (`0%`), resets cooling/purge latches, and immediately returns speed control to the local `AUTO` evaluator.
- **Mist Maker `AUTO ↔ MANUAL`:** Initializes `manualTargets.mistMaker = false` without clearing active `mistOnTimerActive` or `mistCooldownActive` safety timers.
- **LED Heater `AUTO ↔ MANUAL`:** Initializes `manualTargets.ledHeater = false` without causing transient relay activation.

## 4. Fan PWM Duty Conversion

`computeFanPwmDuty(speedPercent)` maps `0–100%` to 8-bit LEDC duty (`0–255` at `5000 Hz`, Active-HIGH):
- `0% → 0`, `1% → 3`, `50% → 128`, `99% → 252`, `100% → 255`, `>100% → 255` (clamped).
