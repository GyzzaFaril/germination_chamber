-- Migration 003: Menambahkan kolom sinkronisasi setpoint pada tabel chamber_setpoints
-- Dibuat untuk: MySQL 8.0.46
-- Karakteristik:
--   - config_version: INT UNSIGNED NOT NULL DEFAULT 0 (versi monotonik konfigurasi aktif)
--   - ack_version: INT UNSIGNED NOT NULL DEFAULT 0 (versi terakhir yang dikonfirmasi ESP32)
--   - sync_status: VARCHAR(32) NOT NULL DEFAULT 'DEFAULT_UNCONFIRMED' (status sinkronisasi)
--   - sync_error: VARCHAR(255) NULL DEFAULT NULL (alasan penolakan dari ESP32 atau kesalahan broker)
--   - sync_requested_at: DATETIME(3) NULL DEFAULT NULL (timestamp pengiriman konfigurasi ke broker)

ALTER TABLE `chamber_setpoints`
  ADD COLUMN `config_version` INT UNSIGNED NOT NULL DEFAULT 0 AFTER `mist_off`,
  ADD COLUMN `ack_version` INT UNSIGNED NOT NULL DEFAULT 0 AFTER `config_version`,
  ADD COLUMN `sync_status` VARCHAR(32) NOT NULL DEFAULT 'DEFAULT_UNCONFIRMED' AFTER `ack_version`,
  ADD COLUMN `sync_error` VARCHAR(255) NULL DEFAULT NULL AFTER `sync_status`,
  ADD COLUMN `sync_requested_at` DATETIME(3) NULL DEFAULT NULL AFTER `sync_error`;

INSERT INTO `_migrations` (`migration_name`)
VALUES ('003_add_setpoint_sync_to_chamber_setpoints.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);
