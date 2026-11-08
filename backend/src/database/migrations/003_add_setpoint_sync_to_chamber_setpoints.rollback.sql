-- Rollback Migration 003: Menghapus kolom sinkronisasi setpoint dari tabel chamber_setpoints

ALTER TABLE `chamber_setpoints`
  DROP COLUMN `config_version`,
  DROP COLUMN `ack_version`,
  DROP COLUMN `sync_status`,
  DROP COLUMN `sync_error`,
  DROP COLUMN `sync_requested_at`;

DELETE FROM `_migrations` WHERE `migration_name` = '003_add_setpoint_sync_to_chamber_setpoints.sql';
