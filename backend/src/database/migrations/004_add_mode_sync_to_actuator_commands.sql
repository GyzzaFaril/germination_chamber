-- Migration 004: Menambahkan kolom sinkronisasi mode operasi pada tabel chamber_actuator_commands
-- Dibuat untuk: MySQL 8.0.46
-- Karakteristik:
--   - mode_version: INT UNSIGNED NOT NULL DEFAULT 0 (versi monotonik mode aktif)
--   - mode_ack_version: INT UNSIGNED NOT NULL DEFAULT 0 (versi terakhir yang dikonfirmasi ESP32)
--   - mode_sync_status: VARCHAR(32) NOT NULL DEFAULT 'DEFAULT_UNCONFIRMED' (status sinkronisasi: PENDING, IN_SYNC, REJECTED, FAILED, TIMEOUT, DEFAULT_UNCONFIRMED)
--   - mode_sync_error: VARCHAR(255) NULL DEFAULT NULL (alasan penolakan dari ESP32 atau kesalahan broker)
--   - mode_sync_requested_at: DATETIME(3) NULL DEFAULT NULL (timestamp pengiriman konfigurasi mode ke broker)

ALTER TABLE `chamber_actuator_commands`
  ADD COLUMN `mode_version` INT UNSIGNED NOT NULL DEFAULT 0 AFTER `operating_mode`,
  ADD COLUMN `mode_ack_version` INT UNSIGNED NOT NULL DEFAULT 0 AFTER `mode_version`,
  ADD COLUMN `mode_sync_status` VARCHAR(32) NOT NULL DEFAULT 'DEFAULT_UNCONFIRMED' AFTER `mode_ack_version`,
  ADD COLUMN `mode_sync_error` VARCHAR(255) NULL DEFAULT NULL AFTER `mode_sync_status`,
  ADD COLUMN `mode_sync_requested_at` DATETIME(3) NULL DEFAULT NULL AFTER `mode_sync_error`;

INSERT INTO `_migrations` (`migration_name`)
VALUES ('004_add_mode_sync_to_actuator_commands.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);
