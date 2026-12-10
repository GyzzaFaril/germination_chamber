# MySQL 8.0 Database Design & Migration Guide

## 1. Core Tables

Migrations reside in `backend/src/database/migrations/` (`001` through `006`, with rollback scripts for `005` and `006`).

1. **`chambers`**
   - Primary key: `slave_key VARCHAR(32)`
   - Soft delete (`is_active TINYINT(1)`), connection metadata (`last_seen_at`).
2. **`chamber_sensor_logs`**
   - Time-series sensor readings indexed by `(slave_key, recorded_at DESC)`.
   - v2 columns (`005`): `light_lux DECIMAL(10,2) NULL`, `soil_moisture_raw SMALLINT UNSIGNED NULL`, `soil_moisture_percent DECIMAL(5,1) NULL`, `aht20_valid`, `bh1750_valid`, `soil_valid`, `schema_version`.
3. **`chamber_actuator_commands`**
   - Requested operating modes, target values, and command/mode sync tracking per `slave_key`.
   - Independent mode columns (`001` + `006`): `operating_mode`, `mist_maker_mode`, `led_heater_mode`, `fan_mode` (`ENUM('auto','manual')`).
   - Command tracking (`005`): `led_heater_command`, `fan_speed`, `last_command_id`, `last_command_status`, `last_command_error`, `last_command_requested_at`.
4. **`chamber_actuator_feedback`**
   - Actual physical actuator states & controller telemetry per `slave_key`.
   - Columns (`005` + `006`): `led_heater_state`, `mist_maker_state`, `fan_speed`, `controller_mode`, `controller_state`, `safety_override`, `physical_outputs_enabled` (`NULL` when unknown), `requested_led_heater`, `requested_mist_maker`, `requested_fan_speed`, `mist_cooldown_remaining_sec`, `mist_on_elapsed_sec`, `mist_maker_mode`, `led_heater_mode`, `fan_mode`.
5. **`chamber_setpoints`**
   - Versioned environmental setpoints & Mist Maker safety durations (`temp_target/lower/upper`, `humidity_target/lower/upper`, `fan_ventilation_speed`, `fan_cooling_speed`, `mist_max_on_duration_sec`, `mist_cooldown_sec`, `config_version`, `ack_version`, `sync_status`).
6. **`chamber_command_audit_logs`** *(Added in `006`)*
   - Immutable audit trail of mode transitions and manual commands (`slave_key`, `command_id`, `action_type`, `actuator`, `requested_value`, `status`, `error_reason`, `created_at`), indexed on `(slave_key, created_at DESC)` and `(command_id)`, with `ON DELETE RESTRICT` FK to `chambers`.

## 2. Data Integrity Rules

- **Nullability:** Unknown or uncalibrated values (`soil_moisture_percent`, `physical_outputs_enabled` before first telemetry) are stored as `NULL`, never fabricated zeros or assumed `true`.
- **Range Checks:** SQL `CHECK` constraints enforce `temp_lower <= temp_target <= temp_upper`, `humidity_lower <= humidity_target <= humidity_upper <= 100`, and `fan_speed <= 100`.
- **Non-Destructive Rollback:** Apply `006_independent_actuator_modes_and_telemetry.rollback.sql` to cleanly revert `006` schema additions in isolated test environments.
