-- Migration 002: Menambahkan kolom last_seen_at pada tabel chambers
-- Dibuat untuk: MySQL 8.0.46
-- Karakteristik:
--   - Kolom nullable: DATETIME(3) NULL DEFAULT NULL
--   - Mencatat timestamp penerimaan telemetri valid terakhir dari ESP32 di sisi server
--   - Tidak menghapus atau mereset data historis chambers maupun log

ALTER TABLE `chambers`
  ADD COLUMN `last_seen_at` DATETIME(3) NULL DEFAULT NULL AFTER `is_active`;

INSERT INTO `_migrations` (`migration_name`)
VALUES ('002_add_last_seen_at_to_chambers.sql')
ON DUPLICATE KEY UPDATE `executed_at` = CURRENT_TIMESTAMP(3);
