# MQTT Communication Contract (Schema v2 / Independent Modes)

## 1. Topics

Namespace: `GerminationChamber/{slaveKey}` (e.g., `slave1`). Legacy namespace `mygerminationchamber/*` is explicitly blocked in Backend and Flutter.

| Topic | Producer | Consumer(s) | Retain | QoS | Purpose |
|---|---|---|---|---:|---|
| `GerminationChamber/{slaveKey}/data` | ESP32 | Backend, Flutter | `false` | 0/1 | Periodic v2 telemetry (5s interval) |
| `GerminationChamber/{slaveKey}/mode` | Backend | ESP32 | `false` (per-actuator) | 1 | Independent per-actuator (or global) mode command |
| `GerminationChamber/{slaveKey}/control` | Backend | ESP32 | `false` | 1 | Manual actuator target command (`MANUAL` mode only) |
| `GerminationChamber/{slaveKey}/setpoint` | Backend | ESP32 | `false` | 1 | Versioned setpoint configuration sync |
| `GerminationChamber/{slaveKey}/ack` | ESP32 | Backend, Flutter | `false` | 0/1 | `COMMAND_ACK`, `MODE_ACK`, `SETPOINT_ACK` |

## 2. Payloads

### 2.1 Independent Mode Command (`/mode`)
```json
{
  "command_id": "cmd-1796300001-1",
  "slaveKey": "slave1",
  "actuator": "fan",
  "mode": "MANUAL",
  "version": 1796300001,
  "timestamp": 1796300001
}
```
Supported `actuator` values: `"mist_maker"`, `"led_heater"`, `"fan"` (or `"all"` for global shortcut).

### 2.2 Manual Actuator Command (`/control`)
```json
{ "command_id": "cmd-1796300005-2", "actuator": "mist_maker", "value": true }
{ "command_id": "cmd-1796300006-3", "actuator": "led_heater", "value": false }
{ "command_id": "cmd-1796300007-4", "actuator": "fan", "value": 65 }
```
- Rejected by both Backend (`400`) and ESP32 (`COMMAND_ACK accepted: false`) if the target actuator is currently in `AUTO` mode, if `command_id` is duplicated, if `fan` is outside `0..100`, or if blocked by safety override/cooldown.

### 2.3 Acknowledgements (`/ack`)
```json
{
  "slaveKey": "slave1",
  "type": "MODE_ACK",
  "actuator": "fan",
  "command_id": "cmd-1796300001-1",
  "mode": "MANUAL",
  "version": 1796300001,
  "accepted": true,
  "persistedNvs": true,
  "physical_outputs_enabled": false,
  "dry_run": true,
  "timestamp": 1250
}
```
```json
{
  "slaveKey": "slave1",
  "type": "COMMAND_ACK",
  "command_id": "cmd-1796300007-4",
  "accepted": false,
  "errorReason": "Perintah manual ditolak: Aktuator 'mist_maker' dalam mode AUTO",
  "physical_outputs_enabled": false,
  "dry_run": true,
  "timestamp": 1255
}
```
> **Dry-Run Semantics:** `accepted: true` confirms controller target acceptance only — when `physical_outputs_enabled: false`, physical relays and fan PWM remain `OFF / 0%`.

### 2.4 Telemetry v2 (`/data`)
```json
{
  "schema_version": 2,
  "slaveKey": "slave1",
  "timestamp": 1260,
  "sensor": {
    "temperature": 27.4,
    "humidity": 78.2,
    "light_lux": 14.2,
    "soil_moisture_raw": 2410,
    "soil_moisture_percent": null
  },
  "sensor_valid": { "aht20": true, "bh1750": true, "soil_moisture": true },
  "actuator": { "led_heater": false, "mist_maker": false, "fan_speed": 0 },
  "actuator_requested": { "led_heater": false, "mist_maker": true, "fan_speed": 0 },
  "controller": {
    "mode": "MIXED",
    "state": "HUMIDIFYING",
    "safety_override": false,
    "physical_outputs_enabled": false,
    "mist_cooldown_remaining_sec": 0,
    "mist_on_elapsed_sec": 15,
    "actuator_modes": {
      "mist_maker": "AUTO",
      "led_heater": "AUTO",
      "fan": "MANUAL"
    }
  },
  "config": {
    "version": 0,
    "status": "DEFAULT_UNCONFIRMED",
    "temp_setpoint": 28.0,
    "temp_lower": 26.0,
    "temp_upper": 30.0,
    "humidity_setpoint": 85.0,
    "humidity_lower": 80.0,
    "humidity_upper": 90.0,
    "fan_ventilation_speed": 30,
    "fan_cooling_speed": 100,
    "mist_max_on_sec": 60,
    "mist_cooldown_sec": 120
  }
}
```
