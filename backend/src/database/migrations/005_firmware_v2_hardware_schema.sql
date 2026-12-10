-- Migration 005: Firmware Prototype Hardware v2 Schema Extensions
-- Backward-compatible: preserves all existing columns and historical data.
-- Supports:
--   - AHT20 (temperature, humidity, aht20_valid)
--   - BH1750 (light_lux decimal precision, bh1750_valid)
--   - Capacitive Soil Moisture V1.2 (soil_moisture_raw, soil_moisture_percent nullable, soil_valid)
--   - 3 Physical Actuators (led_heater, mist_maker, shared fan_speed 0-100%)
--   - Controller state & safety override tracking
--   - Setpoints v2 (fan_ventilation_speed, fan_cooling_speed, mist_max_on_duration_sec, mist_cooldown_sec)
--   - Command ID & COMMAND_ACK tracking

-- 1. Extend chamber_sensor_logs
ALTER TABLE `chamber_sensor_logs`
  ADD COLUMN `light_lux` DECIMAL(10,2) NULL COMMENT 'BH1750 illuminance in lux' AFTER `cahaya_raw_clear`,
  ADD COLUMN `soil_moisture_raw` SMALLINT UNSIGNED NULL COMMENT 'ADC1 12-bit raw (0-4095)' AFTER `water_level`,
  ADD COLUMN `soil_moisture_percent` DECIMAL(5,1) NULL COMMENT 'Calibrated moisture % (NULL if uncalibrated)' AFTER `soil_moisture_raw`,
  ADD COLUMN `aht20_valid` TINYINT(1) NULL COMMENT 'AHT20 sensor validity flag' AFTER `soil_moisture_percent`,
  ADD COLUMN `bh1750_valid` TINYINT(1) NULL COMMENT 'BH1750 sensor validity flag' AFTER `aht20_valid`,
  ADD COLUMN `soil_valid` TINYINT(1) NULL COMMENT 'Soil moisture sensor validity flag' AFTER `bh1750_valid`,
  ADD COLUMN `schema_version` TINYINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '1=legacy, 2=prototype hardware v2' AFTER `soil_valid`;

-- 2. Extend chamber_actuator_feedback
ALTER TABLE `chamber_actuator_feedback`
  ADD COLUMN `led_heater_state` TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'Relay CH2 LED supplemental heater state' AFTER `mist_maker_state`,
  ADD COLUMN `fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Shared intake+exhaust fan PWM speed (0-100%)' AFTER `exhaust_fan_speed`,
  ADD COLUMN `controller_mode` VARCHAR(16) NULL COMMENT 'Reported global mode: AUTO or MANUAL' AFTER `lampu5_state`,
  ADD COLUMN `controller_state` VARCHAR(32) NULL COMMENT 'Controller state: NORMAL, HEATING, COOLING, HUMIDIFYING, COOLDOWN, MANUAL, SAFETY_OVERRIDE, FAILSAFE' AFTER `controller_mode`,
  ADD COLUMN `safety_override` TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'Local ESP32 safety override active flag' AFTER `controller_state`;

-- 3. Extend chamber_setpoints
ALTER TABLE `chamber_setpoints`
  ADD COLUMN `fan_ventilation_speed` TINYINT UNSIGNED NOT NULL DEFAULT 30 COMMENT 'Normal AUTO shared fan speed (0-100%)' AFTER `exhaust_fan_speed`,
  ADD COLUMN `fan_cooling_speed` TINYINT UNSIGNED NOT NULL DEFAULT 100 COMMENT 'Cooling/overtemp shared fan speed (0-100%)' AFTER `fan_ventilation_speed`,
  ADD COLUMN `mist_max_on_duration_sec` SMALLINT UNSIGNED NOT NULL DEFAULT 60 COMMENT 'Mist Maker max continuous ON duration (5-600s)' AFTER `mist_off`,
  ADD COLUMN `mist_cooldown_sec` SMALLINT UNSIGNED NOT NULL DEFAULT 120 COMMENT 'Mist Maker cooldown duration after OFF (0-3600s)' AFTER `mist_max_on_duration_sec`;

-- 4. Extend chamber_actuator_commands
ALTER TABLE `chamber_actuator_commands`
  ADD COLUMN `led_heater_command` TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'Requested LED heater state' AFTER `mist_maker_command`,
  ADD COLUMN `fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Requested shared fan speed (0-100%)' AFTER `exhaust_fan_speed`,
  ADD COLUMN `last_command_id` VARCHAR(40) NULL COMMENT 'Last dispatched manual command_id' AFTER `lampu5_command`,
  ADD COLUMN `last_command_status` VARCHAR(24) NULL COMMENT 'PENDING, APPLIED, REJECTED, FAILED, TIMEOUT' AFTER `last_command_id`,
  ADD COLUMN `last_command_error` VARCHAR(255) NULL COMMENT 'Rejection or failure reason for last command' AFTER `last_command_status`,
  ADD COLUMN `last_command_requested_at` DATETIME(3) NULL COMMENT 'Timestamp when last command was published' AFTER `last_command_error`;

-- 5. Record migration
INSERT INTO `_migrations` (`migration_name`)
VALUES ('005_firmware_v2_hardware_schema.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);
