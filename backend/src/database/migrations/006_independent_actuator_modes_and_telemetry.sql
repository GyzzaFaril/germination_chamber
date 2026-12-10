-- Migration 006: Independent Per-Actuator Modes, Dry-Run/Safety Telemetry Persistence & Command Audit Log
-- Non-destructive, additive migration preserving all existing columns and historical data.

-- 1. Extend chamber_actuator_commands with independent per-actuator modes (led_heater_mode, fan_mode)
ALTER TABLE `chamber_actuator_commands`
  ADD COLUMN `led_heater_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto' COMMENT 'Independent LED Heater operating mode' AFTER `mist_maker_mode`,
  ADD COLUMN `fan_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto' COMMENT 'Independent Shared Fan Group operating mode' AFTER `led_heater_mode`;

-- 2. Extend chamber_actuator_feedback with dry-run status, requested targets, Mist Maker safety timers & reported actuator modes
ALTER TABLE `chamber_actuator_feedback`
  ADD COLUMN `physical_outputs_enabled` TINYINT(1) NULL COMMENT 'NULL=unknown, 0=dry-run disabled, 1=physical enabled' AFTER `safety_override`,
  ADD COLUMN `requested_led_heater` TINYINT(1) NULL COMMENT 'Controller-requested LED Heater target' AFTER `physical_outputs_enabled`,
  ADD COLUMN `requested_mist_maker` TINYINT(1) NULL COMMENT 'Controller-requested Mist Maker target' AFTER `requested_led_heater`,
  ADD COLUMN `requested_fan_speed` TINYINT UNSIGNED NULL COMMENT 'Controller-requested Fan PWM target (0-100%)' AFTER `requested_mist_maker`,
  ADD COLUMN `mist_cooldown_remaining_sec` SMALLINT UNSIGNED NULL COMMENT 'Remaining Mist Maker safety cooldown in seconds' AFTER `requested_fan_speed`,
  ADD COLUMN `mist_on_elapsed_sec` SMALLINT UNSIGNED NULL COMMENT 'Current continuous Mist Maker ON elapsed seconds' AFTER `mist_cooldown_remaining_sec`,
  ADD COLUMN `mist_maker_mode` VARCHAR(16) NULL COMMENT 'Reported Mist Maker mode (AUTO/MANUAL)' AFTER `mist_on_elapsed_sec`,
  ADD COLUMN `led_heater_mode` VARCHAR(16) NULL COMMENT 'Reported LED Heater mode (AUTO/MANUAL)' AFTER `mist_maker_mode`,
  ADD COLUMN `fan_mode` VARCHAR(16) NULL COMMENT 'Reported Fan Group mode (AUTO/MANUAL)' AFTER `led_heater_mode`,
  ADD CONSTRAINT `chk_feedback_requested_fan` CHECK (`requested_fan_speed` IS NULL OR `requested_fan_speed` <= 100);

-- 3. Create chamber_command_audit_logs for mode & manual command history
CREATE TABLE IF NOT EXISTS `chamber_command_audit_logs` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `slave_key` VARCHAR(32) NOT NULL,
  `command_id` VARCHAR(40) NULL,
  `action_type` VARCHAR(24) NOT NULL COMMENT 'MODE_CHANGE | MANUAL_COMMAND | SETPOINT_UPDATE',
  `actuator` VARCHAR(32) NOT NULL COMMENT 'mist_maker | led_heater | fan | all',
  `requested_value` VARCHAR(64) NOT NULL,
  `status` VARCHAR(24) NOT NULL DEFAULT 'PENDING' COMMENT 'PENDING | APPLIED | REJECTED | FAILED | TIMEOUT',
  `error_reason` VARCHAR(255) NULL,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_cmd_audit_slave_created` (`slave_key`, `created_at` DESC),
  KEY `idx_cmd_audit_command_id` (`command_id`),
  CONSTRAINT `fk_cmd_audit_chamber` FOREIGN KEY (`slave_key`)
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 4. Record migration
INSERT INTO `_migrations` (`migration_name`)
VALUES ('006_independent_actuator_modes_and_telemetry.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);
