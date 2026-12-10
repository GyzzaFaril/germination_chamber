# Staged Physical Hardware Commissioning Guide

> **Safety Gate:** Software verification does **not** verify physical hardware. Keep `#define ENABLE_PHYSICAL_ACTUATORS false` in `esp32script/esp32script.ino` until Steps 1–3 pass under direct physical supervision with a multimeter and an external emergency power switch.

## Pre-Commissioning Checklist
- Multimeter ready for DC voltage checks.
- External main power cutoff switch accessible.
- Mist Maker transducer submerged in a measured, shallow water container (never run dry).
- Local `esp32script/secrets.h` populated with actual Wi-Fi & broker credentials.

## Staged Commissioning Procedure

1. **Unpowered Wiring Inspection:**
   - Verify `GPIO21` (SDA), `GPIO22` (SCL), `GPIO34` (Soil ADC1), `GPIO26` (Mist Maker Relay CH1 `COM+NO`), `GPIO27` (LED Heater Relay CH2 `COM+NO`), `GPIO18` (Dual MOSFET PWM Gate), and common GND.
2. **Dry-Run Flash (`ENABLE_PHYSICAL_ACTUATORS = false`):**
   - Flash firmware with actuator power disconnected.
   - Verify Serial Monitor prints `Mode: DRY-RUN AMAN` and telemetry reports `"physical_outputs_enabled": false`.
   - Verify Flutter displays **`DRY-RUN — PHYSICAL OUTPUTS DISABLED`**.
3. **Critical 5V Relay vs 3.3V GPIO Electrical Check:**
   - Measure `GPIO26` (`IN1`) and `GPIO27` (`IN2`) relative to GND: must read `~3.3V` (OFF) and `GPIO18` must read `0.0V`.
   - If the 5V optocoupler relay remains energized at `3.3V` (`5V - 3.3V = 1.7V` sink leakage), configure isolated `JD-VCC` or add a 3.3V-compatible transistor/level-shifter driver **before** enabling physical outputs.
4. **Enable Physical Outputs (No-Load Relay Click Test):**
   - Set `#define ENABLE_PHYSICAL_ACTUATORS true` in `esp32script/esp32script.ino`, recompile, and flash with high-power loads still disconnected. Confirm both relays remain de-energized at boot, Wi-Fi reconnect, and MQTT reconnect.
5. **Fan Group Commissioning (`GPIO18` Single PWM):**
   - Connect Fan power. Switch **Fan Group** card `AUTO → MANUAL`: verify target immediately initializes to **`0%`** and fan stops.
   - Test `25%`, `50%`, `100%`, `0%` on the slider; verify physical fan speed and `COMMAND_ACK` (`APPLIED`).
6. **LED Heater Commissioning (`GPIO27`, Supervised):**
   - Switch **LED Heater** card `AUTO → MANUAL` (while Mist Maker & Fan stay `AUTO` to verify mode independence).
   - Toggle ON briefly, observe AHT20 temperature response, and toggle OFF.
7. **Mist Maker Safety Commissioning (`GPIO26`, Controlled Water):**
   - Switch **Mist Maker** card `AUTO → MANUAL`.
   - Toggle ON and time continuous operation: verify ESP32 automatically forces Mist Maker OFF at **`60s`** (`mistMaxOnDurationSec`), resets manual target (no auto-restart after cooldown), and enforces **`120s`** cooldown (`mist_cooldown_remaining_sec`).
8. **Global Safety Interlock & Sensor Fault Test:**
   - Verify `LED Heater` cannot be turned ON during active `COOLING` or `DEHUMIDIFYING`.
   - Temporarily disconnect AHT20 SDA/SCL to confirm `FAILSAFE` / `SAFETY_OVERRIDE` turns `LED Heater` and `Mist Maker` OFF and runs safe `30%` ventilation, then recovers cleanly via non-blocking I2C recovery.
9. **Closed-Loop `AUTO` Soak Test:**
   - Set all 3 actuators to `AUTO`, sync setpoints (`SETPOINT_ACK` → `CONFIRMED`), and monitor multi-hour stability.
