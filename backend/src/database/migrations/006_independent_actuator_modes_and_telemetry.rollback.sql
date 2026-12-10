-- Rollback for Migration 006: Independent Per-Actuator Modes, Dry-Run Telemetry & Command Audit Log

DROP TABLE IF EXISTS `chamber_command_audit_logs`;

ALTER TABLE `chamber_actuator_feedback`
  DROP CHECK `chk_feedback_requested_fan`,
  DROP COLUMN `fan_mode`,
  DROP COLUMN `led_heater_mode`,
  DROP COLUMN `mist_maker_mode`,
  DROP COLUMN `mist_on_elapsed_sec`,
  DROP COLUMN `mist_cooldown_remaining_sec`,
  DROP COLUMN `requested_fan_speed`,
  DROP COLUMN `requested_mist_maker`,
  DROP COLUMN `requested_led_heater`,
  DROP COLUMN `physical_outputs_enabled`;

ALTER TABLE `chamber_actuator_commands`
  DROP COLUMN `fan_mode`,
  DROP COLUMN `led_heater_mode`;

DELETE FROM `_migrations`
WHERE `migration_name` = '006_independent_actuator_modes_and_telemetry.sql';

