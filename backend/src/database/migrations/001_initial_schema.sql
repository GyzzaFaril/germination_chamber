-- Migration 001: Skema Database Inti Germination Chamber
-- Dibuat untuk: MySQL 8.0.46
-- Karakteristik:
--   - Identifier kabinet: 'slave1', 'slave2', dst.
--   - Raw count sensor cahaya AS7341 disimpan sebagai 'cahaya_raw_clear' (belum diklaim sebagai Lux terkalibrasi).
--   - Pemisahan tegas: Perintah kontrol pengguna (chamber_actuator_commands) vs Status fisik aktual (chamber_actuator_feedback).
--   - Proteksi riwayat sensor & alarm: Foreign key dengan ON DELETE RESTRICT dan Soft Delete pada tabel chambers.
--   - Time-series terindeks (slave_key, recorded_at DESC) untuk mendukung logging 1 Hz (1 baris/detik) dan query grafik rentang 1H/6H/24H/7D.

-- ============================================================================
-- 0. TABEL METADATA MIGRATION (Mencatat riwayat eksekusi migration)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `_migrations` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `migration_name` VARCHAR(255) NOT NULL,
  `executed_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_migration_name` (`migration_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 1. TABEL chambers (Master Kabinet)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chambers` (
  `slave_key` VARCHAR(32) NOT NULL,
  `display_name` VARCHAR(100) NOT NULL,
  `is_active` TINYINT(1) NOT NULL DEFAULT 1,
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`slave_key`),
  KEY `idx_chambers_active` (`is_active`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 2. TABEL chamber_setpoints (Parameter Target & Ambang Batas Lingkungan)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_setpoints` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `slave_key` VARCHAR(32) NOT NULL,
  `temp_target` DECIMAL(4,1) NOT NULL DEFAULT 28.0,
  `temp_lower` DECIMAL(4,1) NOT NULL DEFAULT 26.0,
  `temp_upper` DECIMAL(4,1) NOT NULL DEFAULT 30.0,
  `humidity_target` SMALLINT UNSIGNED NOT NULL DEFAULT 85,
  `humidity_lower` SMALLINT UNSIGNED NOT NULL DEFAULT 80,
  `humidity_upper` SMALLINT UNSIGNED NOT NULL DEFAULT 90,
  `light_target` INT UNSIGNED NOT NULL DEFAULT 7000,
  `light_lower` INT UNSIGNED NOT NULL DEFAULT 6000,
  `light_upper` INT UNSIGNED NOT NULL DEFAULT 8000,
  `intake_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 60,
  `exhaust_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 50,
  `blower_delay` INT UNSIGNED NOT NULL DEFAULT 60,
  `mist_off` INT UNSIGNED NOT NULL DEFAULT 50,
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_setpoints_slave` (`slave_key`),
  CONSTRAINT `fk_setpoints_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT `chk_setpoints_temp` CHECK (`temp_lower` <= `temp_target` AND `temp_target` <= `temp_upper`),
  CONSTRAINT `chk_setpoints_humidity` CHECK (`humidity_lower` <= `humidity_target` AND `humidity_target` <= `humidity_upper` AND `humidity_upper` <= 100),
  CONSTRAINT `chk_setpoints_fans` CHECK (`intake_fan_speed` <= 100 AND `exhaust_fan_speed` <= 100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 3. TABEL chamber_actuator_commands (Perintah & Mode Kontrol yang Diminta Pengguna)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_actuator_commands` (
  `slave_key` VARCHAR(32) NOT NULL,
  `operating_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto',
  `mist_maker_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto',
  `mist_maker_command` TINYINT(1) NOT NULL DEFAULT 0,
  `blower_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto',
  `blower_command` TINYINT(1) NOT NULL DEFAULT 0,
  `intake_fan_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto',
  `intake_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 60,
  `exhaust_fan_mode` ENUM('auto', 'manual') NOT NULL DEFAULT 'auto',
  `exhaust_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 50,
  `lampu1_command` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu2_command` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu3_command` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu4_command` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu5_command` TINYINT(1) NOT NULL DEFAULT 0,
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`slave_key`),
  CONSTRAINT `fk_commands_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT `chk_commands_fans` CHECK (`intake_fan_speed` <= 100 AND `exhaust_fan_speed` <= 100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 4. TABEL chamber_actuator_feedback (Kondisi Fisik / Feedback Aktual Perangkat)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_actuator_feedback` (
  `slave_key` VARCHAR(32) NOT NULL,
  `mist_maker_state` TINYINT(1) NOT NULL DEFAULT 0,
  `blower_state` TINYINT(1) NOT NULL DEFAULT 0,
  `intake_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `exhaust_fan_speed` TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `lampu1_state` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu2_state` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu3_state` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu4_state` TINYINT(1) NOT NULL DEFAULT 0,
  `lampu5_state` TINYINT(1) NOT NULL DEFAULT 0,
  `last_reported` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`slave_key`),
  CONSTRAINT `fk_feedback_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT `chk_feedback_fans` CHECK (`intake_fan_speed` <= 100 AND `exhaust_fan_speed` <= 100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 5. TABEL chamber_sensor_logs (Riwayat Telemetri Sensor Real-Time)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_sensor_logs` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `slave_key` VARCHAR(32) NOT NULL,
  `suhu1` DECIMAL(4,1) NULL,
  `suhu2` DECIMAL(4,1) NULL,
  `suhu_avg` DECIMAL(4,1) NULL,
  `kelembaban1` DECIMAL(4,1) NULL,
  `kelembaban2` DECIMAL(4,1) NULL,
  `kelembaban_avg` DECIMAL(4,1) NULL,
  `cahaya_raw_clear` INT UNSIGNED NULL COMMENT 'ADC Clear Channel raw count dari AS7341 (belum terkalibrasi ke Lux)',
  `water_level` TINYINT UNSIGNED NULL COMMENT 'Level air tandon 0-100%',
  `recorded_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_sensor_slave_time` (`slave_key`, `recorded_at` DESC),
  KEY `idx_sensor_time` (`recorded_at`),
  CONSTRAINT `fk_logs_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT `chk_logs_water` CHECK (`water_level` IS NULL OR `water_level` <= 100)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 6. TABEL chamber_alarm_logs (Riwayat Alarm & Peringatan Insiden)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_alarm_logs` (
  `id` VARCHAR(64) NOT NULL COMMENT 'UUID dari aplikasi Flutter atau backend',
  `slave_key` VARCHAR(32) NOT NULL,
  `level` ENUM('critical', 'warning', 'info') NOT NULL DEFAULT 'info',
  `title` VARCHAR(150) NOT NULL,
  `description` TEXT NULL,
  `is_read` TINYINT(1) NOT NULL DEFAULT 0,
  `triggered_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_alarm_slave_unread` (`slave_key`, `is_read`, `triggered_at` DESC),
  CONSTRAINT `fk_alarms_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 7. TABEL chamber_spectral_logs (Ekstensi Spektral AS7341 untuk Machine Learning)
-- ============================================================================
CREATE TABLE IF NOT EXISTS `chamber_spectral_logs` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `slave_key` VARCHAR(32) NOT NULL,
  `f1_415nm` INT UNSIGNED NULL,
  `f2_445nm` INT UNSIGNED NULL,
  `f3_480nm` INT UNSIGNED NULL,
  `f4_515nm` INT UNSIGNED NULL,
  `f5_555nm` INT UNSIGNED NULL,
  `f6_590nm` INT UNSIGNED NULL,
  `f7_630nm` INT UNSIGNED NULL,
  `f8_680nm` INT UNSIGNED NULL,
  `clear_channel` INT UNSIGNED NULL,
  `nir_channel` INT UNSIGNED NULL,
  `recorded_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (`id`),
  KEY `idx_spectral_slave_time` (`slave_key`, `recorded_at` DESC),
  CONSTRAINT `fk_spectral_chamber` FOREIGN KEY (`slave_key`) 
    REFERENCES `chambers` (`slave_key`) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- 8. SEED DATA AWAL (slave1, slave2, slave3 & konfigurasi setpoint default)
-- ============================================================================
INSERT INTO `chambers` (`slave_key`, `display_name`, `is_active`)
VALUES 
  ('slave1', 'Chamber 1', 1),
  ('slave2', 'Chamber 2', 1),
  ('slave3', 'Chamber 3', 0)
ON DUPLICATE KEY UPDATE `display_name` = VALUES(`display_name`);

INSERT INTO `chamber_setpoints` (
  `slave_key`, `temp_target`, `temp_lower`, `temp_upper`,
  `humidity_target`, `humidity_lower`, `humidity_upper`,
  `light_target`, `light_lower`, `light_upper`,
  `intake_fan_speed`, `exhaust_fan_speed`, `blower_delay`, `mist_off`
)
VALUES
  ('slave1', 28.0, 26.0, 30.0, 85, 80, 90, 7000, 6000, 8000, 60, 50, 60, 50),
  ('slave2', 28.0, 26.0, 30.0, 85, 80, 90, 7000, 6000, 8000, 60, 50, 60, 50),
  ('slave3', 28.0, 26.0, 30.0, 85, 80, 90, 7000, 6000, 8000, 60, 50, 60, 50)
ON DUPLICATE KEY UPDATE `updated_at` = CURRENT_TIMESTAMP(3);

INSERT INTO `chamber_actuator_commands` (
  `slave_key`, `operating_mode`, `mist_maker_mode`, `mist_maker_command`,
  `blower_mode`, `blower_command`, `intake_fan_mode`, `intake_fan_speed`,
  `exhaust_fan_mode`, `exhaust_fan_speed`,
  `lampu1_command`, `lampu2_command`, `lampu3_command`, `lampu4_command`, `lampu5_command`
)
VALUES
  ('slave1', 'auto', 'auto', 0, 'auto', 1, 'auto', 60, 'auto', 50, 0, 0, 0, 0, 0),
  ('slave2', 'manual', 'manual', 1, 'manual', 0, 'manual', 30, 'manual', 40, 1, 0, 0, 0, 0),
  ('slave3', 'auto', 'auto', 0, 'auto', 0, 'auto', 20, 'auto', 20, 0, 0, 0, 0, 0)
ON DUPLICATE KEY UPDATE `updated_at` = CURRENT_TIMESTAMP(3);

INSERT INTO `chamber_actuator_feedback` (
  `slave_key`, `mist_maker_state`, `blower_state`, `intake_fan_speed`, `exhaust_fan_speed`,
  `lampu1_state`, `lampu2_state`, `lampu3_state`, `lampu4_state`, `lampu5_state`
)
VALUES
  ('slave1', 0, 1, 60, 50, 0, 0, 0, 0, 0),
  ('slave2', 1, 0, 30, 40, 1, 0, 0, 0, 0),
  ('slave3', 0, 0, 20, 20, 0, 0, 0, 0, 0)
ON DUPLICATE KEY UPDATE `last_reported` = CURRENT_TIMESTAMP(3);

-- ============================================================================
-- 9. PENCATATAN MIGRATION
-- ============================================================================
INSERT INTO `_migrations` (`migration_name`)
VALUES ('001_initial_schema.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);

