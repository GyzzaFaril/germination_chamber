-- Rollback Migration 005: Remove Firmware Prototype Hardware v2 Columns

ALTER TABLE `chamber_actuator_commands`
  DROP COLUMN `last_command_requested_at`,
  DROP COLUMN `last_command_error`,
  DROP COLUMN `last_command_status`,
  DROP COLUMN `last_command_id`,
  DROP COLUMN `fan_speed`,
  DROP COLUMN `led_heater_command`;

ALTER TABLE `chamber_setpoints`
  DROP COLUMN `mist_cooldown_sec`,
  DROP COLUMN `mist_max_on_duration_sec`,
  DROP COLUMN `fan_cooling_speed`,
  DROP COLUMN `fan_ventilation_speed`;

ALTER TABLE `chamber_actuator_feedback`
  DROP COLUMN `safety_override`,
  DROP COLUMN `controller_state`,
  DROP COLUMN `controller_mode`,
  DROP COLUMN `fan_speed`,
  DROP COLUMN `led_heater_state`;

ALTER TABLE `chamber_sensor_logs`
  DROP COLUMN `schema_version`,
  DROP COLUMN `soil_valid`,
  DROP COLUMN `bh1750_valid`,
  DROP COLUMN `aht20_valid`,
  DROP COLUMN `soil_moisture_percent`,
  DROP COLUMN `soil_moisture_raw`,
  DROP COLUMN `light_lux`;

DELETE FROM `_migrations` WHERE `migration_name` = '005_firmware_v2_hardware_schema.sql';
